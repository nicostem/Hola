import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../engines/asr.dart' show detectTextLanguage;
import '../engines/languages.dart';
import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

/// Lire et traduire : un clic, une photo, et le texte vu est traduit dans les lunettes.
class ReaderModule extends HaloModule {
  ReaderModule({required this.sourceLang});

  /// Langue étrangère habituelle (celle du mode Traduction), pour aider la détection.
  final String Function() sourceLang;

  @override
  String get id => 'read';
  @override
  String get title => t('Lire', 'Read');
  @override
  String get subtitle => t('Un clic : le texte que tu vois, traduit', 'One click: the text you see, translated');
  @override
  String get tagline => t('Panneaux, menus, notices…', 'Signs, menus, labels…');
  @override
  PixelArt get icon => PxIcons.read;
  @override
  int get tint => 0xFFE6F5D8;
  @override
  int get deep => 0xFF3F6420;
  @override
  int get haloColor => HaloColor.lightgreen;
  @override
  String get status => busy ? t('je lis…', 'reading…') : (translated.isEmpty ? t('prêt', 'ready') : languageOf(lang).name);
  @override
  String get gestures => t('Clic : lire ce que je vois · Double clic : page suivante · Appui long : texte original / traduction',
      'Click: read what I see · Double click: next page · Long press: original / translation');

  @override
  bool get usesCamera => true;

  final snap = PhotoSnap();
  bool busy = false;
  String original = '';
  String translated = '';
  String lang = '';
  bool showOriginal = false;
  int page = 0;
  List<String> pages = [];
  Uint8List? photo; // dernière photo, en mémoire vive seulement

  @override
  void onData(List<int> data) => snap.onData(data);

  @visibleForTesting
  void debugShow(String orig, String tr, String l) {
    original = orig;
    translated = tr;
    lang = l;
    showOriginal = false;
    _paginate();
  }

  @override
  Future<void> enter() => redraw();

  @override
  Future<void> redraw() {
    if (pages.isEmpty) {
      return glasses.show(
        [Block(t('Vise un texte, puis clic', 'Aim at some text, then click'), HaloColor.grey, 17, maxLines: 2)],
        arcs: haloRing(HaloColor.lightgreen),
        arts: [Art(PxIcons.read, 96, 40, scale: 4)],
        labels: [Label(t('Lire', 'Read'), 128, 112, HaloColor.white, 22, font: HaloFont.arcade)],
        top: 150,
        bottom: 214,
      );
    }
    page = page.clamp(0, pages.length - 1);
    final n = pages.length;
    return glasses.show(
      [Block(pages[page], showOriginal ? HaloColor.grey : HaloColor.white, 19)],
      arcs: haloRing(HaloColor.lightgreen, span: n <= 1 ? 40 : 40 + (300 * page / (n - 1)).round()),
      labels: [
        Label('${showOriginal ? languageOf(lang).name : t('traduit', 'translated')}${n > 1 ? ' · ${page + 1}/$n' : ''}', 128, 26,
            HaloColor.lightgreen, 11, font: HaloFont.arcade),
      ],
      top: 48,
      bottom: 222,
    );
  }

  Block _block(String s) => Block(s, HaloColor.white, 19);

  void _paginate() {
    final txt = showOriginal ? original : translated;
    pages = txt.trim().isEmpty ? [] : paginate(txt.replaceAll('\n', ' · '), _block, top: 48, bottom: 222);
    page = 0;
  }

  Future<void> read() async {
    if (busy || !hub.running) return;
    busy = true;
    hub.refresh();
    unawaited(glasses.sound(sndBlip));
    unawaited(glasses.show([Block(t('Je lis…', 'Reading…'), HaloColor.grey, 20)],
        arcs: haloRing(HaloColor.lightgreen), arts: [Art(PxIcons.read, 104, 64, scale: 3)], top: 130, bottom: 180));
    try {
      final jpeg = await snap.take(glasses);
      if (jpeg == null) throw Exception(t('pas de photo reçue', 'no photo received'));
      photo = jpeg;
      final text = (await native.invokeMethod<String>('ocr', {'jpeg': jpeg}) ?? '').trim();
      if (text.length < 2) {
        original = translated = '';
        pages = [];
        await glasses.show([Block(t('Pas de texte lisible', 'No readable text'), HaloColor.grey, 20), Block(t('approche-toi, et bien en face', 'get closer, straight on'), HaloColor.grey, 14)],
            arcs: haloRing(HaloColor.grey), top: 100, bottom: 180);
        return;
      }
      original = text;
      final mine = I18n.lang;
      lang = await detectTextLanguage(text, expect: sourceLang(), mine: mine);
      if (lang == 'lb') lang = 'de'; // pas de modèle de traduction pour le luxembourgeois
      if (lang == mine || lang == 'und' || languages.every((l) => l.code != lang)) {
        translated = text;
        if (lang == 'und') lang = mine;
      } else {
        await hub.voice.prepareTranslator(lang, mine);
        final parts = <String>[];
        for (final line in text.split('\n')) {
          if (line.trim().isEmpty) continue;
          parts.add(await hub.voice.translator.translate(line, lang, mine));
        }
        translated = parts.join('\n');
      }
      showOriginal = false;
      _paginate();
      hub.note('👓 ${languageOf(lang).name} : ${translated.length > 80 ? '${translated.substring(0, 80)}…' : translated}');
      unawaited(glasses.sound(sndPickup, level: 0.5));
      if (isActive) await redraw();
    } catch (e) {
      hub.note('⚠️ ${t('Lecture', 'Reading')} : $e');
      if (isActive) await redraw();
    } finally {
      busy = false;
      hub.refresh();
    }
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        await read();
      case inDouble:
        if (pages.isNotEmpty) {
          page = (page + 1) % pages.length;
          await redraw();
        }
      case inLong:
        if (original.isNotEmpty) {
          showOriginal = !showOriginal;
          _paginate();
          await redraw();
        }
      case inTap:
      case inDoubleTap:
        await redraw();
    }
    hub.refresh();
  }

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PxCard(
          tint: Color(tint),
          child: Row(children: [
            PixelArtView(PxIcons.read, scale: 3),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                  t('Vise un panneau, un menu ou une notice et clique : le texte est lu et traduit en ${languageOf(I18n.lang).name.toLowerCase()}, sur le téléphone, sans Internet.',
                      'Aim at a sign, a menu or a label and click: the text is read and translated into ${languageOf(I18n.lang).name}, on the phone, offline.'),
                  style: Px.body(14, color: Color(deep))),
            ),
          ]),
        ),
        PxButton(busy ? t('Je lis…', 'Reading…') : t('Lire ce que je vois', 'Read what I see'),
            icon: Icons.translate_rounded, expand: true, onPressed: isActive && hub.running && !busy ? read : null),
        if (translated.isNotEmpty) ...[
          SectionTitle(t('Dernière lecture', 'Last reading'), trailing: languageOf(lang).name),
          PxCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(translated, style: Px.body(16, bold: true)),
              if (translated != original) ...[
                const Divider(height: 20),
                Text(original, style: Px.body(13, color: Px.sub)),
              ],
            ]),
          ),
          if (photo != null)
            ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(photo!, height: math.min(220, 400).toDouble(), fit: BoxFit.cover)),
        ],
      ]);
}
