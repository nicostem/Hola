import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../engines/asr.dart';
import '../engines/myths.dart';
import '../engines/verdict.dart';
import '../hub/glasses.dart';
import '../hub/journal.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';

/// Bullshit-o-mètre : vérifie ce qui se dit autour (ex-app « halo-bullshit »).
class BullshitModule extends HaloModule {
  @override
  String get id => 'bullshit';
  @override
  String get title => 'Bullshit';
  @override
  String get subtitle => t('Vérifie ce qui se dit, en direct', 'Fact-checks what people say, live');
  @override
  String get tagline => t('Prêt à démasquer', 'Myth buster');
  @override
  PixelArt get icon => PxIcons.bullshit;
  @override
  int get tint => 0xFFFFE0EC;
  @override
  int get deep => 0xFF8A2E55;
  @override
  int get haloColor => HaloColor.pink;
  @override
  String get status {
    final n = hub.journal.countToday('bs', where: (e) => (e.score ?? 0) > 55);
    if (isActive && hub.running) return listening ? t('écoute…', 'listening…') : t('en pause', 'paused');
    return n == 0 ? t('prêt', 'ready') : t('$n démasqués', '$n busted');
  }

  @override
  String get gestures => t('Appui long : pause / reprise · Tap : revoir le dernier verdict', 'Long press: pause / resume · Tap: last verdict again');

  double textSize = 26;
  int micGain = 8;
  double amplification = 2.0;
  double sensitivity = 0.6;

  bool listening = true;
  int busy = 0;
  int micState = -1;
  final _queue = Queue<Float32List>();
  bool _processing = false;
  DateTime _verdictShownAt = DateTime(2000);
  final List<String> _heard = [];
  final List<Verdict> verdicts = [];
  final testCtrl = TextEditingController();

  @override
  Future<void> init() async {
    final p = hub.prefs;
    textSize = p.getDouble('bsTextSize2') ?? 26;
    micGain = p.getInt('bsMicGain') ?? 8;
    amplification = p.getDouble('amplification2') ?? 2.0;
    sensitivity = p.getDouble('bsSensitivity') ?? 0.6;
  }

  Future<void> save() async {
    final p = hub.prefs;
    await p.setDouble('bsTextSize2', textSize);
    await p.setInt('bsMicGain', micGain);
    await p.setDouble('amplification2', amplification);
    await p.setDouble('bsSensitivity', sensitivity);
  }

  @override
  Future<void> enter() async {
    final v = hub.voice;
    v.listener = onUtterance;
    v.detector
      ..amplification = amplification
      ..configure(minSilence: 0.9, maxSpeech: 20);
    v.detector.sensitivity = sensitivity;
    if (!v.asrReady) {
      await _showMessage(t('Préparation', 'Getting ready'), v.setup.isEmpty ? t('un instant…', 'one moment…') : v.setup);
      try {
        await v.prepareAsr();
      } catch (e) {
        if (isActive) await _showMessage(t('Oups', 'Oops'), '$e');
        return;
      }
      if (!isActive) return;
    }
    unawaited(v.prepareNano());
    listening = true;
    await _setListening(true, announce: false);
    await showIdle();
    hub.note(t('🎧 Bullshit-o-mètre : écoute active', '🎧 Bullshit-o-meter: listening'));
  }

  @override
  Future<void> exit() async {
    hub.voice.listener = null;
    hub.voice.detector.reset();
    await glasses.listen(false);
    await glasses.status(stNone);
    micState = -1;
  }

  @override
  Future<void> redraw() async {
    if (!hub.voice.asrReady) return _showMessage(t('Préparation', 'Getting ready'), hub.voice.setup);
    if (!listening) return showPause();
    if (verdicts.isNotEmpty && DateTime.now().difference(verdicts.last.time) < const Duration(seconds: 30)) {
      return showVerdict(verdicts.last);
    }
    return showIdle();
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inLong:
        await setListening(!listening);
      case inTap:
      case inDouble:
        if (verdicts.isNotEmpty) await showVerdict(verdicts.last);
      case inDoubleTap:
      case inClick:
        await showIdle();
    }
  }

  @override
  void onMicState(int st) {
    micState = st;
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
    await glasses.status(busy > 0 ? stThink : (listening ? stListen : stPause));
  }

  Future<void> _think(int delta) async {
    busy = math.max(0, busy + delta);
    await _status();
    hub.refresh();
  }

  // ------------------------------------------------------------ écrans des lunettes

  Future<void> _showMessage(String title, String text) => glasses.show(
        [Block(text, HaloColor.grey, 17, maxLines: 4)],
        arcs: gaugeRing(null),
        arts: [Art(Mascot.listening, 104, 44, scale: 3)],
        labels: [Label(title, 128, 102, HaloColor.pink, 20, font: HaloFont.arcade)],
        top: 140,
        bottom: 222,
      );

  Future<void> showIdle() => glasses.show(
        [Block(t('J’écoute…', 'Listening…'), HaloColor.grey, 20)],
        arcs: gaugeRing(null),
        arts: [Art(Mascot.listening, 104, 66, scale: 3)],
        top: 128,
        bottom: 190,
      );

  Future<void> showPause() => glasses.show(
        [Block(t('appui long pour reprendre', 'long press to resume'), HaloColor.grey, 16)],
        arcs: gaugeRing(null),
        arts: [Art(Mascot.sleeping, 104, 54, scale: 3)],
        labels: [Label('Pause', 128, 112, HaloColor.white, 22, font: HaloFont.arcade)],
        top: 156,
        bottom: 210,
      );

  Future<void> showHeard(String text, String note) async {
    if (DateTime.now().difference(_verdictShownAt) < const Duration(seconds: 6)) return;
    await glasses.show(
      [
        Block(text, HaloColor.white, math.max(16, textSize * 0.7), maxLines: 4),
        Block(note, HaloColor.grey, 14),
      ],
      arcs: gaugeRing(null),
      top: 58,
      bottom: 228,
    );
  }

  Future<void> showVerdict(Verdict v) {
    final face = v.score > 55 ? Mascot.frown : Mascot.happy;
    return glasses.show(
      [
        Block(t('${v.level.label} !', '${v.level.label}!'), v.level.haloColor, textSize, bold: true, maxLines: 2, font: HaloFont.arcade),
        Block(v.short, HaloColor.white, math.max(16, textSize * 0.7), maxLines: 3),
        Block('${v.score}/100${v.unsure ? t(' · pas sûr', ' · not sure') : ''}', HaloColor.grey, 13),
      ],
      arcs: gaugeRing(v.score),
      arts: [Art(face, 112, 42, scale: 2)],
      top: 74,
      bottom: 230,
    );
  }

  // ------------------------------------------------------------ vérification

  Future<Verdict?> _judge(String text, {List<String> before = const []}) async {
    final myth = matchMyth(text);
    if (myth != null) return myth;
    final v = hub.voice;
    if (!v.nanoReady) return null;
    return v.nano.factCheck(text, before: before).timeout(const Duration(seconds: 20));
  }

  Future<void> check(String text, {List<String> before = const [], bool announceNothing = false}) async {
    final v = hub.voice;
    await _think(1);
    if (!announceNothing) unawaited(showHeard(text, t('analyse…', 'checking…')));
    try {
      final sw = Stopwatch()..start();
      final verdict = await _judge(text, before: before);
      final secs = (sw.elapsedMilliseconds / 1000).toStringAsFixed(1);
      if (verdict == null && !v.nanoReady) {
        hub.note(t('· pas une idée reçue connue, et Gemini Nano pas prêt (${v.nanoState})',
            '· not a known myth, and Gemini Nano isn’t ready (${v.nanoState})'));
        if (!announceNothing) unawaited(showHeard(text, t('IA du téléphone pas prête', 'phone AI not ready')));
        return;
      }
      if (verdict == null) {
        final raw = v.nano.lastRaw.replaceAll('\n', ' ⏎ ');
        hub.note('· ${t('rien à vérifier', 'nothing to check')} ($secs s) — Nano : « ${raw.length > 160 ? '${raw.substring(0, 160)}…' : raw} »');
        if (!announceNothing) unawaited(showHeard(text, t('rien à vérifier', 'nothing to check')));
        if (announceNothing && hub.running && isActive) {
          await glasses.show([
            Block(t('Rien à vérifier', 'Nothing to check'), HaloColor.grey, textSize * 0.8, bold: true),
            Block(t('opinion ou phrase trop vague', 'opinion or too vague'), HaloColor.grey, 16),
          ], arcs: gaugeRing(null), top: 70, bottom: 220);
        }
        return;
      }
      verdicts.add(verdict);
      if (verdicts.length > 60) verdicts.removeAt(0);
      hub.journal.add(JournalEntry('bs', verdict.claim, detail: verdict.short, badge: verdict.level.label, score: verdict.score));
      hub.refresh();
      hub.note('⚖️ ${verdict.score}/100 ${verdict.level.label} — ${verdict.claim} (${verdict.source}, $secs s)');
      _verdictShownAt = DateTime.now();
      if (isActive) {
        unawaited(glasses.sound(verdict.score > 55 ? sndHit : sndPickup));
        unawaited(showVerdict(verdict));
      }
    } catch (e) {
      hub.note('⚠️ ${t('Vérification', 'Check')} : $e');
      _verdictShownAt = DateTime(2000);
      if (!announceNothing) unawaited(showHeard(text, t('erreur d’analyse', 'check failed')));
    } finally {
      await _think(-1);
    }
  }

  @override
  void onUtterance(Float32List audio) {
    while (_queue.length >= 2) {
      _queue.removeFirst(); // temps réel : on saute les vieilles phrases
    }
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
      }
    }
    _processing = false;
  }

  Future<void> _process(Float32List audio) async {
    final asr = hub.voice.asr;
    if (asr == null || !isActive) return;
    await _think(1);
    String text;
    try {
      text = hub.voice.fix((await asr.transcribe(audio).timeout(const Duration(seconds: 30))).text);
    } finally {
      await _think(-1);
    }
    if (text.isEmpty || looksLikeHallucination(text)) return;
    final before = List<String>.of(_heard.length > 2 ? _heard.sublist(_heard.length - 2) : _heard);
    _heard.add(text);
    if (_heard.length > 8) _heard.removeAt(0);
    hub.note('👂 $text');
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    if (words >= 4) {
      await check(text, before: before);
    } else {
      unawaited(showHeard(text, t('trop court', 'too short')));
    }
  }

  // ------------------------------------------------------------ téléphone

  void _set(VoidCallback f) {
    f();
    hub.refresh();
  }

  @override
  Widget buildPanel(BuildContext context) {
    final v = hub.voice;
    final running = isActive && hub.running;
    Future<void> go() async {
      final s = testCtrl.text.trim();
      if (s.isEmpty) return;
      FocusManager.instance.primaryFocus?.unfocus();
      await check(s, announceNothing: true);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(color: Px.dark, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            PixelArtView(running && listening ? Mascot.listening : Mascot.sleeping, scale: 2.5),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                    running
                        ? (busy > 0 ? t('J’analyse…', 'Checking…') : (listening ? t('J’écoute et je vérifie', 'Listening and checking') : 'Pause'))
                        : t('Lance le Bullshit-o-mètre sur les lunettes', 'Start the Bullshit-o-meter on the glasses'),
                    style: Px.title(16, color: Px.onDark)),
                Text('Gemini Nano${t(' : ', ': ')}${v.nanoState} · ${myths.length} ${t('idées reçues connues', 'known myths')}',
                    style: Px.body(12, color: Px.onDarkSub)),
              ]),
            ),
          ]),
          if (!v.nanoReady && v.nanoError.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(v.nanoError, style: Px.body(12, color: Px.gold)),
          ],
          if (v.setup.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(v.setup, style: Px.body(13, color: Px.onDark)),
            const SizedBox(height: 6),
            PxProgress(v.progress, color: const Color(0xFFFF8FB8)),
          ],
          if (running) ...[
            const SizedBox(height: 12),
            PxButton(listening ? 'Pause' : t('Reprendre', 'Resume'), small: true, color: Px.onDark, onPressed: () => setListening(!listening)),
          ],
        ]),
      ),
      PxCard(
        tint: Color(tint),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Tester une phrase', 'Test a sentence'), style: Px.title(16, color: Color(deep))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: testCtrl,
                style: Px.body(15),
                decoration: InputDecoration(hintText: t('« Les poissons rouges ont 3 s de mémoire »', '“Goldfish have a 3-second memory”')),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => go(),
              ),
            ),
            const SizedBox(width: 8),
            PxButton('OK', small: true, onPressed: busy > 0 ? null : go),
          ]),
        ]),
      ),
      SectionTitle(t('Verdicts', 'Verdicts'), trailing: verdicts.isEmpty ? null : '${verdicts.length}'),
      if (verdicts.isEmpty)
        PxCard(child: Text(t('Les verdicts s’afficheront ici.', 'Verdicts will show up here.'), style: Px.body(14, color: Px.sub))),
      ...verdicts.reversed.take(20).map(_verdictCard),
      SectionTitle(t('Réglages', 'Settings')),
      PxCard(
        child: Column(children: [
          PxSlider(
              label: t('Taille du texte', 'Text size'),
              valueText: '${textSize.round()}',
              value: textSize,
              min: 18,
              max: 36,
              divisions: 9,
              onChanged: (x) => _set(() => textSize = x),
              onChangeEnd: (_) => save()),
          PxSlider(
              label: t('Sensibilité de détection', 'Detection sensitivity'),
              valueText: '${(sensitivity * 100).round()} %',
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
        ]),
      ),
    ]);
  }

  Widget _verdictCard(Verdict v) {
    final color = Color(v.level.argb);
    final busted = v.score > 55;
    return PxCard(
      tint: busted ? const Color(0xFFFFE0EC) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Sticker('${v.level.label} ${v.score}', bg: color, fg: Px.ink, angle: busted ? 0.05 : -0.03),
          const Spacer(),
          if (v.unsure) Text(t('pas sûr', 'not sure'), style: Px.body(12, color: Px.sub)),
        ]),
        const SizedBox(height: 10),
        Text(t('« ${v.claim} »', '“${v.claim}”'), style: Px.title(16, weight: FontWeight.w600)),
        if (v.claim != v.said) Text(v.said, style: Px.body(13, color: Px.sub)),
        const SizedBox(height: 4),
        Text(v.short, style: Px.body(15, bold: true, color: busted ? const Color(0xFF8A2E55) : const Color(0xFF25603E))),
        if (v.why.isNotEmpty) Text(v.why, style: Px.body(14, color: Px.sub)),
        const SizedBox(height: 6),
        PxProgress(math.max(0.04, v.score / 100), color: color, height: 6),
        const SizedBox(height: 4),
        Text(v.source.toUpperCase(), style: Px.px(11, color: Px.faint)),
      ]),
    );
  }
}
