import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'segmenter.dart';

const _vadUrl = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx';

/// Télécharge le petit modèle Silero VAD (~2 Mo) une seule fois.
Future<String> ensureVadModel() async {
  final base = await getApplicationSupportDirectory();
  final file = File('${base.path}/silero_vad.onnx');
  if (await file.exists() && await file.length() > 100000) return file.path;
  final resp = await http.get(Uri.parse(_vadUrl));
  if (resp.statusCode != 200) throw Exception('silero_vad.onnx : HTTP ${resp.statusCode}');
  await file.writeAsBytes(resp.bodyBytes, flush: true);
  return file.path;
}

/// Détection de la parole dans le flux du micro des lunettes.
///
/// Utilise Silero VAD (un petit modèle d'IA) qui reconnaît une voix même
/// lointaine et faible, contrairement à un simple seuil de volume. Le son est
/// d'abord amplifié ([amplification]). Si le modèle n'est pas disponible, on
/// retombe sur le détecteur par énergie.
class SpeechDetector {
  SpeechDetector({required this.onUtterance});

  final void Function(Float32List audio16k) onUtterance;
  sherpa.VoiceActivityDetector? _vad;
  late final Segmenter _fallback = Segmenter(sampleRate: 16000, onUtterance: _emit, minRms: 0.004);
  final List<double> _window = [];
  static const _win = 512;

  bool enabled = true;
  double amplification = 2.0;

  /// Phrase en cours (pas encore finie), toutes les [partialEvery] secondes.
  void Function(Float32List audio16k)? onPartial;
  double partialEvery = 1.2;
  final List<double> _speech = [];
  int _lastPartial = 0;

  /// Dernière fois qu'une voix a été entendue (pour mettre le micro en veille).
  DateTime lastVoice = DateTime.now();

  /// Silence (s) qui marque la fin d'une phrase : court = réactif, long = moins de phrases coupées.
  double minSilence = 0.9;
  double maxSpeech = 20;

  void configure({required double minSilence, required double maxSpeech}) {
    if (minSilence == this.minSilence && maxSpeech == this.maxSpeech) return;
    this.minSilence = minSilence;
    this.maxSpeech = maxSpeech;
    if (_modelPath != null) _build(_modelPath!);
  }
  double _threshold = 0.4;
  bool get usingAi => _vad != null;

  /// 0 (moins sensible) .. 1 (très sensible)
  double get sensitivity => 1 - (_threshold - 0.15) / 0.6;
  set sensitivity(double s) {
    _threshold = (0.75 - 0.6 * s.clamp(0.0, 1.0));
    _fallback.minRms = 0.012 - 0.010 * s.clamp(0.0, 1.0);
    if (_modelPath != null) _build(_modelPath!);
  }

  String? _modelPath;
  bool get active => _vad != null ? _vad!.isDetected() : _fallback.active;

  void init(String modelPath) {
    sherpa.initBindings();
    _modelPath = modelPath;
    _build(modelPath);
  }

  void _build(String path) {
    _vad?.free();
    _vad = sherpa.VoiceActivityDetector(
      config: sherpa.VadModelConfig(
        sileroVad: sherpa.SileroVadModelConfig(
          model: path,
          threshold: _threshold,
          minSilenceDuration: minSilence,
          minSpeechDuration: 0.3,
          windowSize: _win,
          maxSpeechDuration: maxSpeech,
        ),
        sampleRate: 16000,
        numThreads: 1,
        debug: false,
      ),
      bufferSizeInSeconds: 30,
    );
  }

  void reset() {
    _window.clear();
    _vad?.clear();
    _fallback.reset();
  }

  /// [pcm] : PCM 16 bits little-endian, 16 kHz, venant des lunettes.
  void feedBytes(List<int> pcm) {
    if (!enabled) return;
    final n = pcm.length ~/ 2;
    final vad = _vad;
    if (vad == null) {
      // amplification puis détecteur par énergie
      final out = Uint8List(n * 2);
      final bd = ByteData.sublistView(out);
      for (var i = 0; i < n; i++) {
        var v = pcm[2 * i] | (pcm[2 * i + 1] << 8);
        if (v >= 0x8000) v -= 0x10000;
        bd.setInt16(i * 2, (_soft(v / 32768.0 * amplification) * 32767).round(), Endian.little);
      }
      _fallback.feedBytes(out);
      return;
    }
    for (var i = 0; i < n; i++) {
      var v = pcm[2 * i] | (pcm[2 * i + 1] << 8);
      if (v >= 0x8000) v -= 0x10000;
      _window.add(_soft(v / 32768.0 * amplification));
      if (_window.length == _win) {
        vad.acceptWaveform(Float32List.fromList(_window));
        if (vad.isDetected()) {
          lastVoice = DateTime.now();
          final p = onPartial;
          if (p != null) {
            _speech.addAll(_window);
            if (_speech.length - _lastPartial >= 16000 * partialEvery) {
              _lastPartial = _speech.length;
              p(Float32List.fromList(_speech));
            }
          }
        } else if (_speech.isNotEmpty) {
          _speech.clear();
          _lastPartial = 0;
        }
        _window.clear();
        while (!vad.isEmpty()) {
          final seg = vad.front().samples;
          vad.pop();
          _emit(Float32List.fromList(seg));
        }
      }
    }
  }

  void flush() {
    final vad = _vad;
    if (vad == null) {
      _fallback.flush();
      return;
    }
    vad.flush();
    while (!vad.isEmpty()) {
      final seg = vad.front().samples;
      vad.pop();
      _emit(Float32List.fromList(seg));
    }
  }

  /// Limiteur doux : linéaire jusqu'à 0,7 puis arrondi vers 1, au lieu d'écrêter
  /// (l'écrêtage brutal déforme la voix et fait inventer des mots à Whisper).
  static double _soft(double x) {
    final a = x.abs();
    if (a <= 0.7) return x;
    final y = 0.7 + 0.3 * (1 - math.exp(-(a - 0.7) / 0.3));
    return x < 0 ? -y : y;
  }

  /// Normalise le volume de la phrase avant Whisper (une voix lointaine est faible).
  void _emit(Float32List audio) {
    _speech.clear();
    _lastPartial = 0;
    if (audio.length < 16000 * 0.3) return;
    lastVoice = DateTime.now();
    var peak = 0.0;
    for (final s in audio) {
      peak = math.max(peak, s.abs());
    }
    if (peak > 0.001 && peak < 0.9) {
      final g = math.min(0.9 / peak, 20.0);
      for (var i = 0; i < audio.length; i++) {
        audio[i] *= g;
      }
    }
    onUtterance(audio);
  }
}
