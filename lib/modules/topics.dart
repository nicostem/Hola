import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engines/topics.dart';
import '../hub/glasses.dart';
import '../hub/journal.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';

/// Sujets insolites : une anecdote vraie et une question pour relancer la
/// conversation. Banque intégrée ; Gemini Nano peut en inventer (sur le téléphone).
class TopicsModule extends HaloModule {
  @override
  String get id => 'topics';
  @override
  String get title => t('Sujets', 'Topics');
  @override
  String get subtitle => t('Des sujets insolites pour relancer la conversation', 'Quirky topics to spark a conversation');
  @override
  String get tagline => t('Fini les blancs !', 'No more silences!');
  @override
  PixelArt get icon => PxIcons.bulb;
  @override
  int get tint => 0xFFFFF1CF;
  @override
  int get deep => 0xFF7A5A00;
  @override
  int get haloColor => HaloColor.yellow;
  @override
  String get status {
    final n = hub.journal.countToday('topic');
    return n == 0 ? t('${topics.length} sujets', '${topics.length} topics') : t('$n lancés', '$n sparked');
  }

  @override
  String get gestures => t('Clic : un autre sujet · Double clic : la relance · Appui long : sujet inventé par l’IA du téléphone',
      'Click: another topic · Double click: follow-up · Long press: topic made up by the phone’s AI');

  Set<String> cats = {for (final c in topicCats) c.id};
  bool showFact = true;
  Topic? current;
  bool showingNext = false;
  bool inventing = false;
  final List<Topic> seen = [];
  final List<Topic> _deck = [];
  final _rnd = math.Random();

  @override
  Future<void> init() async {
    final saved = hub.prefs.getStringList('topicCats');
    if (saved != null && saved.isNotEmpty) cats = saved.toSet();
    showFact = hub.prefs.getBool('topicFact') ?? true;
  }

  Future<void> save() async {
    await hub.prefs.setStringList('topicCats', cats.toList());
    await hub.prefs.setBool('topicFact', showFact);
  }

  @override
  Future<void> enter() async {
    unawaited(hub.voice.prepareNano());
    await (current == null ? idle() : show());
  }

  @override
  Future<void> redraw() => current == null ? idle() : (showingNext ? showFollowUp() : show());

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        await nextTopic();
      case inDouble:
        if (current != null) await showFollowUp();
      case inLong:
        await invent();
      case inTap:
      case inDoubleTap:
        await redraw();
    }
  }

  /// Tire un sujet sans répétition (le paquet est rebattu quand il est vide).
  Topic _draw() {
    if (_deck.isEmpty) {
      _deck.addAll(topics.where((x) => cats.contains(x.cat)));
      if (_deck.isEmpty) _deck.addAll(topics);
      _deck.shuffle(_rnd);
      // pas deux fois de suite le même
      if (_deck.length > 1 && _deck.last == current) _deck.insert(0, _deck.removeLast());
    }
    return _deck.removeLast();
  }

  Future<void> nextTopic() => _present(_draw());

  Future<void> _present(Topic x) async {
    current = x;
    showingNext = false;
    seen.insert(0, x);
    if (seen.length > 30) seen.removeLast();
    hub.journal.add(JournalEntry('topic', x.hook, detail: x.fact.isNotEmpty ? x.fact : x.next, badge: x.category.name));
    hub.refresh();
    if (isActive) {
      unawaited(glasses.sound(sndBlip));
      await show();
    }
  }

  /// Gemini Nano invente un sujet (anecdote à vérifier !). Repli sur la banque.
  Future<void> invent() async {
    if (inventing) return;
    final v = hub.voice;
    if (!v.nanoReady) {
      hub.note(t('· IA du téléphone pas prête (${v.nanoState}) : sujet de la banque', '· Phone AI not ready (${v.nanoState}): topic from the bank'));
      return nextTopic();
    }
    inventing = true;
    hub.refresh();
    if (isActive) {
      unawaited(glasses.show([Block(t('J’invente…', 'Thinking…'), HaloColor.grey, 20)],
          arcs: haloRing(HaloColor.yellow), arts: [Art(Mascot.listening, 104, 70, scale: 3)], top: 130, bottom: 190));
    }
    try {
      final cat = (cats.toList()..shuffle(_rnd)).first;
      final c = topicCat(cat);
      final lang = I18n.en ? 'English' : 'French';
      final prompt = 'Suggest one quirky, surprising conversation topic about "${c.en}". '
          'Write in $lang. Keep each line short (max 15 words). Exactly this format:\n'
          'QUESTION: <a fun question to ask the group>\n'
          'FACT: <one surprising, well-known true fact behind it>\n'
          'FOLLOWUP: <a personal question to keep people talking>';
      final raw = await v.nano.generate(prompt, temperature: 0.9, maxTokens: 160).timeout(const Duration(seconds: 25));
      String field(String k) {
        final m = RegExp('$k\\s*:\\s*(.+)', caseSensitive: false).firstMatch(raw);
        return m == null ? '' : m.group(1)!.trim().replaceAll(RegExp(r'^[*"«\s]+|[*"»\s]+$'), '');
      }

      final q = field('QUESTION'), f = field('FACT'), n = field('FOLLOWUP');
      if (q.isEmpty) throw Exception(t('réponse illisible', 'unreadable answer'));
      await _present(Topic(cat, q, q, f, f, n.isEmpty ? t('Et toi, tu en penses quoi ?', 'What do you think?') : n,
          n.isEmpty ? 'What do you think?' : n, ai: true));
    } catch (e) {
      hub.note('⚠️ ${t('Sujet IA', 'AI topic')} : $e');
      await nextTopic();
    } finally {
      inventing = false;
      hub.refresh();
    }
  }

  // ------------------------------------------------------------ lunettes

  Future<void> idle() => glasses.show(
        [Block(t('clic = un sujet insolite', 'click = a quirky topic'), HaloColor.grey, 17, maxLines: 2)],
        arcs: haloRing(HaloColor.yellow),
        shapes: sparkles(0),
        arts: [Art(PxIcons.bulb, 96, 46, scale: 4)],
        labels: [Label(t('Un blanc ?', 'Silence?'), 128, 122, HaloColor.white, 22, font: HaloFont.arcade)],
        top: 160,
        bottom: 214,
      );

  Future<void> show() {
    final x = current!;
    final c = x.category;
    showingNext = false;
    return glasses.show(
      [
        Block(x.hook, HaloColor.white, x.hook.length > 60 ? 20 : 23, bold: true, maxLines: 4),
        if (showFact && x.fact.isNotEmpty) Block(x.fact, HaloColor.grey, 15, maxLines: 4),
      ],
      arcs: haloRing(c.halo, span: 70),
      labels: [Label(x.ai ? '${c.name} · IA' : c.name, 128, 34, c.halo, 13, font: HaloFont.arcade)],
      top: 58,
      bottom: 228,
    );
  }

  Future<void> showFollowUp() {
    final x = current!;
    showingNext = true;
    return glasses.show(
      [Block(x.next, HaloColor.white, 22, bold: true, maxLines: 4)],
      arcs: haloRing(x.category.halo, at: 180, span: 70),
      arts: [Art(Mascot.happy, 112, 46, scale: 2)],
      labels: [Label(t('Et toi ?', 'Your turn!'), 128, 82, HaloColor.yellow, 18, font: HaloFont.arcade)],
      top: 112,
      bottom: 220,
    );
  }

  // ------------------------------------------------------------ téléphone

  Widget _dot(TopicCat c, {double size = 9}) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: Color(c.deep), borderRadius: BorderRadius.circular(3)),
      );

  @override
  Widget buildPanel(BuildContext context) {
    final x = current;
    final c = x?.category;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (x == null)
        PxCard(
          tint: Color(tint),
          child: Row(children: [
            PixelArtView(Mascot.happyInk, scale: 3),
            const SizedBox(width: 14),
            Expanded(
                child: Text(t('Un silence gênant ? Tire un sujet : une question, une anecdote vraie, et une relance pour faire parler tout le monde.',
                    'Awkward silence? Draw a topic: a question, a true fact, and a follow-up to get everyone talking.'),
                    style: Px.body(14, color: Color(deep)))),
          ]),
        )
      else
        PxCard(
          tint: Color(c!.tint),
          bold: true,
          shadow: Color(c.deep),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Sticker(c.name.toUpperCase(), bg: Color(c.deep), fg: Color(c.tint), angle: -0.04),
              const Spacer(),
              if (x.ai) Pill(t('inventé par l’IA · à vérifier', 'AI-made · double-check'), bg: Px.card, fg: Px.sub),
            ]),
            const SizedBox(height: 12),
            Text(x.hook, style: Px.title(21, color: Color(c.deep))),
            if (x.fact.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(x.fact, style: Px.body(15)),
            ],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Px.card, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                Text(t('ET TOI ?', 'YOUR TURN'), style: Px.px(11, color: Color(c.deep))),
                const SizedBox(width: 10),
                Expanded(child: Text(x.next, style: Px.body(14, bold: true))),
              ]),
            ),
          ]),
        ),
      Row(children: [
        Expanded(child: PxButton(x == null ? t('Tirer un sujet', 'Draw a topic') : t('Autre sujet', 'Another one'), icon: Icons.casino_rounded, onPressed: nextTopic)),
        const SizedBox(width: 8),
        PxButton(inventing ? '…' : t('IA', 'AI'),
            icon: Icons.auto_awesome_rounded, filled: false, onPressed: inventing ? null : invent),
      ]),
      if (x != null && isActive && hub.running) ...[
        const SizedBox(height: 8),
        PxButton(t('Montrer la relance dans les lunettes', 'Show the follow-up in the glasses'), small: true, filled: false, expand: true, onPressed: showFollowUp),
      ],
      SectionTitle(t('Thèmes', 'Themes'), trailing: '${cats.length}/${topicCats.length}'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final k in topicCats)
          GestureDetector(
            onTap: () {
              if (cats.contains(k.id) && cats.length > 1) {
                cats.remove(k.id);
              } else {
                cats.add(k.id);
              }
              _deck.clear();
              save();
              hub.refresh();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cats.contains(k.id) ? Color(k.tint) : Px.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: cats.contains(k.id) ? Color(k.deep) : Px.line, width: 1.5),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [_dot(k), const SizedBox(width: 6), Text(k.name, style: Px.body(14, bold: true, color: cats.contains(k.id) ? Color(k.deep) : Px.faint))]),
            ),
          ),
      ]),
      const SizedBox(height: 4),
      PxCard(
        margin: const EdgeInsets.only(top: 12, bottom: 12),
        child: PxSwitch(
          label: t('Afficher l’anecdote', 'Show the fun fact'),
          help: t('Sinon, seulement la question dans les lunettes.', 'Otherwise only the question shows in the glasses.'),
          value: showFact,
          onChanged: (v) {
            showFact = v;
            save();
            hub.refresh();
            if (isActive && current != null) unawaited(show());
          },
        ),
      ),
      if (seen.length > 1) ...[
        SectionTitle(t('Déjà lancés', 'Already used'), trailing: '${seen.length - 1}'),
        for (final s in seen.skip(1).take(10))
          PxCard(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 8),
            onTap: () => _present(s),
            child: Row(children: [
              _dot(s.category, size: 12),
              const SizedBox(width: 10),
              Expanded(child: Text(s.hook, style: Px.body(14))),
            ]),
          ),
      ],
    ]);
  }
}
