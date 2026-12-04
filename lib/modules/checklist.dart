import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../engines/asr.dart' show looksLikeHallucination;

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';

class Item {
  Item(this.text, {this.done = false});
  String text;
  bool done;
  Map<String, dynamic> toJson() => {'t': text, if (done) 'd': true};
}

/// Liste de courses (ou toute liste à cocher) : on coche d'un clic dans les lunettes.
class ChecklistModule extends HaloModule {
  @override
  String get id => 'list';
  @override
  String get title => t('Courses', 'Shopping');
  @override
  String get subtitle => t('Ta liste à cocher, sans sortir le téléphone', 'Your checklist, without taking out your phone');
  @override
  String get tagline => t('Rien oublié ?', 'Got everything?');
  @override
  PixelArt get icon => PxIcons.cart;
  @override
  int get tint => 0xFFFFF1CF;
  @override
  int get deep => 0xFF7A5A00;
  @override
  int get haloColor => HaloColor.yellow;
  @override
  String get status => items.isEmpty ? t('liste vide', 'empty list') : t('$left à prendre', '$left to get');
  @override
  String get gestures => t('Tête haut / bas : se déplacer · Clic : cocher · Double clic : masquer / montrer le coché · Appui long : ajouter à la voix',
      'Head up / down: move · Click: check · Double click: hide / show checked · Long press: add by voice');

  final Map<String, List<Item>> lists = {};
  String current = '';
  List<Item> get items => lists.putIfAbsent(current, () => []);
  bool dictating = false;
  Timer? _dictateTimeout;
  int cursor = 0;
  bool hideDone = false;
  final addCtrl = TextEditingController();

  int get left => items.where((i) => !i.done).length;
  List<Item> get visible => hideDone ? items.where((i) => !i.done).toList() : items;

  @override
  bool get usesTilt => true;

  @override
  Future<void> init() async {
    List<Item> parse(List l) => [for (final j in l) Item((j as Map)['t'] as String? ?? '', done: j['d'] == true)];
    try {
      final all = hub.prefs.getString('checklists');
      if (all != null) {
        (jsonDecode(all) as Map).forEach((k, v) => lists[k as String] = parse(v as List));
      } else {
        lists[t('Courses', 'Shopping')] = parse(jsonDecode(hub.prefs.getString('checklist') ?? '[]') as List);
      }
    } catch (_) {}
    if (lists.isEmpty) lists[t('Courses', 'Shopping')] = [];
    current = hub.prefs.getString('checklistCur') ?? lists.keys.first;
    if (!lists.containsKey(current)) current = lists.keys.first;
    hideDone = hub.prefs.getBool('checklistHide') ?? false;
  }

  Future<void> save() async {
    await hub.prefs.setString('checklists', jsonEncode({for (final e in lists.entries) e.key: [for (final i in e.value) i.toJson()]}));
    await hub.prefs.setString('checklistCur', current);
    await hub.prefs.setBool('checklistHide', hideDone);
  }

  void addText(String s) {
    for (final line in s.split(RegExp(r'[\n;]'))) {
      final x = line.trim().replaceAll(RegExp(r'^[-•*]\s*'), '');
      if (x.isNotEmpty) items.add(Item(x));
    }
    save();
    hub.refresh();
    if (isActive) unawaited(redraw());
  }

  @override
  Future<void> enter() => redraw();

  @override
  Future<void> exit() async => _stopDictation();

  /// Ajout à la voix : « tomates, pain et beurre ».
  Future<void> dictate() async {
    if (dictating) return;
    final v = hub.voice;
    if (!v.asrReady) {
      unawaited(glasses.show([Block(t('Préparation de la voix…', 'Preparing voice…'), HaloColor.grey, 16)], top: 110, bottom: 160));
      try {
        await v.prepareAsr();
      } catch (_) {
        await redraw();
        return;
      }
    }
    dictating = true;
    v.listener = _onVoice;
    v.detector.configure(minSilence: 0.8, maxSpeech: 12);
    v.detector.reset();
    v.detector.enabled = true;
    await glasses.listen(true);
    unawaited(glasses.sound(sndBlip));
    await glasses.show([Block(t('Dis ce qu’il faut ajouter…', 'Say what to add…'), HaloColor.white, 20, maxLines: 2)],
        arcs: haloRing(HaloColor.yellow, span: 360), arts: [Art(Mascot.listening, 104, 50, scale: 3)], top: 118, bottom: 190);
    _dictateTimeout?.cancel();
    _dictateTimeout = Timer(const Duration(seconds: 12), () async {
      await _stopDictation();
      if (isActive) await redraw();
    });
    hub.refresh();
  }

  Future<void> _stopDictation() async {
    if (!dictating) return;
    dictating = false;
    _dictateTimeout?.cancel();
    hub.voice.listener = null;
    await glasses.listen(false);
    hub.refresh();
  }

  void _onVoice(Float32List audio) async {
    final asr = hub.voice.asr;
    await _stopDictation();
    if (asr == null) return;
    try {
      final text = (await asr.transcribe(audio).timeout(const Duration(seconds: 15))).text.trim();
      if (text.isNotEmpty && !looksLikeHallucination(text)) {
        final parts = text
            .replaceAll(RegExp(r'[.!?]'), '')
            .split(RegExp(r',|;| et | and | puis ', caseSensitive: false))
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .map((x) => x[0].toUpperCase() + x.substring(1));
        addText(parts.join('\n'));
        unawaited(glasses.sound(sndPickup, level: 0.5));
        hub.note('🛒 + ${parts.join(', ')}');
      }
    } catch (e) {
      hub.note('⚠️ $e');
    }
    if (isActive) await redraw();
  }

  @override
  Future<void> redraw() {
    final v = visible;
    if (items.isEmpty) {
      return glasses.show(
        [Block(t('Ajoute des articles sur le téléphone', 'Add items on the phone'), HaloColor.grey, 17, maxLines: 3)],
        arcs: haloRing(HaloColor.yellow),
        arts: [Art(PxIcons.cart, 96, 40, scale: 4)],
        top: 120,
        bottom: 210,
      );
    }
    if (v.isEmpty || left == 0 && hideDone) {
      return glasses.show(
        [Block(t('Tout est pris !', 'All done!'), HaloColor.yellow, 26, font: HaloFont.arcade)],
        shapes: confetti(),
        arts: [Art(Mascot.happy, 112, 60, scale: 2)],
        top: 110,
        bottom: 160,
      );
    }
    cursor = cursor.clamp(0, v.length - 1);
    final start = math.max(0, math.min(cursor - 2, v.length - 5));
    final rows = <Label>[];
    final shapes = <Shape>[];
    for (var i = start; i < math.min(v.length, start + 5); i++) {
      final it = v[i];
      final y = 52 + (i - start) * 32;
      final sel = i == cursor;
      if (sel) shapes.add(Shape(30, y - 4, 196, 30, HaloColor.nightblue));
      // case à cocher
      shapes.add(Shape(40, y + 4, 14, 2, it.done ? HaloColor.green : HaloColor.grey));
      shapes.add(Shape(40, y + 16, 14, 2, it.done ? HaloColor.green : HaloColor.grey));
      shapes.add(Shape(40, y + 4, 2, 14, it.done ? HaloColor.green : HaloColor.grey));
      shapes.add(Shape(52, y + 4, 2, 14, it.done ? HaloColor.green : HaloColor.grey));
      if (it.done) shapes.add(Shape(44, y + 8, 6, 6, HaloColor.green));
      rows.add(Label(it.text, 62, y, it.done ? HaloColor.grey : (sel ? HaloColor.white : HaloColor.cloudblue), sel ? 18 : 16, centered: false, maxWidth: 156));
    }
    final total = items.length;
    final done = total - left;
    return glasses.show(
      const [],
      arcs: [
        Arc(0, 358, HaloColor.darkbrown, r: 122, thickness: 2),
        if (done > 0) Arc(0, (358 * done / total).round(), HaloColor.yellow, r: 122, thickness: 4),
      ],
      shapes: shapes,
      labels: [...rows, Label('$done/$total', 128, 220, HaloColor.yellow, 11, font: HaloFont.arcade)],
    );
  }

  @override
  Future<void> onInput(int kind) async {
    final v = visible;
    switch (kind) {
      case inDown:
        if (cursor < v.length - 1) cursor++;
      case inUp:
        if (cursor > 0) cursor--;
      case inClick:
        if (v.isEmpty) break;
        final it = v[cursor.clamp(0, v.length - 1)];
        it.done = !it.done;
        unawaited(glasses.sound(it.done ? sndPickup : sndBlip, level: 0.5));
        if (it.done && left == 0) unawaited(glasses.sound(sndPowerup, level: 0.6));
        if (hideDone && it.done) cursor = math.min(cursor, math.max(0, visible.length - 1));
        unawaited(save());
      case inDouble:
        hideDone = !hideDone;
        cursor = 0;
        unawaited(save());
      case inLong:
        await dictate();
        return;
    }
    hub.refresh();
    await redraw();
  }

  @override
  Future<String?> _askName(BuildContext context, String title, [String initial = '']) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: Px.title(18)),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final name in lists.keys)
            GestureDetector(
              onLongPress: () async {
                final n = await _askName(context, t('Renommer (vide = supprimer)', 'Rename (empty = delete)'), name);
                if (n == null) return;
                if (n.isEmpty) {
                  if (lists.length > 1) lists.remove(name);
                } else if (n != name && !lists.containsKey(n)) {
                  lists[n] = lists.remove(name)!;
                  if (current == name) current = n;
                }
                if (!lists.containsKey(current)) current = lists.keys.first;
                save();
                hub.refresh();
              },
              child: ChoiceChip(
                label: Text('$name (${lists[name]!.where((i) => !i.done).length})', style: Px.body(14, bold: true)),
                selected: current == name,
                onSelected: (_) {
                  current = name;
                  cursor = 0;
                  save();
                  hub.refresh();
                  if (isActive) unawaited(redraw());
                },
              ),
            ),
          IconButton(
            onPressed: () async {
              final n = await _askName(context, t('Nouvelle liste', 'New list'), t('Bricolage', 'DIY'));
              if (n == null || n.isEmpty || lists.containsKey(n)) return;
              lists[n] = [];
              current = n;
              save();
              hub.refresh();
              if (isActive) unawaited(redraw());
            },
            icon: const Icon(Icons.add_rounded),
          ),
        ]),
        const SizedBox(height: 8),
        PxCard(
          tint: Color(tint),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: addCtrl,
                  style: Px.body(15),
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(hintText: t('Pain, lait, tomates… (un par ligne)', 'Bread, milk, tomatoes… (one per line)')),
                  onSubmitted: (s) {
                    addText(s);
                    addCtrl.clear();
                  },
                ),
              ),
              const SizedBox(width: 8),
              PxButton(t('Ajouter', 'Add'), small: true, onPressed: () {
                addText(addCtrl.text);
                addCtrl.clear();
              }),
            ]),
            const SizedBox(height: 6),
            Text(t('Astuce : colle une liste entière, chaque ligne devient un article.', 'Tip: paste a whole list, each line becomes an item.'),
                style: Px.body(12, color: Color(deep))),
          ]),
        ),
        Row(children: [
          Expanded(child: SectionTitle(t('Ma liste', 'My list'), trailing: items.isEmpty ? null : '${items.length - left}/${items.length}')),
          if (items.any((i) => i.done))
            TextButton(
                onPressed: () {
                  items.removeWhere((i) => i.done);
                  cursor = 0;
                  save();
                  hub.refresh();
                  if (isActive) unawaited(redraw());
                },
                child: Text(t('Retirer le coché', 'Remove checked'))),
        ]),
        if (items.isEmpty) PxCard(child: Text(t('La liste est vide.', 'The list is empty.'), style: Px.body(14, color: Px.sub))),
        if (items.isNotEmpty)
          PxCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Material(
              type: MaterialType.transparency,
              child: ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: true,
              onReorder: (a, b) {
                if (b > a) b--;
                items.insert(b, items.removeAt(a));
                save();
                hub.refresh();
                if (isActive) unawaited(redraw());
              },
              children: [
                for (final it in items)
                  Dismissible(
                    key: ObjectKey(it),
                    direction: DismissDirection.endToStart,
                    background: Container(color: const Color(0xFFFFE3E0), alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 16), child: const Icon(Icons.delete_outline_rounded)),
                    onDismissed: (_) {
                      items.remove(it);
                      save();
                      hub.refresh();
                      if (isActive) unawaited(redraw());
                    },
                    child: CheckboxListTile(
                      value: it.done,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(it.text,
                          style: Px.body(15).copyWith(decoration: it.done ? TextDecoration.lineThrough : null, color: it.done ? Px.faint : Px.ink)),
                      onChanged: (v) {
                        it.done = v ?? false;
                        save();
                        hub.refresh();
                        if (isActive) unawaited(redraw());
                      },
                    ),
                  ),
              ],
            ),
            ),
          ),
        if (items.any((i) => i.done))
          TextButton(
              onPressed: () {
                for (final i in items) {
                  i.done = false;
                }
                save();
                hub.refresh();
                if (isActive) unawaited(redraw());
              },
              child: Text(t('Tout décocher', 'Uncheck all'))),
      ]);
}
