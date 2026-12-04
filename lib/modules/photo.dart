import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../hub/glasses.dart';
import '../hub/journal.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/quant.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

class Shot {
  Shot(this.jpeg, this.uri);
  final Uint8List jpeg;
  final String? uri;
  final DateTime time = DateTime.now();
}

/// Appareil photo des lunettes : un clic = une photo, enregistrée dans la
/// galerie du téléphone (Images > Hola) avec un aperçu pixel art.
class PhotoModule extends HaloModule {
  @override
  String get id => 'photo';
  @override
  String get title => 'Photo';
  @override
  String get subtitle => t('Un clic sur les lunettes = une photo', 'One click on the glasses = one photo');
  @override
  String get tagline => t('Souris !', 'Say cheese!');
  @override
  PixelArt get icon => PxIcons.camera;
  @override
  int get tint => 0xFFEAE6F7;
  @override
  int get deep => 0xFF4B4470;
  @override
  int get haloColor => HaloColor.cloudblue;
  @override
  String get status {
    final n = hub.journal.countToday('photo');
    return n == 0 ? t('prête', 'ready') : t('$n souvenir${n > 1 ? 's' : ''}', '$n memor${n > 1 ? 'ies' : 'y'}');
  }

  @override
  bool get usesCamera => true;
  @override
  String get gestures => t('Clic : prendre une photo · Double clic : revoir la dernière', 'Click: take a photo · Double click: see the last one');

  int quality = 3; // 0..4
  int rotation = 0; // degrés, pour remettre la photo droite
  final List<Shot> shots = [];
  bool _busy = false;
  final _chunks = BytesBuilder(copy: false);
  Timer? _timeout;

  @override
  Future<void> init() async {
    quality = hub.prefs.getInt('photoQuality') ?? 3;
    rotation = hub.prefs.getInt('photoRotation2') ?? 0;
  }

  Future<void> save() async {
    await hub.prefs.setInt('photoQuality', quality);
    await hub.prefs.setInt('photoRotation2', rotation);
  }

  @override
  Future<void> enter() async {
    await glasses.mode(tilt: false, camera: true);
    await idle();
  }

  @override
  Future<void> exit() async {
    _timeout?.cancel();
    _busy = false;
    await glasses.mode(tilt: false, camera: false);
  }

  @override
  Future<void> redraw() => idle();

  Future<void> idle() => glasses.show(
        [
          Block(
              shots.isEmpty
                  ? t('Clic = photo', 'Click = photo')
                  : t('${shots.length} photo${shots.length > 1 ? 's' : ''} · clic = photo', '${shots.length} photo${shots.length > 1 ? 's' : ''} · click = photo'),
              HaloColor.grey,
              18),
        ],
        arcs: haloRing(HaloColor.cloudblue),
        arts: [Art(PxIcons.camera, 96, 54, scale: 4)],
        labels: [Label(t('Souris !', 'Say cheese!'), 128, 128, HaloColor.white, 20, font: HaloFont.arcade)],
        top: 168,
        bottom: 214,
      );

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        await take();
      case inDouble:
      case inTap:
        if (shots.isNotEmpty) await preview(shots.first);
      case inDoubleTap:
        await idle();
    }
  }

  Future<void> take() async {
    if (_busy || !hub.running) return;
    _busy = true;
    _chunks.clear();
    hub.refresh();
    unawaited(glasses.sound(sndBlip));
    await glasses.photo(quality: quality);
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 25), () {
      if (!_busy) return;
      _busy = false;
      hub.note(t('⚠️ Photo : pas de réponse des lunettes', '⚠️ Photo: no answer from the glasses'));
      if (isActive) unawaited(idle());
      hub.refresh();
    });
  }

  @override
  void onData(List<int> data) {
    if (data.isEmpty || !_busy) return;
    if (data[0] == msgPhotoChunk) {
      _chunks.add(data.sublist(1));
    } else if (data[0] == msgPhotoEnd) {
      _chunks.add(data.sublist(1));
      _timeout?.cancel();
      unawaited(_received(_chunks.takeBytes()));
    }
  }

  Future<void> _received(Uint8List raw) async {
    try {
      var jpeg = raw;
      final decoded = img.decodeJpg(raw);
      if (decoded == null) throw Exception('image illisible (${raw.length} octets)');
      var im = decoded;
      if (rotation != 0) {
        im = img.copyRotate(im, angle: rotation);
        jpeg = Uint8List.fromList(img.encodeJpg(im, quality: 92));
      }
      String? uri;
      try {
        uri = await native.invokeMethod<String>('savePhoto', {'jpeg': jpeg});
      } catch (e) {
        hub.note('⚠️ ${t('Galerie', 'Gallery')} : $e');
      }
      final shot = Shot(jpeg, uri);
      shots.insert(0, shot);
      if (shots.length > 30) shots.removeLast();
      hub.journal.add(JournalEntry('photo', t('Photo', 'Photo')));
      hub.note(t('📸 Photo enregistrée dans la galerie', '📸 Photo saved to the gallery'));
      if (isActive) {
        unawaited(glasses.sound(sndPickup));
        await preview(shot, image: im);
      }
    } catch (e) {
      hub.note('⚠️ Photo : $e');
      if (isActive) unawaited(idle());
    } finally {
      _busy = false;
      hub.refresh();
    }
  }

  /// Aperçu en pixel art : 64x64, 15 couleurs + transparent, zoomé x2, en polaroid.
  Future<void> preview(Shot shot, {img.Image? image}) async {
    final im = image ?? img.decodeJpg(shot.jpeg);
    if (im == null) return;
    final side = im.width < im.height ? im.width : im.height;
    final square = img.copyCrop(im, x: (im.width - side) ~/ 2, y: (im.height - side) ~/ 2, width: side, height: side);
    final small = img.copyResize(square, width: 64, height: 64, interpolation: img.Interpolation.average);
    final sprite = rgbaToSprite(small.convert(numChannels: 4).getBytes(order: img.ChannelOrder.rgba), 64, 64);
    await glasses.show(
      const [],
      arcs: haloRing(HaloColor.cloudblue),
      pictures: [Picture(sprite, 64, 56, scale: 2)],
      arts: [Art(PxIcons.check, 120, 196, scale: 2)],
      labels: [Label(t('Clic !', 'Snap!'), 128, 22, HaloColor.yellow, 18, font: HaloFont.arcade)],
      shapes: const [
        // cadre façon polaroid
        Shape(60, 52, 136, 3, HaloColor.white),
        Shape(60, 185, 136, 3, HaloColor.white),
        Shape(60, 52, 3, 136, HaloColor.white),
        Shape(193, 52, 3, 136, HaloColor.white),
      ],
    );
  }

  // ------------------------------------------------------------ téléphone

  @override
  Widget buildPanel(BuildContext context) {
    final qualities = [t('Très basse', 'Very low'), t('Basse', 'Low'), t('Moyenne', 'Medium'), t('Haute', 'High'), t('Très haute', 'Very high')];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PxCard(
        tint: Color(tint),
        child: Row(children: [
          PixelArtView(PxIcons.camera, scale: 3),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t('Un clic, une photo', 'One click, one photo'), style: Px.title(16, color: Color(deep))),
              Text(t('Elles vont dans la galerie (Images › Hola).', 'They go to your gallery (Pictures › Hola).'),
                  style: Px.body(13, color: Color(deep))),
            ]),
          ),
        ]),
      ),
      PxButton(_busy ? t('Photo en cours…', 'Taking photo…') : t('Prendre une photo', 'Take a photo'),
          icon: Icons.photo_camera_rounded, expand: true, onPressed: isActive && hub.running && !_busy ? take : null),
      const SizedBox(height: 4),
      SectionTitle(t('Souvenirs', 'Memories'), trailing: shots.isEmpty ? null : '${shots.length}'),
      if (shots.isEmpty)
        PxCard(child: Text(t('Tes photos apparaîtront ici.', 'Your photos will show up here.'), style: Px.body(14, color: Px.sub)))
      else
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            for (final s in shots)
              GestureDetector(
                onTap: () => showDialog(
                  context: context,
                  builder: (_) => Dialog(
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                    child: Image.memory(s.jpeg, gaplessPlayback: true),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.memory(s.jpeg, fit: BoxFit.cover, gaplessPlayback: true),
                ),
              ),
          ],
        ),
      SectionTitle(t('Réglages', 'Settings')),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PxSlider(
              label: t('Qualité', 'Quality'),
              valueText: qualities[quality],
              value: quality.toDouble(),
              min: 0,
              max: 4,
              divisions: 4,
              onChanged: (x) {
                quality = x.round();
                hub.refresh();
              },
              onChangeEnd: (_) => save()),
          const SizedBox(height: 4),
          Text(t('Rotation de la photo', 'Photo rotation'), style: Px.body(15, bold: true)),
          Text(t('Si les photos sont de travers.', 'If photos come out sideways.'), style: Px.body(13, color: Px.sub)),
          const SizedBox(height: 8),
          PxChoice<int>(
            options: const [(0, '0°'), (90, '90°'), (180, '180°'), (270, '270°')],
            value: rotation,
            onChanged: (r) {
              rotation = r;
              hub.refresh();
              save();
            },
          ),
        ]),
      ),
    ]);
  }
}
