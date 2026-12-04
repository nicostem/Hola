import 'dart:math' as math;
import 'dart:typed_data';

/// Détecte les phrases dans le flux du micro des lunettes (PCM 16 bits signé,
/// little-endian), avec un seuil d'énergie qui s'adapte au bruit ambiant.
/// Appelle [onUtterance] avec l'audio de la phrase, rééchantillonné à 16 kHz.
class Segmenter {
  Segmenter({
    required this.sampleRate,
    required this.onUtterance,
    this.minRms = 0.012,
    this.ratio = 3.0,
    double silenceS = 0.8,
    double minSpeechS = 0.45,
    double maxS = 14.0,
    double prerollS = 0.3,
  })  : frameLen = sampleRate * frameMs ~/ 1000,
        silenceFrames = (silenceS * 1000 / frameMs).round(),
        minSpeechFrames = (minSpeechS * 1000 / frameMs).round(),
        maxFrames = (maxS * 1000 / frameMs).round(),
        prerollFrames = (prerollS * 1000 / frameMs).round() {
    noise = minRms / ratio;
  }

  static const frameMs = 20;
  final int sampleRate;
  final void Function(Float32List audio16k) onUtterance;
  double minRms;
  final double ratio;
  final int frameLen, silenceFrames, minSpeechFrames, maxFrames, prerollFrames;

  late double noise;
  bool enabled = true;
  bool active = false;
  final List<Float32List> _preroll = [];
  final List<Float32List> _speech = [];
  final List<double> _buf = [];
  int _voiced = 0, _silent = 0, _onset = 0;

  void reset() {
    _speech.clear();
    _preroll.clear();
    _buf.clear();
    _voiced = _silent = _onset = 0;
    active = false;
  }

  /// [pcm] : octets PCM 16 bits little-endian venant des lunettes.
  void feedBytes(List<int> pcm) {
    if (!enabled) return;
    final n = pcm.length ~/ 2;
    for (var i = 0; i < n; i++) {
      var v = pcm[2 * i] | (pcm[2 * i + 1] << 8);
      if (v >= 0x8000) v -= 0x10000;
      _buf.add(v / 32768.0);
    }
    while (_buf.length >= frameLen) {
      final frame = Float32List.fromList(_buf.sublist(0, frameLen));
      _buf.removeRange(0, frameLen);
      _process(frame);
    }
  }

  void flush() {
    if (active) _finish();
  }

  void _process(Float32List frame) {
    var mean = 0.0;
    for (final s in frame) {
      mean += s;
    }
    mean /= frame.length;
    var sq = 0.0;
    for (final s in frame) {
      sq += (s - mean) * (s - mean);
    }
    final rms = math.sqrt(sq / frame.length) + 1e-9;
    final threshold = math.max(minRms, noise * ratio);
    final loud = rms > threshold;

    if (!active) {
      noise = 0.95 * noise + 0.05 * math.min(rms, threshold);
      _preroll.add(frame);
      if (_preroll.length > prerollFrames) _preroll.removeAt(0);
      _onset = loud ? _onset + 1 : 0;
      if (_onset >= 3) {
        active = true;
        _speech
          ..clear()
          ..addAll(_preroll);
        _voiced = _onset;
        _silent = 0;
      }
      return;
    }

    _speech.add(frame);
    if (loud) {
      _voiced++;
      _silent = 0;
    } else {
      _silent++;
    }
    if (_silent >= silenceFrames || _speech.length >= maxFrames) _finish();
  }

  void _finish() {
    final voiced = _voiced;
    final total = _speech.fold<int>(0, (a, f) => a + f.length);
    final audio = Float32List(total);
    var o = 0;
    for (final f in _speech) {
      audio.setAll(o, f);
      o += f.length;
    }
    _speech.clear();
    _preroll.clear();
    _voiced = _silent = _onset = 0;
    active = false;
    if (voiced >= minSpeechFrames && total > 0) {
      onUtterance(resample(audio, sampleRate, 16000));
    }
  }
}

/// Rééchantillonnage linéaire.
Float32List resample(Float32List x, int src, int dst) {
  if (src == dst || x.isEmpty) return x;
  final n = (x.length * dst / src).round();
  final out = Float32List(n);
  final step = (x.length - 1) / math.max(1, n - 1);
  for (var i = 0; i < n; i++) {
    final pos = i * step;
    final j = pos.floor();
    final f = pos - j;
    final a = x[j];
    final b = j + 1 < x.length ? x[j + 1] : a;
    out[i] = a + (b - a) * f;
  }
  return out;
}
