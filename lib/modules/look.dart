import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

/// « C'est quoi ? » : un clic, et les lunettes disent ce que tu regardes.
class LookModule extends HaloModule {
  @override
  String get id => 'look';
  @override
  String get title => t('C’est quoi ?', 'What’s that?');
  @override
  String get subtitle => t('Un clic : ce que tu regardes, nommé', 'One click: what you’re looking at, named');
  @override
  String get tagline => t('Curieux ?', 'Curious?');
  @override
  PixelArt get icon => PxIcons.eye;
  @override
  int get tint => 0xFFE4EEFF;
  @override
  int get deep => 0xFF2D4A86;
  @override
  int get haloColor => HaloColor.cloudblue;
  @override
  String get status => busy ? t('je regarde…', 'looking…') : (found.isEmpty ? t('prêt', 'ready') : found.first.$1);
  @override
  String get gestures => t('Clic : qu’est-ce que je regarde ?', 'Click: what am I looking at?');
  @override
  bool get usesCamera => true;

  final snap = PhotoSnap();
  bool busy = false;
  List<(String, double)> found = [];
  Uint8List? photo;
  final Map<String, String> _tr = {};

  @override
  void onData(List<int> data) => snap.onData(data);

  @override
  Future<void> enter() => redraw();

  /// Les étiquettes de ML Kit sont en anglais : on les traduit (hors ligne) au besoin.
  Future<String> _translate(String label) async {
    if (I18n.lang == 'en') return label;
    final k = '${I18n.lang}:$label';
    final hit = _tr[k];
    if (hit != null) return hit;
    try {
      await hub.voice.prepareTranslator('en', I18n.lang);
      final r = await hub.voice.translator.translate(label, 'en', I18n.lang);
      final out = r.isEmpty ? label : r[0].toUpperCase() + r.substring(1);
      _tr[k] = out;
      return out;
    } catch (_) {
      return label;
    }
  }

  Future<void> look() async {
    if (busy || !hub.running) return;
    busy = true;
    hub.refresh();
    unawaited(glasses.sound(sndBlip));
    unawaited(glasses.show([Block(t('Je regarde…', 'Looking…'), HaloColor.grey, 20)],
        arcs: haloRing(HaloColor.cloudblue, span: 360), arts: [Art(PxIcons.eye, 104, 60, scale: 3)], top: 130, bottom: 180));
    try {
      final jpeg = await snap.take(glasses);
      if (jpeg == null) throw Exception(t('pas de photo reçue', 'no photo received'));
      photo = jpeg;
      final l = await native.invokeListMethod<Map>('labels', {'jpeg': jpeg}) ?? [];
      found = [
        for (final m in l.take(4)) (await _translate(m['label'] as String), (m['conf'] as num).toDouble()),
      ];
      hub.note('👁 ${found.map((f) => f.$1).join(', ')}');
      unawaited(glasses.sound(sndPickup, level: 0.4));
    } catch (e) {
      hub.note('⚠️ $e');
      found = [];
    } finally {
      busy = false;
      hub.refresh();
    }
    if (isActive) await redraw();
  }

  @override
  Future<void> redraw() {
    if (found.isEmpty) {
      return glasses.show(
        [Block(photo == null ? t('Regarde quelque chose, puis clic', 'Look at something, then click') : t('Je ne reconnais rien', 'I don’t recognise anything'), HaloColor.grey, 16, maxLines: 2)],
        arcs: haloRing(HaloColor.cloudblue),
        arts: [Art(PxIcons.eye, 96, 46, scale: 4)],
        top: 128,
        bottom: 200,
      );
    }
    final (top, conf) = found.first;
    return glasses.show(
      [
        Block(top, HaloColor.white, top.length > 14 ? 24 : 30, bold: true, maxLines: 2),
        Block(conf >= 0.8 ? t('j’en suis sûr', 'I’m sure') : t('je crois', 'I think'), HaloColor.cloudblue, 13),
        if (found.length > 1) Block(found.skip(1).map((f) => f.$1).join(' · '), HaloColor.grey, 14, maxLines: 2),
      ],
      arcs: haloRing(HaloColor.cloudblue, span: (conf * 300).round()),
      top: 70,
      bottom: 214,
    );
  }

  @override
  Future<void> onInput(int kind) async {
    if (kind == inClick) {
      await look();
    } else {
      await redraw();
    }
  }

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PxCard(
          tint: Color(tint),
          child: Text(
              t('Plantes, animaux, objets, plats, lieux… reconnus sur le téléphone, sans Internet. C’est une petite IA : elle donne des catégories (« fleur », « chien »), pas toujours l’espèce exacte.',
                  'Plants, animals, objects, dishes, places… recognised on the phone, offline. It’s a small AI: it gives categories (“flower”, “dog”), not always the exact species.'),
              style: Px.body(14, color: Color(deep))),
        ),
        PxButton(busy ? t('Je regarde…', 'Looking…') : t('C’est quoi ?', 'What’s that?'), icon: Icons.visibility_rounded, expand: true,
            onPressed: isActive && hub.running && !busy ? look : null),
        if (found.isNotEmpty || photo != null) ...[
          SectionTitle(t('Dernier coup d’œil', 'Last look')),
          PxCard(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (photo != null) ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(photo!, width: 96, height: 96, fit: BoxFit.cover)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (l, c) in found)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(children: [
                        Expanded(child: Text(l, style: Px.body(15, bold: true))),
                        Text('${(c * 100).round()} %', style: Px.body(12, color: Px.sub)),
                      ]),
                    ),
                ]),
              ),
            ]),
          ),
        ],
      ]);
}
