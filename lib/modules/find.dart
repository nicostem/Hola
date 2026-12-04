import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../engines/asr.dart';
import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/quant.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

class Spot {
  Spot(this.file, this.label, this.time, {this.lat, this.lon});
  final String file;
  String label;
  final DateTime time;
  final double? lat, lon;
  Map<String, dynamic> toJson() => {'f': file, 'l': label, 't': time.toIso8601String(), if (lat != null) 'la': lat, if (lon != null) 'lo': lon};
  static Spot fromJson(Map m) => Spot(m['f'] as String, m['l'] as String? ?? '', DateTime.parse(m['t'] as String),
      lat: (m['la'] as num?)?.toDouble(), lon: (m['lo'] as num?)?.toDouble());
}

/// « Où j'ai mis… ? » : une photo + un mot dit à voix haute, pour retrouver ses affaires.
class FindModule extends HaloModule {
  @override
  String get id => 'find';
  @override
  String get title => t('Où j’ai mis… ?', 'Where did I put…?');
  @override
  String get subtitle => t('Photo + un mot : clés, voiture, passeport…', 'Photo + a word: keys, car, passport…');
  @override
  String get tagline => t('Je retiens où c’est', 'I’ll remember where');
  @override
  PixelArt get icon => PxIcons.find;
  @override
  int get tint => 0xFFFFF1CC;
  @override
  int get deep => 0xFF7A5A00;
  @override
  int get haloColor => HaloColor.yellow;
  @override
  String get status => asking ? t('dis le nom…', 'say the name…') : t('${spots.length} objets', '${spots.length} items');
  @override
  String get gestures => t('Clic : retenir où je pose un objet · Double clic / bas : parcourir · Appui long : effacer celui affiché',
      'Click: remember where I put something · Double click / down: browse · Long press: delete the one shown');
  @override
  bool get usesCamera => true;

  final snap = PhotoSnap();
  final List<Spot> spots = [];
  final Map<String, Uint8List> jpegCache = {};
  String _dir = '';
  bool busy = false, asking = false;
  int _shown = -1;
  Spot? _pending;
  Timer? _askTimer;

  @override
  void onData(List<int> data) => snap.onData(data);

  @override
  Future<void> init() async {
    try {
      for (final j in jsonDecode(hub.prefs.getString('spots') ?? '[]') as List) {
        spots.add(Spot.fromJson(j as Map));
      }
    } catch (_) {}
  }

  Future<void> save() => hub.prefs.setString('spots', jsonEncode([for (final s in spots) s.toJson()]));

  Future<String> _folder() async {
    if (_dir.isNotEmpty) return _dir;
    final base = await native.invokeMethod<String>('filesDir') ?? '';
    final d = Directory('$base/ou');
    if (!d.existsSync()) d.createSync(recursive: true);
    return _dir = d.path;
  }

  Future<Uint8List?> jpegOf(Spot s) async {
    final hit = jpegCache[s.file];
    if (hit != null) return hit;
    try {
      final f = File('${await _folder()}/${s.file}');
      if (!f.existsSync()) return null;
      return jpegCache[s.file] = await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> remember() async {
    if (busy || !hub.running) return;
    busy = true;
    hub.refresh();
    unawaited(glasses.sound(sndBlip));
    unawaited(glasses.show([Block(t('Je regarde où c’est…', 'Looking where it is…'), HaloColor.grey, 18, maxLines: 2)],
        arcs: haloRing(HaloColor.yellow, span: 360), arts: [Art(PxIcons.find, 104, 56, scale: 3)], top: 130, bottom: 190));
    try {
      final jpeg = await snap.take(glasses);
      if (jpeg == null) throw Exception(t('pas de photo reçue', 'no photo received'));
      final now = DateTime.now();
      final name = 'ou_${now.millisecondsSinceEpoch}.jpg';
      await File('${await _folder()}/$name').writeAsBytes(jpeg);
      jpegCache[name] = jpeg;
      Map<String, dynamic>? loc;
      try {
        loc = await native.invokeMapMethod<String, dynamic>('lastLocation');
      } catch (_) {}
      final s = Spot(name, t('Objet', 'Item'), now, lat: (loc?['lat'] as num?)?.toDouble(), lon: (loc?['lon'] as num?)?.toDouble());
      spots.insert(0, s);
      while (spots.length > 60) {
        final old = spots.removeLast();
        try {
          File('${await _folder()}/${old.file}').deleteSync();
        } catch (_) {}
      }
      _shown = 0;
      await save();
      unawaited(glasses.sound(sndPickup, level: 0.4));
      await _askName(s);
    } catch (e) {
      hub.note('⚠️ $e');
      if (isActive) await redraw();
    } finally {
      busy = false;
      hub.refresh();
    }
  }

  /// On demande le nom de l'objet à voix haute (si la reconnaissance vocale est prête).
  Future<void> _askName(Spot s) async {
    final v = hub.voice;
    if (!v.asrReady) {
      await redraw();
      return;
    }
    _pending = s;
    asking = true;
    v.listener = onUtterance;
    v.detector.configure(minSilence: 0.6, maxSpeech: 6);
    v.detector.reset();
    v.detector.enabled = true;
    await glasses.listen(true);
    await glasses.status(stListen);
    await glasses.show([Block(t('C’est quoi ?', 'What is it?'), HaloColor.white, 22), Block(t('dis-le : « clés », « voiture »…', 'say it: “keys”, “car”…'), HaloColor.grey, 13)],
        arcs: haloRing(HaloColor.yellow, span: 360), arts: [Art(Mascot.listening, 104, 50, scale: 3)], top: 130, bottom: 200);
    _askTimer?.cancel();
    _askTimer = Timer(const Duration(seconds: 8), () => _stopAsking());
  }

  Future<void> _stopAsking() async {
    _askTimer?.cancel();
    if (!asking) return;
    asking = false;
    _pending = null;
    hub.voice.listener = null;
    hub.voice.detector.enabled = false;
    await glasses.listen(false);
    await glasses.status(stNone);
    hub.refresh();
    if (isActive) await redraw();
  }

  @override
  void onUtterance(Float32List audio) async {
    final s = _pending;
    if (s == null) return;
    _askTimer?.cancel();
    try {
      final asr = hub.voice.asr;
      if (asr != null) {
        var text = hub.voice.fix((await asr.transcribe(audio).timeout(const Duration(seconds: 20))).text.trim());
        text = text.replaceAll(RegExp(r'[.!?]+$'), '');
        if (text.isNotEmpty && !looksLikeHallucination(text)) {
          s.label = text[0].toUpperCase() + text.substring(1);
          await save();
          hub.note('📍 ${s.label}');
        }
      }
    } catch (e) {
      hub.note('⚠️ $e');
    }
    await _stopAsking();
  }

  @override
  Future<void> exit() async {
    if (asking) await _stopAsking();
  }

  @override
  Future<void> enter() async {
    _shown = spots.isEmpty ? -1 : 0;
    await redraw();
  }

  String _ago(DateTime d) {
    final m = DateTime.now().difference(d).inMinutes;
    if (m < 1) return t('à l’instant', 'just now');
    if (m < 60) return t('il y a $m min', '$m min ago');
    final h = m ~/ 60;
    if (h < 24) return t('il y a $h h', '${h}h ago');
    return t('il y a ${h ~/ 24} j', '${h ~/ 24}d ago');
  }

  @override
  Future<void> redraw() async {
    if (asking) return;
    if (_shown < 0 || _shown >= spots.length) {
      await glasses.show(
        [Block(t('Clic quand tu poses quelque chose', 'Click when you put something down'), HaloColor.grey, 16, maxLines: 2)],
        arcs: haloRing(HaloColor.yellow),
        arts: [Art(PxIcons.find, 96, 46, scale: 4)],
        top: 128,
        bottom: 200,
      );
      return;
    }
    final s = spots[_shown];
    final jpeg = await jpegOf(s);
    final pics = <Picture>[];
    if (jpeg != null) {
      final im = img.decodeJpg(jpeg);
      if (im != null) {
        final side = im.width < im.height ? im.width : im.height;
        final sq = img.copyCrop(im, x: (im.width - side) ~/ 2, y: (im.height - side) ~/ 2, width: side, height: side);
        final small = img.copyResize(sq, width: 48, height: 48, interpolation: img.Interpolation.average);
        pics.add(Picture(rgbaToSprite(small.convert(numChannels: 4).getBytes(order: img.ChannelOrder.rgba), 48, 48), 80, 62, scale: 2));
      }
    }
    await glasses.show(
      const [],
      arcs: haloRing(HaloColor.yellow, span: 50),
      pictures: pics,
      labels: [
        Label(s.label, 128, 30, HaloColor.white, 18, bold: true, maxWidth: 190),
        Label('${_ago(s.time)} · ${_shown + 1}/${spots.length}', 128, 172, HaloColor.yellow, 12),
      ],
    );
  }

  @override
  Future<void> onInput(int kind) async {
    if (asking) {
      if (kind == inClick || kind == inLong) await _stopAsking();
      return;
    }
    switch (kind) {
      case inClick:
        await remember();
      case inDouble:
      case inDown:
        if (spots.isNotEmpty) {
          _shown = (_shown + 1) % spots.length;
          await redraw();
        }
      case inUp:
        if (spots.isNotEmpty) {
          _shown = (_shown - 1 + spots.length) % spots.length;
          await redraw();
        }
      case inLong:
        if (_shown >= 0 && _shown < spots.length) {
          await delete(spots[_shown]);
          _shown = spots.isEmpty ? -1 : _shown.clamp(0, spots.length - 1);
          await redraw();
        }
      default:
        await redraw();
    }
  }

  Future<void> delete(Spot s) async {
    spots.remove(s);
    jpegCache.remove(s.file);
    try {
      File('${await _folder()}/${s.file}').deleteSync();
    } catch (_) {}
    await save();
    hub.refresh();
  }

  Future<void> _rename(BuildContext context, Spot s) async {
    final c = TextEditingController(text: s.label);
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Nom de l’objet', 'Item name')),
        content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.sentences),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('Annuler', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
    if (r != null && r.isNotEmpty) {
      s.label = r;
      await save();
      hub.refresh();
      if (isActive) unawaited(redraw());
    }
  }

  void _map(Spot s) {
    if (s.lat == null) return;
    native.invokeMethod('openUrl', {'url': 'https://www.google.com/maps/search/?api=1&query=${s.lat},${s.lon}'});
  }

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PxCard(
          tint: Color(tint),
          child: Text(
              t('Quand tu poses tes clés, ta voiture, ton passeport : un clic, et dis ce que c’est. Les photos restent dans l’app, pas dans la galerie.',
                  'When you put down your keys, park the car, stash your passport: click, and say what it is. Photos stay in the app, not in the gallery.'),
              style: Px.body(14, color: Color(deep))),
        ),
        PxButton(busy ? t('Photo…', 'Photo…') : t('Retenir où je pose', 'Remember where I put it'), icon: Icons.place_rounded, expand: true,
            onPressed: isActive && hub.running && !busy ? remember : null),
        SectionTitle(t('Objets', 'Items'), trailing: spots.isEmpty ? null : '${spots.length}'),
        if (spots.isEmpty) PxCard(child: Text(t('Rien pour l’instant.', 'Nothing yet.'), style: Px.body(14, color: Px.sub))),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 0.78,
          children: [
            for (final s in spots)
              PxCard(
                padding: const EdgeInsets.all(8),
                margin: EdgeInsets.zero,
                onTap: () => _rename(context, s),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: FutureBuilder<Uint8List?>(
                        future: jpegOf(s),
                        builder: (_, snap) => snap.data == null
                            ? Container(color: Px.card)
                            : Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(s.label, style: Px.body(14, bold: true), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Row(children: [
                    Expanded(child: Text(_ago(s.time), style: Px.body(11, color: Px.sub))),
                    if (s.lat != null)
                      GestureDetector(onTap: () => _map(s), child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.map_rounded, size: 18, color: Px.sub))),
                    GestureDetector(onTap: () => delete(s), child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.delete_outline_rounded, size: 18, color: Px.sub))),
                  ]),
                ]),
              ),
          ],
        ),
      ]);
}
