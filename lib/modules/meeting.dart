import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engines/asr.dart';
import '../hub/glasses.dart';
import '../hub/journal.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';

class MeetingNote {
  MeetingNote(this.start, this.minutes, this.summary);
  final DateTime start;
  final int minutes;
  String summary;
  Map<String, dynamic> toJson() => {'s': start.toIso8601String(), 'm': minutes, 't': summary};
  static MeetingNote fromJson(Map m) => MeetingNote(DateTime.parse(m['s'] as String), m['m'] as int? ?? 0, m['t'] as String? ?? '');
}

/// Résumé de réunion : écoute la réunion, puis l'IA du téléphone en tire les
/// décisions et les choses à faire. La transcription n'est jamais gardée.
class MeetingModule extends HaloModule {
  @override
  String get id => 'meeting';
  @override
  String get title => t('Réunion', 'Meeting');
  @override
  String get subtitle => t('Décisions et choses à faire, résumées à la fin', 'Decisions and to-dos, summarised at the end');
  @override
  String get tagline => t('Je prends des notes', 'I’ll take notes');
  @override
  PixelArt get icon => PxIcons.meeting;
  @override
  int get tint => 0xFFFFE9D6;
  @override
  int get deep => 0xFF8A4A12;
  @override
  int get haloColor => HaloColor.orange;
  @override
  String get status => recording ? t('en cours · ${_minutes()} min', 'recording · ${_minutes()} min') : t('${notes.length} résumés', '${notes.length} summaries');
  @override
  String get gestures => t('Clic : démarrer · Appui long : terminer et résumer · Double clic : pause',
      'Click: start · Long press: finish and summarise · Double click: pause');

  bool recording = false, paused = false, summarising = false;
  DateTime? started;
  final List<String> lines = []; // transcription (mémoire vive seulement)
  final List<String> _chunks = []; // notes intermédiaires (toutes les ~40 phrases)
  final List<MeetingNote> notes = [];
  final _queue = Queue<Float32List>();
  bool _processing = false;
  int micGain = 8;

  int get heard => _chunks.length * 40 + lines.length;

  int _minutes() => started == null ? 0 : DateTime.now().difference(started!).inMinutes;

  @override
  Future<void> init() async {
    try {
      for (final j in jsonDecode(hub.prefs.getString('meetings') ?? '[]') as List) {
        notes.add(MeetingNote.fromJson(j as Map));
      }
    } catch (_) {}
  }

  Future<void> save() => hub.prefs.setString('meetings', jsonEncode([for (final n in notes.take(50)) n.toJson()]));

  @override
  Future<void> enter() async {
    final v = hub.voice;
    if (!v.asrReady) {
      unawaited(glasses.show([Block(v.setup.isEmpty ? t('Préparation…', 'Getting ready…') : v.setup, HaloColor.grey, 16, maxLines: 4)],
          arcs: haloRing(HaloColor.orange), top: 90, bottom: 200));
      try {
        await v.prepareAsr();
      } catch (_) {}
    }
    unawaited(v.prepareNano());
    if (recording) await _attach();
    await redraw();
  }

  @override
  Future<void> exit() async {
    // la réunion continue en fond tant qu'elle n'est pas terminée ? Non : on met en pause.
    if (recording && !paused) await _pause(true);
    hub.voice.listener = null;
  }

  Future<void> _attach() async {
    final v = hub.voice;
    v.listener = onUtterance;
    v.detector.configure(minSilence: 0.8, maxSpeech: 20);
    v.detector.reset();
    v.detector.enabled = !paused;
    await glasses.listen(!paused, gain: micGain);
    await glasses.status(paused ? stPause : stListen);
  }

  Future<void> start() async {
    recording = true;
    paused = false;
    started = DateTime.now();
    lines.clear();
    _chunks.clear();
    await _attach();
    unawaited(glasses.sound(sndPickup, level: 0.5));
    hub.refresh();
    await redraw();
  }

  Future<void> _pause(bool p) async {
    paused = p;
    hub.voice.detector.enabled = !p;
    await glasses.listen(!p, gain: micGain);
    await glasses.status(p ? stPause : stListen);
    hub.refresh();
  }

  @override
  void onUtterance(Float32List audio) {
    if (!recording || paused) return;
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
        final text = hub.voice.fix((await asr.transcribe(a).timeout(const Duration(seconds: 25))).text.trim());
        if (text.isEmpty || looksLikeHallucination(text)) continue;
        lines.add(text);
        if (lines.length >= 40) await _condense();
        hub.refresh();
        if (isActive && hub.running) unawaited(redraw());
      } catch (e) {
        hub.note('⚠️ $e');
      }
    }
    _processing = false;
  }

  /// Toutes les ~40 phrases : notes intermédiaires (le modèle a une mémoire courte).
  Future<void> _condense() async {
    if (lines.isEmpty) return;
    final part = lines.join('\n');
    lines.clear();
    if (!hub.voice.nanoReady) {
      _chunks.add(part);
      return;
    }
    try {
      final r = await hub.voice.nano
          .generate(
              'Meeting transcript excerpt (automatic, may contain errors):\n$part\n\n'
              'Write short notes in ${I18n.en ? 'English' : 'French'}: topics discussed, decisions, action items (who, what, when). '
              'Only what is clearly stated. Max 8 bullet points.',
              temperature: 0.1,
              maxTokens: 250)
          .timeout(const Duration(seconds: 45));
      _chunks.add(r.trim());
    } catch (_) {
      _chunks.add(part.length > 1500 ? part.substring(part.length - 1500) : part);
    }
  }

  Future<void> finish() async {
    if (!recording || summarising) return;
    summarising = true;
    await _pause(true);
    hub.refresh();
    unawaited(glasses.show([Block(t('Je résume la réunion…', 'Summarising the meeting…'), HaloColor.white, 18, maxLines: 2)],
        arcs: haloRing(HaloColor.orange, span: 360), arts: [Art(Mascot.listening, 104, 50, scale: 3)], top: 118, bottom: 180));
    while (_processing) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
    await _condense();
    final minutes = _minutes();
    String summary;
    if (_chunks.isEmpty) {
      summary = t('Rien d’assez clair n’a été entendu.', 'Nothing clear enough was heard.');
    } else if (!hub.voice.nanoReady) {
      summary = t('IA du téléphone indisponible : voici les notes brutes.\n', 'Phone AI unavailable: raw notes below.\n') + _chunks.join('\n');
    } else {
      try {
        summary = (await hub.voice.nano
                .generate(
                    'Notes from a $minutes-minute meeting:\n${_chunks.join('\n')}\n\n'
                    'Write the final meeting summary in ${I18n.en ? 'English' : 'French'} with three short sections: '
                    '${I18n.en ? 'SUMMARY, DECISIONS, TO DO (who / what / when)' : 'RÉSUMÉ, DÉCISIONS, À FAIRE (qui / quoi / quand)'}. '
                    'Use only the notes; write "—" for an empty section.',
                    temperature: 0.1,
                    maxTokens: 400)
                .timeout(const Duration(seconds: 60)))
            .trim();
      } catch (e) {
        summary = _chunks.join('\n');
      }
    }
    final n = MeetingNote(started ?? DateTime.now(), minutes, summary);
    notes.insert(0, n);
    await save();
    hub.journal.add(JournalEntry('meeting', t('Réunion de $minutes min', '$minutes-min meeting'), detail: summary.split('\n').first));
    recording = false;
    summarising = false;
    _chunks.clear();
    hub.voice.listener = null;
    await glasses.listen(false);
    await glasses.status(stNone);
    unawaited(glasses.sound(sndPowerup, level: 0.5));
    hub.refresh();
    if (isActive) await _showSummary(n);
  }

  int _page = 0;
  List<String> _pages = [];

  Future<void> _showSummary(MeetingNote n) {
    _pages = paginate(n.summary.replaceAll('\n', ' · '), (s) => Block(s, HaloColor.white, 16), top: 46, bottom: 224);
    _page = 0;
    return _drawPage();
  }

  Future<void> _drawPage() => glasses.show(
        [Block(_pages.isEmpty ? '—' : _pages[_page], HaloColor.white, 16)],
        arcs: haloRing(HaloColor.orange, span: 40),
        labels: [Label(t('Résumé ${_page + 1}/${_pages.length}', 'Summary ${_page + 1}/${_pages.length}'), 128, 26, HaloColor.orange, 11, font: HaloFont.arcade)],
        top: 46,
        bottom: 224,
      );

  @override
  Future<void> redraw() {
    if (summarising) return Future.value();
    if (!recording) {
      if (_pages.isNotEmpty) return _drawPage();
      return glasses.show(
        [Block(t('Clic : démarrer la prise de notes', 'Click: start taking notes'), HaloColor.grey, 16, maxLines: 2)],
        arcs: haloRing(HaloColor.orange),
        arts: [Art(PxIcons.meeting, 96, 46, scale: 4)],
        top: 128,
        bottom: 200,
      );
    }
    final last = lines.isNotEmpty ? lines.last : '';
    return glasses.show(
      [
        Block(paused ? 'Pause' : t('Je prends des notes', 'Taking notes'), paused ? HaloColor.grey : HaloColor.white, 18),
        Block(t('${_minutes()} min · $heard phrase${heard > 1 ? 's' : ''}', '${_minutes()} min · $heard sentence${heard > 1 ? 's' : ''}'), HaloColor.orange, 13),
        if (last.isNotEmpty) Block(last, HaloColor.grey, 13, maxLines: 2),
        Block(t('appui long : terminer', 'long press: finish'), HaloColor.grey, 11),
      ],
      arcs: haloRing(HaloColor.orange, span: paused ? 40 : 360),
      arts: [Art(PxIcons.meeting, 112, 30, scale: 2)],
      top: 70,
      bottom: 226,
    );
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        if (!recording) {
          _pages = [];
          await start();
        } else if (_pages.isNotEmpty) {
          _page = (_page + 1) % _pages.length;
          await _drawPage();
        }
      case inDouble:
        if (recording) {
          await _pause(!paused);
          await redraw();
        } else if (_pages.isNotEmpty) {
          _page = (_page + 1) % _pages.length;
          await _drawPage();
        }
      case inLong:
        await finish();
      case inTap:
      case inDoubleTap:
        await redraw();
    }
  }

  String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} ${d.hour}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PxCard(
          tint: Color(tint),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                recording
                    ? (paused ? t('Réunion en pause', 'Meeting paused') : t('Je prends des notes…', 'Taking notes…'))
                    : t('Lance la prise de notes au début de la réunion, termine-la à la fin : tu obtiens les décisions et les choses à faire.',
                        'Start taking notes when the meeting begins, finish at the end: you get the decisions and to-dos.'),
                style: Px.body(14, bold: recording, color: Color(deep))),
            if (recording)
              Text(t('${_minutes()} min · $heard phrase${heard > 1 ? 's' : ''} entendue${heard > 1 ? 's' : ''}', '${_minutes()} min · $heard sentence${heard > 1 ? 's' : ''} heard'),
                  style: Px.body(13, color: Color(deep))),
            const SizedBox(height: 10),
            Row(children: [
              if (!recording)
                Expanded(child: PxButton(t('Démarrer', 'Start'), icon: Icons.mic_rounded, onPressed: isActive && hub.running ? start : null))
              else ...[
                Expanded(child: PxButton(summarising ? t('Je résume…', 'Summarising…') : t('Terminer et résumer', 'Finish and summarise'), icon: Icons.summarize_rounded, onPressed: summarising ? null : finish)),
                const SizedBox(width: 8),
                PxButton(paused ? t('Reprendre', 'Resume') : 'Pause', small: true, filled: false, onPressed: () => _pause(!paused)),
              ],
            ]),
            const SizedBox(height: 6),
            Text(t('Préviens les participants que tu prends des notes. Rien n’est enregistré : seul le résumé est gardé.',
                    'Let attendees know you’re taking notes. Nothing is recorded: only the summary is kept.'),
                style: Px.body(12, color: Px.sub)),
          ]),
        ),
        SectionTitle(t('Résumés', 'Summaries'), trailing: notes.isEmpty ? null : '${notes.length}'),
        if (notes.isEmpty) PxCard(child: Text(t('Aucun pour l’instant.', 'None yet.'), style: Px.body(14, color: Px.sub))),
        for (final n in notes)
          PxCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${_date(n.start)} · ${n.minutes} min', style: Px.px(12, color: Color(deep)))),
                IconButton(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: n.summary));
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('Copié', 'Copied'))));
                    },
                    icon: const Icon(Icons.copy_rounded, color: Px.sub, size: 20)),
                IconButton(
                    onPressed: () {
                      notes.remove(n);
                      save();
                      hub.refresh();
                    },
                    icon: const Icon(Icons.delete_outline_rounded, color: Px.sub, size: 20)),
              ]),
              SelectableText(n.summary, style: Px.body(14)),
            ]),
          ),
      ]);
}
