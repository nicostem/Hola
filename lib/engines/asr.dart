import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Modèles de reconnaissance vocale (sherpa-onnx, int8), téléchargés une fois.
///
/// - Parakeet TDT v3 (NVIDIA, 25 langues européennes) : traite la phrase à sa
///   vraie longueur, en une seule passe → bien plus rapide que Whisper, et très
///   précis en allemand. La langue est ensuite détectée sur le texte.
/// - Whisper : traite toujours 30 s d'audio, et deux fois (langue + texte).
class AsrModel {
  const AsrModel(this.id, this.label, this.approxMb);
  final String id; // parakeet, small, base, tiny
  final String label;
  final int approxMb;
  bool get isParakeet => id == 'parakeet';
}

const asrModels = [
  AsrModel('parakeet', 'Parakeet – rapide et précis (recommandé)', 490),
  AsrModel('small', 'Whisper small – précis, lent', 380),
  AsrModel('base', 'Whisper base – moyen', 160),
  AsrModel('tiny', 'Whisper tiny – rapide, peu précis', 110),
];

const _parakeetUrl =
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8.tar.bz2';
const _parakeetDir = 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8';

class ModelPaths {
  const ModelPaths(this.kind, this.files);
  final String kind; // parakeet ou whisper
  final List<String> files; // parakeet : encoder, decoder, joiner, tokens ; whisper : encoder, decoder, tokens
}

Future<void> _download(http.Client client, String url, File dest, void Function(double) onProgress) async {
  final tmp = File('${dest.path}.part');
  final resp = await client.send(http.Request('GET', Uri.parse(url)));
  if (resp.statusCode != 200) throw Exception('Téléchargement impossible : HTTP ${resp.statusCode}');
  final total = resp.contentLength ?? 0;
  var received = 0;
  final sink = tmp.openWrite();
  await for (final chunk in resp.stream) {
    sink.add(chunk);
    received += chunk.length;
    if (total > 0) onProgress(received / total);
  }
  await sink.close();
  await tmp.rename(dest.path);
}

/// Télécharge le modèle si besoin. [onProgress] reçoit 0..1 et une étape.
Future<ModelPaths> ensureAsrModel(AsrModel m, void Function(double, String) onProgress) async {
  final base = await getApplicationSupportDirectory();
  final client = http.Client();
  try {
    if (m.isParakeet) {
      final dir = Directory('${base.path}/parakeet-v3');
      final d = '${dir.path}/$_parakeetDir';
      final files = ['$d/encoder.int8.onnx', '$d/decoder.int8.onnx', '$d/joiner.int8.onnx', '$d/tokens.txt'];
      if (!files.every((f) => File(f).existsSync())) {
        await dir.create(recursive: true);
        final archive = File('${base.path}/parakeet-v3.tar.bz2');
        if (!await archive.exists()) {
          await _download(client, _parakeetUrl, archive, (p) => onProgress(p * 0.85, 'téléchargement'));
        }
        onProgress(0.9, 'décompression (1 à 2 min)');
        await const MethodChannel('fr.halonotifications/native')
            .invokeMethod<String>('extractTarBz2', {'archive': archive.path, 'dest': dir.path});
        if (!files.every((f) => File(f).existsSync())) {
          await archive.delete();
          throw Exception('archive Parakeet incomplète, réessaie');
        }
        await archive.delete();
      }
      onProgress(1, '');
      return ModelPaths('parakeet', files);
    }

    final dir = Directory('${base.path}/whisper-${m.id}');
    await dir.create(recursive: true);
    final repo = 'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-${m.id}/resolve/main';
    final names = ['${m.id}-encoder.int8.onnx', '${m.id}-decoder.int8.onnx', '${m.id}-tokens.txt'];
    for (var i = 0; i < names.length; i++) {
      final f = File('${dir.path}/${names[i]}');
      if (await f.exists() && await f.length() > 0) continue;
      await _download(client, '$repo/${names[i]}', f, (p) => onProgress((i + p) / names.length, 'téléchargement'));
    }
    onProgress(1, '');
    return ModelPaths('whisper', names.map((n) => '${dir.path}/$n').toList());
  } finally {
    client.close();
  }
}

class AsrResult {
  const AsrResult(this.lang, this.text, this.ms);
  final String lang; // vide avec Parakeet (langue détectée ensuite sur le texte)
  final String text;
  final int ms; // durée du calcul
  // le luxembourgeois est très proche de l'allemand écrit : on le traite pareil
  bool get isGerman => lang == 'de' || lang == 'lb';
  bool isLang(String code) => lang == code || (code == 'de' && lang == 'lb');
}

/// Reconnaissance vocale dans un isolate séparé : l'interface et le flux
/// Bluetooth (voix envoyée aux lunettes) ne sont jamais bloqués.
class AsrWorker {
  AsrWorker._(this._isolate, this._send, this.kind);
  final Isolate _isolate;
  final SendPort _send;
  final String kind;
  int _nextId = 0;
  final _pending = <int, Completer<AsrResult>>{};

  static Future<AsrWorker> start(ModelPaths paths, {int threads = 4}) async {
    final ready = Completer<SendPort>();
    final fromWorker = ReceivePort();
    final isolate = await Isolate.spawn(_main, [fromWorker.sendPort, paths.kind, paths.files, threads]);
    late AsrWorker worker;
    fromWorker.listen((msg) {
      if (msg is SendPort) {
        ready.complete(msg);
      } else if (msg is List && msg.length == 4) {
        final c = worker._pending.remove(msg[0] as int);
        c?.complete(AsrResult(msg[1] as String, msg[2] as String, msg[3] as int));
      } else if (msg is List && msg.length == 2) {
        final c = worker._pending.remove(msg[0] as int);
        c?.completeError(Exception(msg[1] as String));
      } else if (msg is String && !ready.isCompleted) {
        ready.completeError(Exception(msg));
      }
    });
    worker = AsrWorker._(isolate, await ready.future, paths.kind);
    return worker;
  }

  Future<AsrResult> transcribe(Float32List audio16k, {bool forceGerman = false}) {
    final id = _nextId++;
    final c = Completer<AsrResult>();
    _pending[id] = c;
    _send.send([id, TransferableTypedData.fromList([audio16k]), forceGerman]);
    return c.future;
  }

  void dispose() => _isolate.kill(priority: Isolate.immediate);

  static void _main(List<dynamic> args) {
    final out = args[0] as SendPort;
    final kind = args[1] as String;
    final files = (args[2] as List).cast<String>();
    final threads = args[3] as int;
    sherpa.SpokenLanguageIdentification? slid;
    late sherpa.OfflineRecognizer recognizer;
    try {
      sherpa.initBindings();
      if (kind == 'parakeet') {
        recognizer = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
          model: sherpa.OfflineModelConfig(
            transducer: sherpa.OfflineTransducerModelConfig(encoder: files[0], decoder: files[1], joiner: files[2]),
            tokens: files[3],
            modelType: 'nemo_transducer',
            numThreads: threads,
            debug: false,
          ),
        ));
      } else {
        slid = sherpa.SpokenLanguageIdentification(sherpa.SpokenLanguageIdentificationConfig(
          whisper: sherpa.SpokenLanguageIdentificationWhisperConfig(encoder: files[0], decoder: files[1]),
          numThreads: threads,
          debug: false,
          provider: 'cpu',
        ));
        recognizer = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
          model: sherpa.OfflineModelConfig(
            whisper: sherpa.OfflineWhisperModelConfig(
              encoder: files[0],
              decoder: files[1],
              language: 'de',
              task: 'transcribe',
            ),
            tokens: files[2],
            modelType: 'whisper',
            numThreads: threads,
            debug: false,
          ),
        ));
      }
    } catch (e) {
      out.send('Chargement de la reconnaissance vocale impossible : $e');
      return;
    }
    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    inbox.listen((msg) {
      final id = (msg as List)[0] as int;
      final sw = Stopwatch()..start();
      try {
        final audio = (msg[1] as TransferableTypedData).materialize().asFloat32List();
        final force = msg.length > 2 && msg[2] == true;
        var lang = '';
        final lid = slid;
        if (lid != null) {
          // Whisper : langue d'abord (on ne transcrit que l'allemand)
          lang = 'de';
          if (!force) {
            final s1 = lid.createStream();
            s1.acceptWaveform(samples: audio, sampleRate: 16000);
            lang = lid.compute(s1).lang;
            s1.free();
          }
          if (lang != 'de' && lang != 'lb') {
            out.send([id, lang, '', sw.elapsedMilliseconds]);
            return;
          }
        }
        final s2 = recognizer.createStream();
        s2.acceptWaveform(samples: audio, sampleRate: 16000);
        recognizer.decode(s2);
        final text = recognizer.getResult(s2).text.trim();
        s2.free();
        out.send([id, lang, text, sw.elapsedMilliseconds]);
      } catch (e) {
        out.send([id, '$e']);
      }
    });
  }
}

/// Langue d'un texte (ML Kit Language ID, instantané, hors ligne).
/// Renvoie la meilleure langue parmi celles qui nous intéressent.
/// Langue d'un texte reconnu. [expect] = la langue attendue (celle à traduire),
/// [mine] = celle de l'utilisateur : en cas de doute, on penche vers [expect].
Future<String> detectTextLanguage(String text, {String expect = 'de', String mine = 'fr'}) async {
  final res = await const MethodChannel('fr.halonotifications/native')
          .invokeListMethod<Map>('detectLanguage', {'text': text}) ??
      [];
  double conf(String l) =>
      res.where((r) => r['lang'] == l).fold(0.0, (a, r) => a + ((r['conf'] as num?)?.toDouble() ?? 0));
  final best = res.isEmpty ? 'und' : (res.first['lang'] as String? ?? 'und');
  final lb = expect == 'de' ? conf('lb') : 0.0;
  final e = conf(expect) + lb, m = conf(mine);
  if (e >= 0.3 && e >= m) return lb > conf(expect) ? 'lb' : expect;
  return best;
}

/// Phrases que les modèles « inventent » parfois sur du bruit.
bool looksLikeHallucination(String text) {
  final t = text.trim().toLowerCase().replaceAll(RegExp(r'^[ .!?…]+|[ .!?…]+$'), '');
  if (t.length < 2) return true;
  const bad = [
    'untertitel', 'untertitelung', 'vielen dank für\'s zuschauen', 'vielen dank fürs zuschauen',
    'sous-titres', 'sous-titrage', "merci d'avoir regardé", 'merci de votre attention', 'abonnez-vous',
    'thanks for watching', 'copyright', 'bis zum nächsten mal', 'subtitles by', 'gracias por ver',
  ];
  return t.contains('amara.org') || bad.any(t.startsWith);
}
