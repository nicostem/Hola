import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

class Place {
  Place(this.name, this.lat, this.lon);
  String name;
  final double lat, lon;
  Map<String, dynamic> toJson() => {'n': name, 'a': lat, 'o': lon};
  static Place fromJson(Map m) => Place(m['n'] as String, (m['a'] as num).toDouble(), (m['o'] as num).toDouble());
}

/// Boussole : une flèche vers un lieu enregistré (ta voiture, ton hôtel…).
class CompassModule extends HaloModule {
  @override
  String get id => 'compass';
  @override
  String get title => t('Boussole', 'Compass');
  @override
  String get subtitle => t('Une flèche vers ta voiture, ton hôtel…', 'An arrow to your car, your hotel…');
  @override
  String get tagline => t('Par ici !', 'This way!');
  @override
  PixelArt get icon => PxIcons.compass;
  @override
  int get tint => 0xFFFFE3E0;
  @override
  int get deep => 0xFF9B2C2C;
  @override
  int get haloColor => HaloColor.red;
  @override
  String get status => target == null ? t('aucun lieu', 'no place') : '${target!.name}${distance == null ? '' : ' · ${_dist(distance!)}'}';
  @override
  String get gestures => t('Clic : lieu suivant · Appui long : enregistrer l’endroit où je suis', 'Click: next place · Long press: save where I am');

  static const _location = EventChannel('fr.halonotifications/location');
  static const _heading = EventChannel('fr.halonotifications/heading');

  final List<Place> places = [];
  int selected = 0;
  double? lat, lon, phoneHeading, gpsBearing, speed;
  StreamSubscription? _locSub, _headSub;
  DateTime _drawnAt = DateTime(2000);
  int _drawnAngle = -999;
  String error = '';

  Place? get target => places.isEmpty ? null : places[selected.clamp(0, places.length - 1)];

  double? get heading => (speed ?? 0) > 1.2 && gpsBearing != null ? gpsBearing : phoneHeading;

  double? get distance {
    final t = target;
    if (t == null || lat == null) return null;
    return _haversine(lat!, lon!, t.lat, t.lon);
  }

  double? get bearing {
    final t = target;
    if (t == null || lat == null) return null;
    final p1 = lat! * math.pi / 180, p2 = t.lat * math.pi / 180, dl = (t.lon - lon!) * math.pi / 180;
    final y = math.sin(dl) * math.cos(p2);
    final x = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  static double _haversine(double a1, double o1, double a2, double o2) {
    const r = 6371000.0;
    final p1 = a1 * math.pi / 180, p2 = a2 * math.pi / 180;
    final dp = (a2 - a1) * math.pi / 180, dl = (o2 - o1) * math.pi / 180;
    final h = math.sin(dp / 2) * math.sin(dp / 2) + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
    return 2 * r * math.asin(math.sqrt(h));
  }

  String _dist(double m) => m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)} km';

  @override
  Future<void> init() async {
    try {
      for (final j in jsonDecode(hub.prefs.getString('places') ?? '[]') as List) {
        places.add(Place.fromJson(j as Map));
      }
    } catch (_) {}
    selected = hub.prefs.getInt('placeSel') ?? 0;
  }

  Future<void> save() async {
    await hub.prefs.setString('places', jsonEncode([for (final p in places) p.toJson()]));
    await hub.prefs.setInt('placeSel', selected);
  }

  void _start() {
    _locSub ??= _location.receiveBroadcastStream().listen((e) {
      final m = e as Map;
      lat = (m['lat'] as num).toDouble();
      lon = (m['lon'] as num).toDouble();
      gpsBearing = (m['bearing'] as num?)?.toDouble();
      speed = (m['speed'] as num?)?.toDouble();
      _changed();
    }, onError: (Object e) {
      error = t('Autorise la position', 'Allow location');
      hub.refresh();
    });
    _headSub ??= _heading.receiveBroadcastStream().listen((e) {
      phoneHeading = (e as num).toDouble();
      _changed();
    }, onError: (Object e) {
      error = t('Pas de boussole dans ce téléphone', 'No compass in this phone');
    });
  }

  void _stop() {
    _locSub?.cancel();
    _locSub = null;
    _headSub?.cancel();
    _headSub = null;
  }

  void _changed() {
    hub.refresh();
    if (!isActive || !hub.running) return;
    final rel = _relative();
    final now = DateTime.now();
    if (rel != null && ((rel - _drawnAngle).abs() % 360 >= 12 || now.difference(_drawnAt).inSeconds >= 4) && now.difference(_drawnAt).inMilliseconds > 400) {
      unawaited(redraw());
    }
  }

  int? _relative() {
    final b = bearing, h = heading;
    if (b == null || h == null) return null;
    return ((b - h + 360) % 360).round();
  }

  Future<void> saveHere([String? name]) async {
    var la = lat, lo = lon;
    if (la == null) {
      final l = await native.invokeMapMethod<String, dynamic>('lastLocation');
      if (l != null) {
        la = (l['lat'] as num).toDouble();
        lo = (l['lon'] as num).toDouble();
      }
    }
    if (la == null || lo == null) {
      hub.note(t('⚠️ Position inconnue', '⚠️ Unknown location'));
      return;
    }
    final now = DateTime.now();
    places.add(Place(name ?? t('Repère ${now.hour}:${now.minute.toString().padLeft(2, '0')}', 'Pin ${now.hour}:${now.minute.toString().padLeft(2, '0')}'), la, lo));
    selected = places.length - 1;
    await save();
    hub.refresh();
    if (isActive) {
      unawaited(glasses.sound(sndPickup, level: 0.5));
      await redraw();
    }
  }

  @override
  Future<void> enter() async {
    _start();
    await redraw();
  }

  @override
  Future<void> exit() async => _stop();

  @override
  Future<void> redraw() {
    _drawnAt = DateTime.now();
    final tg = target;
    if (tg == null) {
      return glasses.show([Block(t('Appui long : enregistrer l’endroit où je suis', 'Long press: save where I am'), HaloColor.grey, 16, maxLines: 3)],
          arcs: haloRing(HaloColor.red), arts: [Art(PxIcons.compass, 96, 40, scale: 4)], top: 120, bottom: 214);
    }
    final rel = _relative();
    final d = distance;
    _drawnAngle = rel ?? -999;
    return glasses.show(
      [
        Block(tg.name, HaloColor.white, 18, bold: true, maxLines: 2),
        Block(d == null ? t('je cherche la position…', 'finding location…') : _dist(d), HaloColor.red, 22, font: HaloFont.arcade),
        if (rel == null && d != null) Block(t('tourne-toi pour trouver la flèche', 'turn around to find the arrow'), HaloColor.grey, 12),
      ],
      arcs: [
        Arc(0, 358, HaloColor.darkbrown, r: 122, thickness: 2),
        if (rel != null) Arc((rel - 12 + 360) % 360, (rel + 12) % 360, HaloColor.red, r: 122, thickness: 5),
      ],
      arts: [if (rel != null) Art(arrowArt(rel.toDouble(), c: 'W'), 92, 24, scale: 3) else Art(PxIcons.compass, 104, 40, scale: 3)],
      top: 122,
      bottom: 220,
    );
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        if (places.isNotEmpty) {
          selected = (selected + 1) % places.length;
          unawaited(save());
          await redraw();
        }
      case inLong:
        await saveHere();
      case inTap:
      case inDoubleTap:
      case inDouble:
        await redraw();
    }
    hub.refresh();
  }

  @override
  Widget buildPanel(BuildContext context) {
    final d = distance;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PxCard(
        tint: Color(tint),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(target?.name ?? t('Aucun lieu enregistré', 'No saved place'), style: Px.title(18, color: Color(deep))),
          if (d != null) Text(_dist(d), style: Px.title(28, color: Color(deep))),
          const SizedBox(height: 6),
          Text(
              t('La flèche suit la boussole du téléphone (tiens-le à plat devant toi) et, quand tu marches, ta direction GPS.',
                  'The arrow follows the phone’s compass (hold it flat in front of you) and, while walking, your GPS direction.'),
              style: Px.body(12, color: Color(deep))),
          if (error.isNotEmpty) Text(error, style: Px.body(12, color: Px.sub)),
        ]),
      ),
      PxButton(t('Enregistrer l’endroit où je suis', 'Save where I am'), icon: Icons.add_location_alt_rounded, expand: true, onPressed: () async {
        final c = TextEditingController(text: t('Ma voiture', 'My car'));
        final name = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(t('Nom du lieu', 'Place name'), style: Px.title(18)),
            content: TextField(controller: c, autofocus: true),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('Annuler', 'Cancel'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
            ],
          ),
        );
        if (name != null && name.isNotEmpty) await saveHere(name);
      }),
      SectionTitle(t('Mes lieux', 'My places'), trailing: '${places.length}'),
      for (var i = 0; i < places.length; i++)
        PxCard(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 8),
          bold: i == selected,
          onTap: () {
            selected = i;
            save();
            hub.refresh();
            if (isActive) unawaited(redraw());
          },
          child: Row(children: [
            Icon(i == selected ? Icons.navigation_rounded : Icons.place_outlined, color: Color(deep)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  '${places[i].name}${lat == null ? '' : ' · ${_dist(_haversine(lat!, lon!, places[i].lat, places[i].lon))}'}',
                  style: Px.body(15, bold: true)),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded, color: Px.sub),
              onPressed: () {
                places.removeAt(i);
                selected = 0;
                save();
                hub.refresh();
                if (isActive) unawaited(redraw());
              },
            ),
          ]),
        ),
    ]);
  }
}
