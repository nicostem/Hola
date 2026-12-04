import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engines/asr.dart';
import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';

/// Sous-titres : ce que disent les gens, écrit en direct (sans traduction).
class SubtitlesModule extends HaloModule {
  @override
  String get id => 'subs';
  @override
  String get title => t('Sous-titres', 'Subtitles');
  @override
  String get subtitle => t('Ce qui se dit autour de toi, écrit en direct', 'What people say around you, written live');
  @override
  String get tagline => t('Je t’écris tout', 'I’ll write it all down');
  @override
  PixelArt get icon => PxIcons.subtitles;
  @override
  int get tint => 0xFFEDEAE4;
  @override
  int get deep => 0xFF3A3842;
  @override
  int get haloColor => HaloColor.white;
  @override
  String get status => isActive && hub.running ? (listening ? t('écoute…', 'listening…') : 'pause') : t('${lines.length} phrases', '${lines.length} lines');
  @override
  String get gestures => t('Appui long : pause / reprise · Clic : effacer l’écran', 'Long press: pause / resume · Click: clear the screen');

  double textSize = 20;
  bool live = true;
  int micGain = 8;
  bool listening = false;
  final List<(DateTime, String)> lines = [];
  String partial = '';
  final _queue = Queue<Float32List>();
  bool _processing = false, _partialBusy = false;
  DateTime _cleared = DateTime(2000);

  @override
  Future<void> init() async {
    textSize = hub.prefs.getDouble('subsSize') ?? 20;
    live = hub.prefs.getBool('subsLive') ?? true;
    micGain = hub.prefs.getInt('subsGain') ?? 8;
  }

  Future<void> save() async {
    await hub.prefs.setDouble('subsSize', textSize);
    await hub.prefs.setBool('subsLive', live);
    await hub.prefs.setInt('subsGain', micGain);
  }

  @override
  Future<void> enter() async {
    final v = hub.voice;
    v.listener = onUtterance;
    v.partialListener = live ? _onPartial : null;
    v.detector.configure(minSilence: 0.7, maxSpeech: 15);
    if (!v.asrReady) {
      await glasses.show([Block(v.setup.isEmpty ? t('Préparation…', 'Getting ready…') : v.setup, HaloColor.grey, 16, maxLines: 4)],
          arcs: haloRing(HaloColor.white), top: 90, bottom: 200);
      try {
        await v.prepareAsr();
      } catch (e) {
        if (isActive) await glasses.show([Block('$e', HaloColor.grey, 14, maxLines: 5)], top: 60, bottom: 220);
        return;
      }
      if (!isActive) return;
    }
    await _setListening(true);
    await redraw();
  }

  @override
  Future<void> exit() async {
    hub.voice.listener = null;
    hub.voice.partialListener = null;
    hub.voice.detector.reset();
    await glasses.listen(false);
    await glasses.status(stNone);
    listening = false;
    partial = '';
  }

  Future<void> _setListening(bool on) async {
    listening = on;
    hub.voice.detector.reset();
    hub.voice.detector.enabled = on;
    await glasses.listen(on, gain: micGain);
    await glasses.status(on ? stListen : stPause);
    hub.refresh();
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inLong:
        await _setListening(!listening);
        await redraw();
      case inClick:
        _cleared = DateTime.now();
        partial = '';
        await redraw();
      case inTap:
      case inDoubleTap:
      case inDouble:
        await redraw();
    }
  }

  @override
  void onUtterance(Float32List audio) {
    while (_queue.length >= 3) {
      _queue.removeFirst();
    }
    _queue.add(audio);
    if (!_processing) _drain();
  }

  Future<void> _drain() async {
    _processing = true;
    while (_queue.isNotEmpty) {
      final a = _queue.removeFirst();
      try {
        final asr = hub.voice.asr;
        if (asr == null) break;
        final text = hub.voice.fix((await asr.transcribe(a).timeout(const Duration(seconds: 20))).text.trim());
        if (text.isEmpty || looksLikeHallucination(text)) continue;
        lines.add((DateTime.now(), text));
        if (lines.length > 300) lines.removeAt(0);
        partial = '';
        hub.refresh();
        if (isActive && hub.running) unawaited(redraw());
      } catch (e) {
        hub.note('⚠️ $e');
      }
    }
    _processing = false;
  }

  Future<void> _onPartial(Float32List audio) async {
    final asr = hub.voice.asr;
    if (asr == null || _partialBusy || _processing || !isActive) return;
    _partialBusy = true;
    try {
      final text = hub.voice.fix((await asr.transcribe(audio).timeout(const Duration(seconds: 8))).text.trim());
      if (text.isEmpty || looksLikeHallucination(text) || _processing) return;
      partial = text;
      if (hub.running) await redraw();
    } catch (_) {
    } finally {
      _partialBusy = false;
    }
  }

  @override
  Future<void> redraw() {
    final recent = lines.where((l) => l.$1.isAfter(_cleared)).toList();
    final shown = recent.length > 2 ? recent.sublist(recent.length - 2) : recent;
    final blocks = <Block>[
      for (var i = 0; i < shown.length; i++)
        Block(shown[i].$2, i == shown.length - 1 && partial.isEmpty ? HaloColor.white : HaloColor.grey,
            i == shown.length - 1 && partial.isEmpty ? textSize : textSize * 0.8, maxLines: 4),
      if (partial.isNotEmpty) Block('$partial …', HaloColor.white, textSize, maxLines: 4),
    ];
    if (blocks.isEmpty) {
      return glasses.show(
        [Block(listening ? t('J’écoute…', 'Listening…') : t('En pause · appui long', 'Paused · long press'), HaloColor.grey, 18)],
        arcs: haloRing(HaloColor.white),
        arts: [Art(PxIcons.subtitles, 96, 46, scale: 4)],
        top: 126,
        bottom: 180,
      );
    }
    // on garde la fin si tout ne tient pas
    while (blocks.length > 1 && !fits(blocks, top: 40, bottom: 226, minScale: 0.8)) {
      blocks.removeAt(0);
    }
    return glasses.show(blocks, arcs: [Arc(0, 358, HaloColor.grey, r: 122, thickness: 1)], top: 40, bottom: 226);
  }

  String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PxCard(
          tint: Color(tint),
          child: Row(children: [
            PixelArtView(PxIcons.subtitles, scale: 3),
            const SizedBox(width: 14),
            Expanded(
                child: Text(
                    t('Tout ce qui est dit s’écrit dans les lunettes, dans la langue parlée. Pratique dans le bruit, en réunion, ou si tu entends mal.',
                        'Everything said is written in the glasses, in the spoken language. Handy in noise, in meetings, or if you’re hard of hearing.'),
                    style: Px.body(14, color: Color(deep)))),
          ]),
        ),
        if (isActive && hub.running)
          PxButton(listening ? 'Pause' : t('Reprendre', 'Resume'), expand: true, onPressed: () async {
            await _setListening(!listening);
            await redraw();
          }),
        Row(children: [
          Expanded(child: SectionTitle(t('Transcription', 'Transcript'), trailing: '${lines.length}')),
          if (lines.isNotEmpty) ...[
            IconButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: lines.map((l) => '[${_hhmm(l.$1)}] ${l.$2}').join('\n')));
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('Copié', 'Copied'))));
                },
                icon: const Icon(Icons.copy_rounded, color: Px.sub)),
            IconButton(
                onPressed: () {
                  lines.clear();
                  hub.refresh();
                },
                icon: const Icon(Icons.delete_outline_rounded, color: Px.sub)),
          ],
        ]),
        if (lines.isEmpty) PxCard(child: Text(t('Rien pour l’instant (rien n’est gardé après la fermeture de l’app).', 'Nothing yet (nothing is kept once the app closes).'), style: Px.body(14, color: Px.sub))),
        if (lines.isNotEmpty)
          PxCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final l in lines.reversed.take(60))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 46, child: Text(_hhmm(l.$1), style: Px.px(11, color: Px.faint))),
                    Expanded(child: Text(l.$2, style: Px.body(14))),
                  ]),
                ),
            ]),
          ),
        SectionTitle(t('Réglages', 'Settings')),
        PxCard(
          child: Column(children: [
            PxSlider(
                label: t('Taille du texte', 'Text size'),
                valueText: '${textSize.round()}',
                value: textSize,
                min: 16,
                max: 30,
                divisions: 7,
                onChanged: (v) {
                  textSize = v;
                  hub.refresh();
                },
                onChangeEnd: (_) {
                  save();
                  if (isActive) unawaited(redraw());
                }),
            PxSwitch(
              label: t('Texte en direct', 'Live text'),
              help: t('Affiche la phrase pendant qu’elle est dite (un peu plus de batterie).', 'Shows the sentence while it’s spoken (a bit more battery).'),
              value: live,
              onChanged: (v) {
                live = v;
                save();
                if (isActive) hub.voice.partialListener = v ? _onPartial : null;
                hub.refresh();
              },
            ),
          ]),
        ),
      ]);
}
