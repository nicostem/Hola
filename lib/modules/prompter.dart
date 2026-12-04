import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';

class Script {
  Script(this.title, this.text);
  String title, text;
  Map<String, dynamic> toJson() => {'t': title, 'x': text};
  static Script fromJson(Map<String, dynamic> j) => Script(j['t'] as String? ?? '', j['x'] as String? ?? '');
}

/// Prompteur : un texte (discours, notes) qui défile page par page dans les lunettes.
class PrompterModule extends HaloModule {
  @override
  String get id => 'prompter';
  @override
  String get title => t('Prompteur', 'Prompter');
  @override
  String get subtitle => t('Tes notes ou ton discours, page par page', 'Your notes or speech, page by page');
  @override
  String get tagline => t('À toi la scène !', 'The stage is yours!');
  @override
  PixelArt get icon => PxIcons.prompter;
  @override
  int get tint => 0xFFE2F0FF;
  @override
  int get deep => 0xFF2A5384;
  @override
  int get haloColor => HaloColor.skyblue;
  @override
  String get status => current == null ? t('aucun texte', 'no text') : '${current!.title} · ${page + 1}/${math.max(1, pages.length)}';
  @override
  String get gestures => t('Tête baissée ou clic : page suivante · Tête levée ou double clic : page précédente · Appui long : début',
      'Head down or click: next page · Head up or double click: previous page · Long press: back to start');

  final List<Script> scripts = [];
  int selected = 0;
  int page = 0;
  double textSize = 22;
  bool tilt = true;
  List<String> pages = [];

  Script? get current => scripts.isEmpty ? null : scripts[selected.clamp(0, scripts.length - 1)];

  @override
  bool get usesTilt => tilt;

  @override
  Future<void> init() async {
    final p = hub.prefs;
    try {
      for (final j in jsonDecode(p.getString('prompts') ?? '[]') as List) {
        scripts.add(Script.fromJson(j as Map<String, dynamic>));
      }
    } catch (_) {}
    if (scripts.isEmpty) {
      scripts.add(Script(t('Exemple', 'Example'), t(
          'Bonjour à tous, et merci d’être là. Aujourd’hui je vais vous parler de trois choses : d’où on part, ce qu’on a appris, et où on va. '
              'D’abord, d’où on part. Il y a un an, nous étions trois dans un petit bureau… '
              'Ce qu’on a appris : écouter avant de construire. '
              'Et où on va : plus simple, plus rapide, plus près de vous. Merci !',
          'Hello everyone, and thanks for coming. Today I’ll talk about three things: where we started, what we learned, and where we’re going. '
              'First, where we started. A year ago, three of us shared a tiny office… '
              'What we learned: listen before you build. '
              'And where we’re going: simpler, faster, closer to you. Thank you!')));
    }
    selected = (p.getInt('promptSel') ?? 0).clamp(0, scripts.length - 1);
    textSize = p.getDouble('promptSize') ?? 22;
    tilt = p.getBool('promptTilt') ?? true;
    _paginate();
  }

  Future<void> save() async {
    final p = hub.prefs;
    await p.setString('prompts', jsonEncode([for (final s in scripts) s.toJson()]));
    await p.setInt('promptSel', selected);
    await p.setDouble('promptSize', textSize);
    await p.setBool('promptTilt', tilt);
  }

  Block _block(String s) => Block(s, HaloColor.white, textSize);

  void _paginate() {
    final c = current;
    pages = c == null || c.text.trim().isEmpty ? [] : paginate(c.text.replaceAll('\n', ' '), _block, top: 52, bottom: 214);
    page = page.clamp(0, math.max(0, pages.length - 1));
  }

  @override
  Future<void> enter() => redraw();

  @override
  Future<void> redraw() {
    if (pages.isEmpty) {
      return glasses.show(
        [Block(t('Écris ton texte sur le téléphone', 'Write your text on the phone'), HaloColor.grey, 18, maxLines: 3)],
        arcs: haloRing(HaloColor.skyblue),
        arts: [Art(PxIcons.prompter, 96, 40, scale: 4)],
        top: 120,
        bottom: 210,
      );
    }
    final n = pages.length;
    final done = n <= 1 ? 1.0 : page / (n - 1);
    return glasses.show(
      [_block(pages[page])],
      arcs: [
        Arc(0, 358, HaloColor.nightblue, r: 122, thickness: 2),
        Arc(0, math.max(4, (done * 358).round()), HaloColor.skyblue, r: 122, thickness: 3),
      ],
      labels: [Label('${page + 1}/$n', 128, 26, HaloColor.skyblue, 11, font: HaloFont.arcade)],
      top: 52,
      bottom: 214,
    );
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
      case inDown:
        if (page < pages.length - 1) {
          page++;
          await redraw();
        } else {
          unawaited(glasses.sound(sndHit, level: 0.3, ms: 60));
        }
      case inDouble:
      case inUp:
        if (page > 0) {
          page--;
          await redraw();
        }
      case inLong:
        page = 0;
        await redraw();
      case inTap:
      case inDoubleTap:
        await redraw();
    }
    hub.refresh();
  }

  Future<void> _edit(BuildContext context, Script? s) async {
    final title = TextEditingController(text: s?.title ?? '');
    final text = TextEditingController(text: s?.text ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s == null ? t('Nouveau texte', 'New text') : t('Modifier', 'Edit'), style: Px.title(18)),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, decoration: InputDecoration(hintText: t('Titre', 'Title'))),
            const SizedBox(height: 8),
            TextField(controller: text, minLines: 6, maxLines: 14, decoration: InputDecoration(hintText: t('Ton texte…', 'Your text…'))),
          ]),
        ),
        actions: [
          if (s != null)
            TextButton(
                onPressed: () {
                  scripts.remove(s);
                  Navigator.pop(ctx, true);
                },
                child: Text(t('Supprimer', 'Delete'), style: const TextStyle(color: Color(0xFFB3261E)))),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok != true) return;
    if (scripts.contains(s)) {
      s!
        ..title = title.text.trim().isEmpty ? t('Sans titre', 'Untitled') : title.text.trim()
        ..text = text.text;
    } else if (s == null && text.text.trim().isNotEmpty) {
      scripts.add(Script(title.text.trim().isEmpty ? t('Sans titre', 'Untitled') : title.text.trim(), text.text));
      selected = scripts.length - 1;
    }
    selected = selected.clamp(0, math.max(0, scripts.length - 1));
    page = 0;
    _paginate();
    await save();
    hub.refresh();
    if (isActive) unawaited(redraw());
  }

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (current != null)
          PxCard(
            tint: Color(tint),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(current!.title, style: Px.title(18, color: Color(deep)))),
                Text('${pages.isEmpty ? 0 : page + 1}/${pages.length}', style: Px.px(12, color: Color(deep))),
              ]),
              const SizedBox(height: 8),
              Text(pages.isEmpty ? '' : pages[page], style: Px.body(16)),
              const SizedBox(height: 10),
              Row(children: [
                PxButton('◀', small: true, filled: false, onPressed: page > 0 ? () => onInput(inDouble) : null),
                const SizedBox(width: 8),
                PxButton('▶', small: true, onPressed: page < pages.length - 1 ? () => onInput(inClick) : null),
                const Spacer(),
                TextButton(onPressed: () => onInput(inLong), child: Text(t('Début', 'Start'))),
              ]),
            ]),
          ),
        Row(children: [
          Expanded(child: SectionTitle(t('Mes textes', 'My texts'), trailing: '${scripts.length}')),
          TextButton.icon(onPressed: () => _edit(context, null), icon: const Icon(Icons.add_rounded), label: Text(t('Nouveau', 'New'))),
        ]),
        for (var i = 0; i < scripts.length; i++)
          PxCard(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 8),
            bold: i == selected,
            onTap: () {
              selected = i;
              page = 0;
              _paginate();
              save();
              hub.refresh();
              if (isActive) unawaited(redraw());
            },
            child: Row(children: [
              Icon(i == selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: Color(deep)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(scripts[i].title, style: Px.body(15, bold: true)),
                  Text(scripts[i].text.replaceAll('\n', ' '), style: Px.body(12, color: Px.sub), maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
              IconButton(onPressed: () => _edit(context, scripts[i]), icon: const Icon(Icons.edit_rounded, color: Px.sub)),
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
              max: 34,
              divisions: 9,
              onChanged: (v) {
                textSize = v;
                hub.refresh();
              },
              onChangeEnd: (_) {
                _paginate();
                save();
                hub.refresh();
                if (isActive) unawaited(redraw());
              },
            ),
            PxSwitch(
              label: t('Défiler avec la tête', 'Scroll with your head'),
              help: t('Baisser la tête : page suivante, la lever : page précédente.', 'Look down: next page, look up: previous page.'),
              value: tilt,
              onChanged: (v) {
                tilt = v;
                save();
                hub.refresh();
                if (isActive) unawaited(glasses.mode(tilt: tilt));
              },
            ),
          ]),
        ),
      ]);
}
