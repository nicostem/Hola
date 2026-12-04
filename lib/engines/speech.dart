import 'dart:math' as math;
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'segmenter.dart' show resample;
import '../i18n.dart';
import 'languages.dart' show englishName;
import 'verdict.dart';

/// Traduction allemand -> français sur le téléphone (Google ML Kit, gratuit,
/// hors ligne une fois le modèle de ~60 Mo téléchargé). Appelée via le code
/// Android de l'app (MainActivity.kt).
/// Traduction hors ligne (ML Kit) entre deux langues, ex. de → fr.
class OfflineTranslator {
  static const _ch = MethodChannel('fr.halonotifications/native');

  Future<void> ensureModels(String src, String tgt) async {
    await _ch.invokeMethod<bool>('translatePrepare', {'src': src, 'tgt': tgt});
  }

  Future<String> translate(String text, String src, String tgt) async =>
      (await _ch.invokeMethod<String>('translate', {'text': text, 'src': src, 'tgt': tgt})) ?? '';
}

class FrenchVoice {
  const FrenchVoice(this.name, this.network, this.quality);
  final String name;
  final bool network;
  final int quality;

  String get label {
    final n = name.replaceAll(RegExp(r'^[a-z]{2}-[a-z]{2}-x-|-local$|-network$', caseSensitive: false), '');
    return '$n${network ? ' (online)' : ''}';
  }
}

/// Voix française de France d'Android (Samsung / Google), rendue en PCM.
class AndroidTts {
  static const _ch = MethodChannel('fr.halonotifications/native');

  Future<bool> init() async => (await _ch.invokeMethod<bool>('init')) ?? false;

  /// Cause du dernier plantage (vide s'il n'y en a pas eu).
  Future<String> lastCrash() async {
    try {
      return await _ch.invokeMethod<String>('lastCrash') ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<List<FrenchVoice>> voices(String lang) async {
    final list = await _ch.invokeListMethod<Map>('voices', {'lang': lang}) ?? [];
    return list
        .map((v) => FrenchVoice(v['name'] as String, v['network'] as bool? ?? false, v['quality'] as int? ?? 0))
        .toList();
  }

  /// Renvoie l'audio en float [-1, 1] et sa fréquence d'échantillonnage.
  Future<(Float32List, int)> synthesize(String text, {String? voice, double rate = 1.0, String lang = 'fr'}) async {
    final path =
        await _ch.invokeMethod<String>('synthesize', {'text': text, 'voice': voice, 'rate': rate, 'lang': lang});
    if (path == null) throw Exception('Synthèse vocale : pas de fichier');
    final file = File(path);
    final bytes = await file.readAsBytes();
    unawaited(file.delete());
    return parseWav(bytes);
  }
}

/// Lit un WAV PCM 16 bits (mono ou stéréo) produit par Android.
(Float32List, int) parseWav(Uint8List bytes) {
  final bd = ByteData.sublistView(bytes);
  var pos = 12;
  var rate = 16000, channels = 1, bits = 16;
  while (pos + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(pos, pos + 4));
    final size = bd.getUint32(pos + 4, Endian.little);
    final body = pos + 8;
    if (id == 'fmt ') {
      channels = bd.getUint16(body + 2, Endian.little);
      rate = bd.getUint32(body + 4, Endian.little);
      bits = bd.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      final end = (size == 0 || body + size > bytes.length) ? bytes.length : body + size;
      if (bits != 16) throw Exception('WAV $bits bits non géré');
      final n = (end - body) ~/ (2 * channels);
      final out = Float32List(n);
      for (var i = 0; i < n; i++) {
        var acc = 0.0;
        for (var c = 0; c < channels; c++) {
          acc += bd.getInt16(body + (i * channels + c) * 2, Endian.little) / 32768.0;
        }
        out[i] = acc / channels;
      }
      return (out, rate);
    }
    pos = body + size + (size & 1);
  }
  throw Exception('WAV sans données');
}

/// Oreille(s) utilisée(s) par la voix.
enum Ear { both, left, right }

/// Joue de l'audio sur les haut-parleurs (conduction osseuse) des lunettes :
/// PCM 16 bits envoyé sur la caractéristique audio BLE, au rythme de la
/// lecture (petit tampon d'avance).
///
/// Contre la sensation de vibration : pas de gain ajouté par les lunettes,
/// graves coupés (filtre passe-haut), crêtes adoucies, « budget » de
/// puissance limité. On peut aussi n'utiliser qu'une oreille (son stéréo
/// avec un côté muet).
class GlassesSpeaker {
  GlassesSpeaker({required this.sendAudio, required this.sendControl, required this.mtuPayload});

  final Future<void> Function(Uint8List) sendAudio;
  final Future<void> Function(Uint8List) sendControl; // message 0x31 SPEAKER
  final int Function() mtuPayload;
  int rate = 16000;
  int volume = 70;
  int gainDb = 0;
  Ear ear = Ear.both;
  bool antiBuzz = true;
  bool muted = false;

  bool _cancel = false;
  bool playing = false;

  void cancel() => _cancel = true;

  Future<void> play(Float32List audio, int srcRate) async {
    if (muted) return;
    var pcmF = resample(audio, srcRate, rate);
    if (antiBuzz) pcmF = _soften(pcmF, rate);
    final stereo = ear != Ear.both;
    final ch = stereo ? 2 : 1;
    final frames = pcmF.length + rate ~/ 10; // + 100 ms de silence
    final pcm = Uint8List(frames * 2 * ch);
    final bd = ByteData.sublistView(pcm);
    for (var i = 0; i < pcmF.length; i++) {
      final v = (pcmF[i].clamp(-1.0, 1.0) * 32767).round();
      if (!stereo) {
        bd.setInt16(i * 2, v, Endian.little);
      } else {
        bd.setInt16(i * 4 + (ear == Ear.left ? 0 : 2), v, Endian.little);
      }
    }
    _cancel = false;
    playing = true;
    // [on, kHz, volume, gain dB, intervalle ms, canaux, budget]
    await sendControl(Uint8List.fromList([1, rate ~/ 1000, volume.clamp(0, 100), gainDb.clamp(0, 12), 0, ch, antiBuzz ? 60 : 0]));
    await Future.delayed(const Duration(milliseconds: 150));
    final frameBytes = 2 * ch;
    final chunk = (mtuPayload() ~/ frameBytes) * frameBytes;
    final byteRate = rate * frameBytes;
    const lead = 0.35;
    final sw = Stopwatch()..start();
    try {
      for (var i = 0; i < pcm.length && !_cancel; i += chunk) {
        final dueMs = ((i / byteRate) - lead) * 1000;
        final wait = dueMs - sw.elapsedMilliseconds;
        if (wait > 0) await Future.delayed(Duration(milliseconds: wait.round()));
        final end = i + chunk > pcm.length ? pcm.length : i + chunk;
        await sendAudio(Uint8List.sublistView(pcm, i, end));
      }
      if (!_cancel) {
        final remaining = pcm.length / byteRate * 1000 - sw.elapsedMilliseconds;
        if (remaining > 0) await Future.delayed(Duration(milliseconds: remaining.round()));
      }
    } finally {
      playing = false;
      await sendControl(Uint8List.fromList([0, 0, 0, 0, 0, 0, 0]));
    }
  }

  /// Passe-haut ~300 Hz (2e ordre) + limiteur doux : les graves et les crêtes
  /// font « vibrer » la conduction osseuse sans aider à comprendre la voix.
  static Float32List _soften(Float32List x, int rate) {
    const f = 300.0, q = 0.707;
    final w0 = 2 * 3.141592653589793 * f / rate;
    final cosw = _cos(w0), alpha = _sin(w0) / (2 * q);
    final a0 = 1 + alpha;
    final b0 = (1 + cosw) / 2 / a0, b1 = -(1 + cosw) / a0, b2 = (1 + cosw) / 2 / a0;
    final a1 = -2 * cosw / a0, a2 = (1 - alpha) / a0;
    final y = Float32List(x.length);
    double x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    var peak = 0.0;
    for (var i = 0; i < x.length; i++) {
      final v = b0 * x[i] + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
      x2 = x1;
      x1 = x[i];
      y2 = y1;
      y1 = v;
      y[i] = v;
      if (v.abs() > peak) peak = v.abs();
    }
    // niveau ramené à 0,7 max, crêtes arrondies
    final g = peak > 0.0001 ? 0.7 / peak : 1.0;
    for (var i = 0; i < y.length; i++) {
      final v = y[i] * g;
      final a = v.abs();
      y[i] = a <= 0.5 ? v : (v < 0 ? -1 : 1) * (0.5 + 0.2 * (1 - _exp(-(a - 0.5) / 0.2)));
    }
    return y;
  }
}

double _cos(double x) => math.cos(x);
double _sin(double x) => math.sin(x);
double _exp(double x) => math.exp(x);

/// Gemini Nano, l'IA intégrée au téléphone (Galaxy Z Fold7, S25…), via ML Kit
/// GenAI Prompt API : gratuite, sans clé, hors ligne.
class GeminiNano {
  static const _ch = MethodChannel('fr.halonotifications/native');

  /// available, downloadable, downloading, unavailable ou « error: … »
  Future<String> status() async => await _ch.invokeMethod<String>('nanoStatus') ?? 'unavailable';
  Future<void> download() => _ch.invokeMethod<bool>('nanoDownload');
  Future<void> warmup() => _ch.invokeMethod<bool>('nanoWarmup');

  Future<String> generate(String prompt, {double temperature = 0.2, int maxTokens = 200}) async =>
      (await _ch.invokeMethod<String>('nanoGenerate', {
        'prompt': prompt,
        'temperature': temperature,
        'maxTokens': maxTokens,
      })) ??
      '';

  /// Traduit la dernière phrase entendue en tenant compte de la conversation.
  Future<String> translate(String said, List<(String, String)> context, {String src = 'de', String tgt = 'fr'}) async {
    final from = englishName(src), to = englishName(tgt);
    final ctx = context.isEmpty
        ? '(none)'
        : context.map((c) => '- ${c.$1} → ${c.$2}').join('\n');
    final prompt = '''You are a discreet live interpreter built into smart glasses.
Translate the LAST $from utterance into natural, concise $to${tgt == 'fr' ? ', as spoken in France' : ''}.
The $from text comes from automatic speech recognition and may contain mistakes: silently fix obvious ones using the context.
Answer with the $to translation ONLY: no quotes, no explanation, no notes.

Previous conversation ($from → $to):
$ctx

Last $from utterance: $said
$to translation:''';
    return _clean(await generate(prompt, temperature: 0.1, maxTokens: 200));
  }

  /// 2 réponses courtes dans la langue entendue, liées à ce qui vient d'être dit.
  Future<List<(String, String)>> suggest(String said, String meaning, List<(String, String)> context,
      {String src = 'de', String tgt = 'fr'}) async {
    final from = englishName(src), to = englishName(tgt);
    final ctx = context.isEmpty
        ? '(none)'
        : context.map((c) => '- ${c.$1} (${c.$2})').join('\n');
    final prompt = '''A $to speaker who knows very little $from is talking with a $from speaker.
Suggest 2 different short replies (at most 7 words each, very simple $from, A2 level) that directly answer what the $from speaker just said.
Write exactly 2 lines, in this format, nothing else:
$from reply | $to translation

Earlier in the conversation:
$ctx

The $from speaker just said: $said
(Meaning in $to: $meaning)
Replies:''';
    final raw = await generate(prompt, temperature: 0.5, maxTokens: 120);
    final out = <(String, String)>[];
    for (final line in raw.split('\n')) {
      final l = line.replaceAll(RegExp(r'^[\s\-*\d.)]+'), '').trim();
      final parts = l.split('|');
      if (parts.length >= 2 && parts[0].trim().isNotEmpty) {
        out.add((_clean(parts[0]), _clean(parts.sublist(1).join('|'))));
      }
      if (out.length == 2) break;
    }
    return out;
  }

  /// Dernière réponse brute de Gemini Nano (affichée dans le journal).
  String lastRaw = '';

  /// Juge une phrase entendue. Renvoie null si elle ne contient aucune
  /// affirmation vérifiable (opinion, question, banalité…).
  Future<Verdict?> factCheck(String said, {List<String> before = const []}) async {
    final ctx = before.isEmpty ? '' : 'Context (said just before): ${before.join(' / ')}\n';
    // Des mots plutôt qu'une note : les petits modèles inversent souvent les échelles chiffrées.
    final prompt = '''Is this French sentence factually correct? It comes from speech recognition.
${ctx}Sentence: "$said"

Answer in exactly 2 lines.
Line 1: exactly one label: TRUE, MOSTLY_TRUE, DEBATABLE, MOSTLY_FALSE, FALSE or NOT_A_FACT.
Use TRUE for common, well-known facts. Use NOT_A_FACT for opinions, questions, greetings, or garbled/incomplete sentences.
Line 2: a very short reason in ${I18n.en ? 'English' : 'French'} (at most 12 words).

Examples:
Sentence: "les poussins sont jaunes"
TRUE
La plupart des poussins ont un duvet jaune.

Sentence: "il neige en hiver"
TRUE
Il neige surtout en hiver dans beaucoup de régions.

Sentence: "on n'utilise que 10 % de notre cerveau"
FALSE
Toutes les zones du cerveau servent.

Sentence: "j'adore ce film"
NOT_A_FACT

Answer:''';
    final raw = await generate(prompt, temperature: 0.0, maxTokens: 80);
    lastRaw = raw;
    return parseLabelVerdict(raw, said) ?? parseVerdict(raw, said);
  }

  static String _clean(String s) {
    var t = s.trim().split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '').trim();
    t = t.replaceAll(RegExp(r'^((\w+ )?translation|traduction|french|français|english)\s*:\s*', caseSensitive: false), '');
    t = t.replaceAll(RegExp(r'^["«“”\s]+|["»“”\s]+$'), '');
    return t.trim();
  }
}
