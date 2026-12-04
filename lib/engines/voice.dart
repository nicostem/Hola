import 'dart:async';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../i18n.dart';
import 'asr.dart';
import 'speech.dart';
import 'vad.dart';

final _log = Logger('Voice');

/// Moteurs partagés par les modules qui écoutent (traduction, Bullshit-o-mètre) :
/// détection de la parole, reconnaissance vocale, voix française, traduction,
/// Gemini Nano. Tout tourne sur le téléphone, sans token. Préparés à la
/// première utilisation seulement (téléchargement unique des modèles).
class VoiceEngine {
  VoiceEngine({required this.onChange, required this.note}) {
    detector = SpeechDetector(onUtterance: (a) => listener?.call(a));
    detector.onPartial = (a) {
      final p = partialListener;
      if (p != null) p(a);
    };
  }

  final void Function() onChange;
  final void Function(String) note;

  late final SpeechDetector detector;

  /// Phrase en cours de prononciation (pour afficher le texte avant la fin).
  void Function(Float32List audio)? partialListener;

  /// Mots à bien reconnaître : prénoms de la Mémoire, vocabulaire perso.
  List<String> Function()? vocabulary;

  /// Corrige les mots presque identiques à un mot connu (« Pole » -> « Paul »).
  String fix(String text) {
    final vocab = vocabulary?.call() ?? const [];
    if (vocab.isEmpty || text.isEmpty) return text;
    final words = <String, String>{};
    for (final v in vocab) {
      for (final w in v.split(RegExp(r'\s+'))) {
        if (w.length >= 3) words[_plain(w)] = w;
      }
    }
    return text.replaceAllMapped(RegExp(r"[\p{L}'’-]+", unicode: true), (m) {
      final w = m.group(0)!;
      if (w.length < 4) return w;
      final p = _plain(w);
      if (words.containsKey(p)) return words[p]!;
      final max = w.length >= 7 ? 2 : 1;
      String? best;
      var bestD = max + 1;
      for (final e in words.entries) {
        if ((e.key.length - p.length).abs() > max) continue;
        final d = _dist(p, e.key, max);
        if (d < bestD) {
          bestD = d;
          best = e.value;
        }
      }
      if (best == null) return w;
      // garde la majuscule du début de phrase
      return best;
    });
  }

  static String _plain(String s) {
    const a = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ', b = 'aaaaaaceeeeiiiinooooouuuuyy';
    final out = StringBuffer();
    for (final ch in s.toLowerCase().split('')) {
      final i = a.indexOf(ch);
      out.write(i >= 0 ? b[i] : ch);
    }
    return out.toString();
  }

  static int _dist(String a, String b, int max) {
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0);
      cur[0] = i;
      var rowMin = cur[0];
      for (var j = 1; j <= b.length; j++) {
        final c = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + c].reduce((x, y) => x < y ? x : y);
        if (cur[j] < rowMin) rowMin = cur[j];
      }
      if (rowMin > max) return max + 1;
      prev = cur;
    }
    return prev[b.length];
  }
  void Function(Float32List)? listener; // module qui reçoit les phrases entendues

  final tts = AndroidTts();
  final nano = GeminiNano();
  final translator = OfflineTranslator();
  AsrWorker? asr;

  String setup = '';
  double? progress;
  bool get asrReady => asr != null;
  bool ttsReady = false;
  bool translatorReady = false;
  List<FrenchVoice> voices = [];

  bool nanoReady = false;
  String nanoState = '…';
  String nanoError = '';
  bool _nanoPreparing = false;
  Timer? _nanoRetry;

  Future<void>? _asrFuture;
  Future<void>? _ttsFuture;
  String _ttsLang = '';
  Future<void>? _translatorFuture;
  String _translatorPair = '';

  void _set(String s, [double? p]) {
    setup = s;
    progress = p;
    onChange();
  }

  /// Détecteur de voix + reconnaissance vocale (Parakeet, ~490 Mo une seule fois).
  Future<void> prepareAsr() => _asrFuture ??= _prepareAsr().catchError((Object e) {
        _asrFuture = null;
        _set('Erreur de préparation : $e');
        throw e;
      });

  Future<void> _prepareAsr() async {
    _set(t('Détecteur de voix…', 'Voice detector…'));
    try {
      detector.init(await ensureVadModel());
      note(t('Détecteur de voix IA (Silero) prêt', 'AI voice detector (Silero) ready'));
    } catch (e) {
      note(t('⚠️ Détecteur IA indisponible ($e) : détection par volume', '⚠️ AI detector unavailable ($e): volume-based detection'));
    }
    final model = asrModels.first;
    _set(t('Reconnaissance vocale (~${model.approxMb} Mo, une seule fois)…', 'Speech recognition (~${model.approxMb} MB, one time only)…'), 0);
    final paths = await ensureAsrModel(model, (p, step) {
      _set(step.isEmpty ? t('Reconnaissance vocale…', 'Speech recognition…') : t('Reconnaissance vocale : $step…', 'Speech recognition: $step…'), p);
    });
    _set(t('Chargement de la reconnaissance vocale…', 'Loading speech recognition…'));
    asr = await AsrWorker.start(paths);
    _set('');
    unawaited(prepareNano());
  }

  /// Voix d'Android dans la langue de l'utilisateur (pour lire les traductions).
  Future<void> prepareTts([String lang = 'fr']) {
    if (_ttsLang != lang) {
      _ttsLang = lang;
      _ttsFuture = null;
    }
    return _ttsFuture ??= () async {
      if (!await tts.init()) throw Exception('aucune synthèse vocale Android disponible');
      voices = await tts.voices(lang);
      ttsReady = true;
      if (voices.isEmpty) {
        note(t('⚠️ Aucune voix ${lang.toUpperCase()} : installe-la dans Réglages > Synthèse vocale',
            '⚠️ No ${lang.toUpperCase()} voice: install one in Settings > Text-to-speech'));
      }
      onChange();
    }()
        .catchError((Object e) {
      _ttsFuture = null;
      note('⚠️ Voix : $e');
    });
  }

  /// Modèles de traduction hors ligne pour la paire choisie (~30 Mo par langue, une seule fois).
  Future<void> prepareTranslator(String src, String tgt) {
    final pair = '$src→$tgt';
    if (_translatorPair != pair) {
      _translatorPair = pair;
      _translatorFuture = null;
      translatorReady = false;
    }
    return _translatorFuture ??= () async {
      _set(t('Traduction $pair (une seule fois)…', 'Translation $pair (one time only)…'));
      await translator.ensureModels(src, tgt);
      translatorReady = true;
      _set('');
    }()
        .catchError((Object e) {
      _translatorFuture = null;
      _set(t('Erreur traduction : $e', 'Translation error: $e'));
      throw e;
    });
  }

  /// Gemini Nano (IA du téléphone) : réessaie toutes les minutes tant qu'il n'est pas prêt.
  Future<void> prepareNano() async {
    if (nanoReady || _nanoPreparing) return;
    _nanoPreparing = true;
    nanoState = 'vérification…';
    onChange();
    try {
      var st = await nano.status();
      if (st == 'downloadable' || st == 'downloading') {
        nanoState = 'téléchargement…';
        onChange();
        note(t('Téléchargement de Gemini Nano (IA du téléphone)… garde l’app ouverte', 'Downloading Gemini Nano (on-phone AI)… keep the app open'));
        await nano.download();
        st = await nano.status();
      }
      if (st == 'available') {
        await nano.warmup();
        nanoReady = true;
        nanoError = '';
        _nanoRetry?.cancel();
        note(t('✨ Gemini Nano prêt', '✨ Gemini Nano ready'));
      } else {
        nanoError = st.startsWith('error') ? st : '';
        _log.info('Gemini Nano pas prêt ($st)');
      }
      nanoState = st.startsWith('error') ? 'erreur' : st;
    } catch (e) {
      nanoError = '$e';
      nanoState = 'erreur';
    } finally {
      _nanoPreparing = false;
      onChange();
    }
    if (!nanoReady) {
      _nanoRetry?.cancel();
      _nanoRetry = Timer(const Duration(minutes: 1), prepareNano);
    }
  }

  void dispose() {
    _nanoRetry?.cancel();
    asr?.dispose();
  }
}
