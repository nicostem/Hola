import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../engines/asr.dart';
import '../engines/languages.dart';
import '../engines/phrases.dart';
import '../hub/glasses.dart';
import '../hub/journal.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/flags.dart';
import '../ui/theme.dart';

class Exchange {
  Exchange(this.heard, this.translated, this.lang);
  final String heard; // phrase entendue (langue étrangère)
  final String translated; // traduction dans la langue de l'utilisateur
  final String lang; // langue entendue (pour le drapeau)
  final List<Suggestion> all = [];
  bool aiSuggested = false;
  String engine = '';
  final DateTime time = DateTime.now();
}

/// Traduction en direct : une langue étrangère entendue → la langue de l'utilisateur,
/// affichée et dite dans les lunettes (ex-app « Halo Allemand »).
class TranslateModule extends HaloModule {
  @override
  String get id => 'traduction';
  @override
  String get title => t('Traduction', 'Translate');
  @override
  String get subtitle =>
      t('${languageOf(src).fr} → français, dit dans les lunettes', '${languageOf(src).en} → English, spoken in your glasses');
  @override
  String get tagline => t('On parle ${languageOf(src).fr.toLowerCase()} ?', 'Speaking ${languageOf(src).en}?');
  @override
  PixelArt get icon => PxIcons.translate;
  @override
  int get tint => 0xFFDCEBFA;
  @override
  int get deep => 0xFF2F5F8E;
  @override
  int get haloColor => HaloColor.skyblue;
  @override
  String get status {
    final n = hub.journal.countToday('tr');
    if (isActive && hub.running) return listening ? t('écoute · $n phrases', 'listening · $n lines') : t('en pause', 'paused');
    return n == 0 ? languageOf(src).name : t('$n phrases aujourd’hui', '$n lines today');
  }

  @override
  String get gestures => t('Clic : répéter / couper la voix · ${suggestionsOn ? 'Double clic : réponses · ' : ''}Appui long : pause · Tap : réafficher',
      'Click: repeat / stop the voice · ${suggestionsOn ? 'Double click: replies · ' : ''}Long press: pause · Tap: show again');

  // réglages
  String src = 'de'; // langue entendue
  String get mine => I18n.lang; // langue de l'utilisateur
  String? voiceName;
  double rate = 1.0;
  double textSize = 28;
  bool suggestionsOn = false;
  bool useNano = true;
  int micGain = 8;
  bool forceSource = false;
  bool livePreview = true; // texte affiché pendant que la personne parle
  bool _partialBusy = false;

  /// Phrase pas encore finie : on montre déjà ce qui a été compris (en gris).
  Future<void> _onPartial(Float32List audio) async {
    final asr = hub.voice.asr;
    if (asr == null || _partialBusy || _processing || !isActive || !hub.running) return;
    _partialBusy = true;
    try {
      final r = await asr.transcribe(audio).timeout(const Duration(seconds: 8));
      final text = hub.voice.fix(r.text.trim());
      if (text.isEmpty || looksLikeHallucination(text) || _processing) return;
      final shown = text.length > 140 ? '…${text.substring(text.length - 140)}' : text;
      await glasses.show(
        [Block('$shown …', HaloColor.grey, 18, maxLines: 5)],
        arcs: haloRing(HaloColor.skyblue, span: 30),
        top: 56,
        bottom: 222,
      );
    } catch (_) {
    } finally {
      _partialBusy = false;
    }
  }
  double amplification = 3.0;
  double sensitivity = 0.6;

  // état
  bool listening = true;
  bool speaking = false;
  int busy = 0;
  int micState = -1;
  bool _leAudioWarned = false;
  final _queue = Queue<Float32List>();
  bool _processing = false;
  Future<void> _speechChain = Future.value();
  final List<Exchange> history = [];
  Exchange? get last => history.isEmpty ? null : history.last;

  @override
  Future<void> init() async {
    final p = hub.prefs;
    src = p.getString('srcLang') ?? 'de';
    useNano = p.getBool('useNano') ?? true;
    voiceName = p.getString('voice_${I18n.lang}');
    rate = p.getDouble('rate') ?? 1.0;
    textSize = p.getDouble('textSize2') ?? 28;
    suggestionsOn = p.getBool('suggestions') ?? false;
    micGain = p.getInt('micGain') ?? 8;
    forceSource = p.getBool('forceGerman') ?? false;
    amplification = p.getDouble('amplification') ?? 3.0;
    sensitivity = p.getDouble('sensitivity') ?? 0.6;
    if (src == mine) src = mine == 'en' ? 'de' : 'en';
  }

  Future<void> save() async {
    final p = hub.prefs;
    await p.setString('srcLang', src);
    await p.setBool('useNano', useNano);
    if (voiceName != null) await p.setString('voice_${I18n.lang}', voiceName!);
    await p.setDouble('rate', rate);
    await p.setDouble('textSize2', textSize);
    await p.setBool('suggestions', suggestionsOn);
    await p.setInt('micGain', micGain);
    await p.setBool('forceGerman', forceSource);
    await p.setDouble('amplification', amplification);
    await p.setDouble('sensitivity', sensitivity);
  }

  /// Change la langue entendue (et prépare les modèles de traduction).
  Future<void> setSource(String code) async {
    if (code == mine) return;
    src = code;
    await save();
    hub.refresh();
    if (isActive) {
      unawaited(hub.voice.prepareTranslator(src, mine).then((_) => redraw()).catchError((Object _) {}));
    }
  }

  /// La langue de l'app a changé : la voix et la traduction suivent.
  void languageChanged() {
    voiceName = hub.prefs.getString('voice_${I18n.lang}');
    if (src == mine) src = mine == 'en' ? 'de' : 'en';
    hub.voice.translatorReady = false;
  }

  bool get _ready => hub.voice.asrReady && hub.voice.translatorReady;

  @override
  Future<void> enter() async {
    final v = hub.voice;
    v.listener = onUtterance;
    v.partialListener = livePreview ? _onPartial : null;
    v.detector
      ..amplification = amplification
      ..configure(minSilence: 0.45, maxSpeech: 14);
    v.detector.sensitivity = sensitivity;
    if (!_ready) {
      await _showLoading();
      try {
        await Future.wait([v.prepareAsr(), v.prepareTranslator(src, mine), v.prepareTts(mine)]);
      } catch (e) {
        if (isActive) await _showMessage(t('Oups', 'Oops'), '$e', HaloColor.red);
        return;
      }
      if (!isActive) return;
    }
    unawaited(v.prepareTts(mine).then((_) {
      if ((voiceName == null || !v.voices.any((x) => x.name == voiceName)) && v.voices.isNotEmpty) {
        voiceName = v.voices.firstWhere((x) => !x.network, orElse: () => v.voices.first).name;
      }
    }));
    listening = true;
    await _setListening(true, announce: false);
    await showIdle();
    hub.note(t('🎧 Traduction : écoute active', '🎧 Translate: listening'));
  }

  @override
  Future<void> exit() async {
    glasses.speaker?.cancel();
    hub.voice.listener = null;
    hub.voice.partialListener = null;
    hub.voice.detector.reset();
    await glasses.listen(false);
    await glasses.status(stNone);
    micState = -1;
  }

  @override
  Future<void> redraw() async {
    if (!_ready) return _showLoading();
    if (!listening) return showPause();
    final l = last;
    if (l != null && DateTime.now().difference(l.time) < const Duration(seconds: 30)) return showTranslation(l);
    return showIdle();
  }

  // ------------------------------------------------------------ gestes

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        if (speaking) {
          glasses.speaker?.cancel();
        } else if (last != null) {
          unawaited(showTranslation(last!));
          await speak(last!.translated);
        }
      case inDouble:
        if (suggestionsOn) {
          await showSuggestions();
        } else if (last != null) {
          await showTranslation(last!);
        }
      case inLong:
        await setListening(!listening);
      case inTap:
        if (last != null) await showTranslation(last!);
      case inDoubleTap:
        await showIdle();
    }
  }

  @override
  void onMicState(int st) {
    if (st != micState) {
      hub.note(switch (st) {
        1 => t('🎙 Micro des lunettes actif', '🎙 Glasses microphone on'),
        2 => t('⚠️ Micro pris par le téléphone (LE Audio)', '⚠️ Microphone taken by the phone (LE Audio)'),
        _ => t('🎙 Micro arrêté', '🎙 Microphone off'),
      });
    }
    micState = st;
    if (st == 2 && !_leAudioWarned) {
      _leAudioWarned = true;
      unawaited(_showMessage(t('Micro occupé', 'Mic busy'),
          t('le téléphone utilise les lunettes comme casque', 'the phone is using the glasses as a headset'), HaloColor.yellow));
    }
    if (st == 1) _leAudioWarned = false;
    hub.refresh();
  }

  Future<void> setListening(bool on) => _setListening(on, announce: true);

  Future<void> _setListening(bool on, {required bool announce}) async {
    listening = on;
    hub.voice.detector.reset();
    hub.voice.detector.enabled = on;
    await glasses.listen(on, gain: micGain);
    if (announce) {
      hub.note(on ? t('🎧 Écoute active', '🎧 Listening') : t('⏸ Écoute en pause', '⏸ Paused'));
      on ? await showIdle() : await showPause();
    }
    await _status();
    hub.refresh();
  }

  Future<void> _status() async {
    if (!isActive) return;
    await glasses.status(speaking ? stSpeak : (busy > 0 ? stThink : (listening ? stListen : stPause)));
  }

  Future<void> _think(int delta) async {
    busy = math.max(0, busy + delta);
    await _status();
    hub.refresh();
  }

  // ------------------------------------------------------------ écrans des lunettes

  List<Arc> get _ring => haloRing(HaloColor.skyblue, at: 180, span: 70);

  Future<void> _showLoading() => _showMessage(
      t('Préparation', 'Getting ready'), hub.voice.setup.isEmpty ? t('un instant…', 'one moment…') : hub.voice.setup, HaloColor.skyblue);

  Future<void> _showMessage(String title, String text, int color) => glasses.show(
        [Block(text, HaloColor.grey, 17, maxLines: 4)],
        arcs: _ring,
        arts: [Art(Mascot.listening, 104, 40, scale: 3)],
        labels: [Label(title, 128, 98, color, 20, font: HaloFont.arcade)],
        top: 138,
        bottom: 222,
      );

  Future<void> showIdle() => glasses.show(
        [Block(t('J’écoute…', 'Listening…'), HaloColor.grey, 20)],
        arcs: _ring,
        shapes: flagsHeader(src, mine),
        arts: [Art(Mascot.listening, 104, 86, scale: 3)],
        top: 140,
        bottom: 200,
      );

  Future<void> showPause() => glasses.show(
        [Block(t('appui long pour reprendre', 'long press to resume'), HaloColor.grey, 16)],
        arcs: haloRing(HaloColor.grey, at: 180, span: 70),
        arts: [Art(Mascot.sleeping, 104, 54, scale: 3)],
        labels: [Label('Pause', 128, 112, HaloColor.white, 22, font: HaloFont.arcade)],
        top: 156,
        bottom: 210,
      );

  /// Traduction en grand ; si elle est trop longue, elle défile par pages.
  Future<void> showTranslation(Exchange ex) async {
    Block make(String s) => Block(s, HaloColor.white, textSize);
    final pages = paginate(ex.translated, make, top: flagsBottom, bottom: 226, minScale: 0.85);
    final gen = glasses.newGen();
    for (var i = 0; i < pages.length; i++) {
      if (gen != glasses.gen) return;
      await glasses.show(
        [make(pages[i]), if (pages.length > 1) Block('${i + 1}/${pages.length}', HaloColor.grey, 14)],
        arcs: _ring,
        shapes: flagsHeader(ex.lang, mine),
        top: flagsBottom,
        bottom: 226,
        gen: gen,
      );
      if (i < pages.length - 1) {
        final words = pages[i].split(' ').length;
        await Future.delayed(Duration(milliseconds: math.max(3000, words * 450)));
      }
    }
  }

  Future<void> showSuggestions() async {
    final ex = last;
    if (ex == null) return;
    final v = hub.voice;
    if (useNano && v.nanoReady && !ex.aiSuggested) {
      ex.aiSuggested = true;
      await _think(1);
      try {
        final ctx = _context(4)..removeLast();
        final ai = await v.nano.suggest(ex.heard, ex.translated, ctx, src: src, tgt: mine).timeout(const Duration(seconds: 12));
        if (ai.isNotEmpty) {
          ex.all
            ..clear()
            ..addAll(ai.map((p) => Suggestion(p.$1, p.$2)));
          hub.refresh();
        }
      } catch (e) {
        hub.note('Gemini Nano : $e');
      } finally {
        await _think(-1);
      }
    }
    final sugs = ex.all.take(2).toList();
    if (sugs.isEmpty) {
      await _showMessage(t('Rien', 'Nothing'), t('pas de réponse toute faite pour cette phrase', 'no ready-made reply for this one'), HaloColor.grey);
      return;
    }
    await glasses.show(
      [
        for (final s in sugs) ...[
          Block(s.de, HaloColor.skyblue, textSize * 0.8, maxLines: 2),
          Block(s.fr, HaloColor.grey, math.max(15, textSize * 0.52), maxLines: 1),
        ],
      ],
      arcs: haloRing(HaloColor.green, at: 180, span: 70),
      labels: [Label(t('À dire', 'Say'), 128, 30, HaloColor.green, 18, font: HaloFont.arcade)],
      top: 66,
      bottom: 228,
    );
  }

  // ------------------------------------------------------------ voix

  Future<void> speak(String text) {
    final next = _speechChain.then((_) => _speakNow(text)).catchError((Object e) => hub.note('⚠️ Voix : $e'));
    _speechChain = next;
    return next;
  }

  Future<void> _speakNow(String text) async {
    final spk = glasses.speaker;
    if (spk == null || text.isEmpty || !glasses.soundOn) return;
    try {
      await hub.voice.prepareTts(mine);
      final (audio, r) =
          await hub.voice.tts.synthesize(text, voice: voiceName, rate: rate, lang: mine).timeout(const Duration(seconds: 15));
      speaking = true;
      await _status();
      final secs = audio.length / r;
      await spk.play(audio, r).timeout(Duration(milliseconds: (secs * 1000 + 8000).round()), onTimeout: () {
        spk.cancel();
        hub.note(t('⚠️ Voix interrompue (délai dépassé)', '⚠️ Voice stopped (timeout)'));
      });
    } catch (e) {
      hub.note('⚠️ Voix : $e');
    } finally {
      speaking = false;
      await _status();
    }
  }

  // ------------------------------------------------------------ phrases entendues

  List<(String, String)> _context(int n) =>
      history.reversed.take(n).toList().reversed.map((e) => (e.heard, e.translated)).toList();

  Future<(String, String)> _translate(String said) async {
    final v = hub.voice;
    if (useNano && v.nanoReady) {
      try {
        final out = await v.nano.translate(said, _context(3), src: src, tgt: mine).timeout(const Duration(seconds: 12));
        if (out.isNotEmpty) return (out, 'Gemini');
      } catch (e) {
        hub.note('Gemini Nano : $e → ML Kit');
      }
    }
    return (await v.translator.translate(said, src, mine).timeout(const Duration(seconds: 15)), 'ML Kit');
  }

  @override
  void onUtterance(Float32List audio) {
    _queue.add(audio);
    if (!_processing) _drain();
  }

  Future<void> _drain() async {
    _processing = true;
    while (_queue.isNotEmpty) {
      final audio = _queue.removeFirst();
      try {
        await _process(audio);
      } catch (e) {
        hub.note('⚠️ $e');
        await glasses.status(stError);
      }
    }
    _processing = false;
  }

  Future<void> _process(Float32List audio) async {
    final asr = hub.voice.asr;
    if (asr == null || !isActive) return;
    await _think(1);
    try {
      final sw = Stopwatch()..start();
      final raw = await asr.transcribe(audio, forceGerman: forceSource && src == 'de').timeout(const Duration(seconds: 30));
      final r0 = AsrResult(raw.lang, hub.voice.fix(raw.text), raw.ms);
      var r = r0;
      if (asr.kind == 'parakeet' && r0.text.isNotEmpty) {
        final lang = forceSource ? src : await detectTextLanguage(r0.text, expect: src, mine: mine);
        r = AsrResult(lang, r0.text, r0.ms);
      }
      if (r.text.isEmpty || looksLikeHallucination(r.text)) return;
      if (!r.isLang(src)) {
        final preview = r.text.length > 40 ? '${r.text.substring(0, 40)}…' : r.text;
        hub.note(t('(ignoré, langue « ${r.lang} » : $preview)', '(skipped, language “${r.lang}”: $preview)'));
        return;
      }
      final asrMs = sw.elapsedMilliseconds;
      if (_isMyReply(r.text)) {
        hub.note('🗣 ${t('Vous', 'You')} : ${r.text}');
        return;
      }
      final t1 = sw.elapsedMilliseconds;
      final (out, engine) = await _translate(r.text);
      final trMs = sw.elapsedMilliseconds - t1;
      final ex = Exchange(r.text, out, r.lang == 'lb' ? 'lb' : src)..engine = engine;
      if (src == 'de' && mine == 'fr') ex.all.addAll(suggestReplies(r.text, contextualOnly: true));
      history.add(ex);
      if (history.length > 60) history.removeAt(0);
      hub.journal.add(JournalEntry('tr', out, detail: r.text, badge: ex.lang));
      hub.refresh();
      String sec(int ms) => (ms / 1000).toStringAsFixed(1);
      hub.note('👂 [${r.lang}] ${r.text} → $out  (${sec(asrMs)} s + $engine ${sec(trMs)} s)');
      if (!isActive) return;
      unawaited(speak(out));
      unawaited(showTranslation(ex));
    } finally {
      await _think(-1);
    }
  }

  bool _isMyReply(String text) {
    final ex = last;
    if (ex == null || ex.all.isEmpty || !suggestionsOn) return false;
    final n = _norm(text);
    return ex.all.any((s) => _similarity(n, _norm(s.de)) > 0.6);
  }

  // ------------------------------------------------------------ téléphone

  void _set(VoidCallback f) {
    f();
    hub.refresh();
  }

  Future<void> pickLanguage(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Px.bg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.75,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Text(t('Quelle langue entends-tu ?', 'Which language do you hear?'), style: Px.title(20)),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: [
                  for (final l in languages.where((l) => l.code != mine))
                    ListTile(
                      leading: PixelFlag(l.code, width: 30, height: 20),
                      title: Text(l.name, style: Px.body(16, bold: l.code == src)),
                      subtitle: Text(l.native, style: Px.body(13, color: Px.sub)),
                      trailing: l.code == src ? const Icon(Icons.check_circle, color: Px.ink) : null,
                      onTap: () => Navigator.pop(ctx, l.code),
                    ),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
    if (choice != null) await setSource(choice);
  }

  @override
  Widget buildPanel(BuildContext context) {
    final v = hub.voice;
    final running = isActive && hub.running;
    final deepC = Color(deep);
    final micText = switch (micState) {
      1 => t('micro actif', 'mic on'),
      2 => t('micro pris par le téléphone ⚠️', 'mic taken by the phone ⚠️'),
      0 => t('micro arrêté', 'mic off'),
      _ => t('micro…', 'mic…'),
    };
    final shown = history.reversed.take(12).toList().reversed.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PxCard(
        tint: Color(tint),
        onTap: () => pickLanguage(context),
        child: Row(children: [
          PixelFlag(src, width: 36, height: 24),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 10), child: Icon(Icons.arrow_forward_rounded, size: 20)),
          PixelFlag(mine, width: 36, height: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${languageOf(src).name} › ${languageOf(mine).name}', style: Px.title(16, color: deepC)),
              Text(t('Touche pour changer de langue', 'Tap to change language'), style: Px.body(13, color: deepC)),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: deepC),
        ]),
      ),
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(color: Px.dark, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(shape: BoxShape.circle, color: running && listening ? const Color(0xFFFF5C8A) : Px.sub)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  running
                      ? (busy > 0 ? t('Je traduis…', 'Translating…') : (listening ? t('J’écoute…', 'Listening…') : 'Pause'))
                      : t('Lance la traduction sur les lunettes', 'Start translating on the glasses'),
                  style: Px.px(14, color: Px.onDark)),
            ),
            if (running) Text(micText, style: Px.body(12, color: Px.onDarkSub)),
          ]),
          if (v.setup.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(v.setup, style: Px.body(13, color: Px.onDark)),
            const SizedBox(height: 6),
            PxProgress(v.progress, color: const Color(0xFF7EC4FF)),
          ],
        ]),
      ),
      if (shown.isEmpty)
        PxCard(
          child: Row(children: [
            PixelArtView(Mascot.happyInk, scale: 3),
            const SizedBox(width: 14),
            Expanded(
              child: Text(t('Les phrases entendues et leur traduction s’afficheront ici, comme une conversation.',
                  'What you hear and its translation will show up here, like a chat.'), style: Px.body(14, color: Px.sub)),
            ),
          ]),
        ),
      for (final ex in shown) _bubble(ex, ex == last && running),
      if (suggestionsOn && last != null && last!.all.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
          child: Text(t('RÉPONDRE EN ${languageOf(src).fr.toUpperCase()}', 'REPLY IN ${languageOf(src).en.toUpperCase()}'),
              style: Px.px(12, color: Px.sub)),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in last!.all.take(3))
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: Px.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: const Color(0xFFBFD8F0))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.de, style: Px.title(14, weight: FontWeight.w600)),
                Text(s.fr, style: Px.body(12, color: Px.sub)),
              ]),
            ),
        ]),
        const SizedBox(height: 12),
      ],
      if (running)
        Row(children: [
          Expanded(
            child: PxButton(t('Répéter', 'Repeat'), onPressed: last == null
                ? null
                : () {
                    showTranslation(last!);
                    speak(last!.translated);
                  }),
          ),
          const SizedBox(width: 10),
          Expanded(child: PxButton(listening ? 'Pause' : t('Reprendre', 'Resume'), filled: false, onPressed: () => setListening(!listening))),
          if (suggestionsOn) ...[
            const SizedBox(width: 10),
            PxButton(t('Réponses', 'Replies'), filled: false, onPressed: last == null ? null : showSuggestions),
          ],
        ]),
      const SizedBox(height: 8),
      SectionTitle(t('Réglages', 'Settings')),
      PxCard(
        child: Column(children: [
          PxSlider(
              label: t('Taille du texte', 'Text size'),
              valueText: '${textSize.round()}',
              value: textSize,
              min: 18,
              max: 40,
              divisions: 11,
              onChanged: (x) => _set(() => textSize = x),
              onChangeEnd: (_) => save()),
          PxSwitch(
            label: t('Réponses suggérées (double clic)', 'Suggested replies (double click)'),
            help: t('Avec Gemini Nano : 2 réponses adaptées.', 'With Gemini Nano: 2 tailored replies.'),
            value: suggestionsOn,
            onChanged: (x) => _set(() {
              suggestionsOn = x;
              save();
            }),
          ),
          PxSwitch(
            label: t('Traduction par Gemini Nano', 'Translate with Gemini Nano'),
            help: t('Plus naturelle, tient compte de la conversation (${v.nanoState}). Sinon ML Kit.',
                'More natural, follows the conversation (${v.nanoState}). Otherwise ML Kit.'),
            value: useNano,
            onChanged: (x) => _set(() {
              useNano = x;
              save();
            }),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: v.voices.any((x) => x.name == voiceName) ? voiceName : null,
                hint: Text(t('Voix', 'Voice'), style: Px.body(15)),
                items: v.voices.map((x) => DropdownMenuItem(value: x.name, child: Text(x.label, style: Px.body(15)))).toList(),
                onChanged: (x) => _set(() {
                  voiceName = x;
                  save();
                }),
              ),
            ),
            const SizedBox(width: 8),
            PxButton(t('Tester', 'Test'), small: true, filled: false,
                onPressed: running ? () => speak(t('Bonjour, voici ma voix.', 'Hello, this is my voice.')) : null),
          ]),
          PxSlider(
              label: t('Débit de la voix', 'Voice speed'),
              valueText: rate.toStringAsFixed(2),
              value: rate,
              min: 0.6,
              max: 1.4,
              divisions: 8,
              onChanged: (x) => _set(() => rate = x),
              onChangeEnd: (_) => save()),
          PxSlider(
              label: t('Sensibilité de détection', 'Detection sensitivity'),
              valueText: '${(sensitivity * 100).round()} %',
              help: t('Plus haut = entend mieux les voix lointaines', 'Higher = hears distant voices better'),
              value: sensitivity,
              min: 0,
              max: 1,
              divisions: 10,
              onChanged: (x) => _set(() {
                    sensitivity = x;
                    if (isActive) v.detector.sensitivity = x;
                  }),
              onChangeEnd: (_) => save()),
          PxSlider(
              label: t('Amplification du son', 'Sound boost'),
              valueText: '×${amplification.toStringAsFixed(1)}',
              value: amplification,
              min: 1,
              max: 8,
              divisions: 14,
              onChanged: (x) => _set(() {
                    amplification = x;
                    if (isActive) v.detector.amplification = x;
                  }),
              onChangeEnd: (_) => save()),
          PxSlider(
              label: t('Gain du micro des lunettes', 'Glasses mic gain'),
              valueText: '$micGain',
              value: micGain.toDouble(),
              min: 0,
              max: 10,
              divisions: 10,
              onChanged: (x) => _set(() => micGain = x.round()),
              onChangeEnd: (_) => save()),
          PxSwitch(
            label: t('Tout traiter comme du ${languageOf(src).fr.toLowerCase()}', 'Treat everything as ${languageOf(src).en}'),
            help: t('Si la langue n’est pas reconnue. Ne parlez pas ${languageOf(mine).fr.toLowerCase()} pendant ce temps.',
                'If the language isn’t detected. Don’t speak ${languageOf(mine).en} meanwhile.'),
            value: forceSource,
            onChanged: (x) => _set(() {
              forceSource = x;
              save();
            }),
          ),
        ]),
      ),
    ]);
  }

  Widget _bubble(Exchange ex, bool onScreen) => Padding(
        padding: const EdgeInsets.only(bottom: 10, right: 30),
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(
              color: Px.card,
              borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20), topRight: Radius.circular(20), bottomRight: Radius.circular(20), bottomLeft: Radius.circular(6)),
              border: Border.all(color: onScreen ? Px.ink : Px.line, width: onScreen ? 2 : 1),
              boxShadow: onScreen ? const [BoxShadow(color: Color(0xFF7EC4FF), offset: Offset(4, 4))] : null,
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.only(top: 3, right: 8), child: PixelFlag(ex.lang, width: 18, height: 12)),
                Expanded(child: Text(ex.heard, style: Px.body(13, color: Px.sub))),
              ]),
              const SizedBox(height: 3),
              Text(ex.translated, style: Px.title(onScreen ? 18 : 16, weight: FontWeight.w600)),
              if (onScreen) ...[
                const SizedBox(height: 4),
                Text('${ex.engine.toUpperCase()} · ${t('affiché dans les lunettes', 'on your glasses')}', style: Px.px(11, color: Color(deep))),
              ],
            ]),
          ),
          if (onScreen) Positioned(top: -10, right: -8, child: Sticker(t('À l’écran', 'On screen'), bg: Px.gold, fg: Px.ink)),
        ]),
      );
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), '').trim();

double _similarity(String a, String b) {
  if (a.isEmpty && b.isEmpty) return 1;
  final m = a.length, n = b.length;
  var prev = List<int>.generate(n + 1, (j) => j);
  for (var i = 1; i <= m; i++) {
    final cur = List<int>.filled(n + 1, 0)..[0] = i;
    for (var j = 1; j <= n; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
    }
    prev = cur;
  }
  return 1 - prev[n] / math.max(m, n);
}
