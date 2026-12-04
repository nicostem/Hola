import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engines/minimap.dart';

import '../hub/glasses.dart';
import '../hub/journal.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/quant.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

/// Une étape du guidage, lue dans la notification de Google Maps.
class NavStep {
  NavStep(this.raw);
  final Map raw;

  String _s(String k) => '${raw[k] ?? ''}'.trim();
  String get title => _s('title');
  String get text => _s('text');
  String get big => _s('big');
  String get sub => _s('sub');
  String get info => _s('info');
  String get summary => _s('summary');
  Uint8List? get icon => raw['icon'] is Uint8List ? raw['icon'] as Uint8List : null;
  int get iconSize => (raw['iconSize'] as int?) ?? 48;

  static final _dist = RegExp(r'(\d+(?:[.,]\d+)?)\s?(km|m|mi|ft|yd)\b', caseSensitive: false);
  static final _clock = RegExp(r'\b(\d{1,2})[:h](\d{2})\b');
  static final _duration = RegExp(r'(\d+\s?h(?:\s?\d+)?(?:\s?min)?|\d+\s?min)', caseSensitive: false);

  bool _isDistance(String s) {
    final m = _dist.firstMatch(s);
    return m != null && s.replaceAll(m.group(0)!, '').replaceAll(RegExp(r'[^\p{L}]', unicode: true), '').length < 4;
  }

  /// Distance avant la prochaine manœuvre (« 250 m »).
  String get distance {
    for (final s in [title, text, big]) {
      final m = _dist.firstMatch(s);
      if (m != null) return '${m.group(1)} ${m.group(2)!.toLowerCase()}';
    }
    return '';
  }

  /// Consigne complète (« Tournez à droite vers Rue de la Paix »).
  String get instruction {
    final cands = [title, text, big].where((s) => s.isNotEmpty && !_isDistance(s)).toList();
    if (cands.isEmpty) return '';
    var s = cands.first;
    final m = _dist.firstMatch(s);
    if (m != null) s = s.replaceFirst(m.group(0)!, '').replaceAll(RegExp(r'^[\s·,\-–]+|[\s·,\-–]+$'), '');
    return s;
  }

  /// Nom de la rue où tourner.
  String get street {
    final s = instruction;
    final m = RegExp(r'\b(?:vers|sur|dans|en direction de|direction|toward|onto|on)\s+(.+)$', caseSensitive: false).firstMatch(s);
    return (m?.group(1) ?? s).trim();
  }

  String get _rest => [sub, info, summary, big].join(' · ');

  /// Heure d'arrivée (« 14:32 »).
  String get eta {
    final parts = [sub, info, summary, big];
    for (final s in parts) {
      if (RegExp('arriv|eta', caseSensitive: false).hasMatch(s)) {
        final m = _clock.firstMatch(s);
        if (m != null) return '${m.group(1)!.padLeft(2, '0')}:${m.group(2)}';
      }
    }
    final m = _clock.firstMatch(_rest);
    return m == null ? '' : '${m.group(1)!.padLeft(2, '0')}:${m.group(2)}';
  }

  /// Temps restant (« 12 min »).
  String get remaining {
    final m = _duration.firstMatch(_rest);
    return m?.group(1)?.replaceAll(RegExp(r'\s+'), ' ') ?? '';
  }

  /// Distance restante jusqu'à l'arrivée.
  String get total {
    final m = _dist.firstMatch(_rest);
    return m == null ? '' : '${m.group(1)} ${m.group(2)!.toLowerCase()}';
  }

  /// Flèche de secours selon les mots de la consigne.
  PixelArt get fallbackArrow {
    final s = instruction.toLowerCase();
    if (s.contains('demi-tour') || s.contains('u-turn')) return NavArrows.uturn;
    if (s.contains('arriv') || s.contains('destination')) return NavArrows.finish;
    if (s.contains('gauche') || s.contains('left')) return NavArrows.left;
    if (s.contains('droite') || s.contains('right')) return NavArrows.right;
    return NavArrows.straight;
  }

  /// La flèche de Maps en 1 bit (48x48), ou null.
  Uint8List? get arrowBits {
    final ic = icon;
    if (ic == null || ic.length != iconSize * iconSize) return null;
    var on = 0;
    final out = Uint8List(ic.length);
    for (var i = 0; i < ic.length; i++) {
      if (ic[i] > 110) {
        out[i] = 1;
        on++;
      }
    }
    // icône vide ou pleine : inutilisable
    if (on < ic.length * 0.03 || on > ic.length * 0.85) return null;
    return out;
  }

  String get signature => '$distance|$instruction|$eta|$remaining|${icon?.length ?? 0}|${icon == null ? '' : icon!.fold<int>(0, (a, b) => (a * 31 + b) & 0x3FFFFFFF)}';
}

/// GPS : le guidage de Google Maps (flèche, distance, rue, heure d'arrivée)
/// recopié dans les lunettes. Il suffit de lancer un itinéraire dans Maps.
class NavigationModule extends HaloModule {
  @override
  String get id => 'gps';
  @override
  String get title => 'GPS';
  @override
  String get subtitle => t('Le guidage Google Maps dans les lunettes', 'Google Maps directions in your glasses');
  @override
  String get tagline => t('On se balade ?', 'Going for a walk?');
  @override
  PixelArt get icon => PxIcons.gps;
  @override
  int get tint => 0xFFDDF3E5;
  @override
  int get deep => 0xFF25603E;
  @override
  int get haloColor => HaloColor.green;
  @override
  String get status => navigating
      ? (step?.distance.isNotEmpty == true ? t('dans ${step!.distance}', 'in ${step!.distance}') : t('guidage', 'guiding'))
      : t('attend Maps', 'waiting for Maps');
  @override
  String get gestures => t('Clic : réafficher · Le guidage se met à jour tout seul', 'Click: show again · Directions update by themselves');

  NavStep? step;
  bool navigating = false;

  // mini-carte
  bool mapOn = true;
  bool locationOk = false;
  final map = MiniMap();
  MapImage? mapImage;
  int _mapVersion = 0;
  double? lat, lon;
  double bearing = 0;
  StreamSubscription? _locSub;
  DateTime _lastMap = DateTime(2000);
  double? _mapLat, _mapLon;
  double _mapBearing = 0;
  bool _mapBusy = false;
  static const _location = EventChannel('fr.halonotifications/location');

  /// Pour les captures d'écran : dessine même si le mode GPS n'est pas actif.
  @visibleForTesting
  bool debugActive = false;
  bool autoOpen = true;
  bool showRaw = false;
  String _shown = '';
  DateTime _lastDraw = DateTime(2000);
  Timer? _pending;

  @override
  Future<void> init() async {
    autoOpen = hub.prefs.getBool('navAutoOpen') ?? true;
    mapOn = hub.prefs.getBool('navMap') ?? true;
    try {
      final m = await native.invokeMethod<Map>('navState');
      if (m != null) {
        step = NavStep(m);
        navigating = true;
      }
    } catch (_) {}
  }

  /// Événements « nav » / « navEnd » venant de la notification de Maps.
  void handle(Map event) {
    if (event['type'] == 'navEnd') {
      final was = navigating;
      navigating = false;
      hub.refresh();
      final last = step;
      if (was && last != null && last.street.isNotEmpty) {
        hub.journal.add(JournalEntry('nav', last.street, detail: [last.eta, last.total].where((x) => x.isNotEmpty).join(' · ')));
      }
      if (was && isActive && hub.running) unawaited(showEnd());
      return;
    }
    final started = !navigating;
    step = NavStep(event);
    navigating = true;
    hub.refresh();
    if (!hub.running) return;
    if (started && autoOpen && !isActive) {
      hub.note(t('🧭 Guidage Google Maps détecté : ouverture du GPS', '🧭 Google Maps directions detected: opening GPS'));
      unawaited(hub.openModule(this));
      return;
    }
    if (isActive) _schedule();
  }

  void _schedule() {
    final wait = 700 - DateTime.now().difference(_lastDraw).inMilliseconds;
    _pending?.cancel();
    if (wait <= 0) {
      unawaited(draw());
    } else {
      _pending = Timer(Duration(milliseconds: wait), () => unawaited(draw()));
    }
  }

  // ------------------------------------------------------------ position et carte

  Future<void> _startLocation() async {
    if (!mapOn || _locSub != null) return;
    try {
      locationOk = await native.invokeMethod<bool>('locationGranted') ?? false;
      if (!locationOk) locationOk = await native.invokeMethod<bool>('askLocation') ?? false;
    } catch (_) {}
    hub.refresh();
    if (!locationOk) return;
    _locSub = _location.receiveBroadcastStream().listen(
      (e) => _onLocation(e as Map),
      onError: (Object e) => hub.note('⚠️ Position : $e'),
    );
  }

  void _stopLocation() {
    _locSub?.cancel();
    _locSub = null;
  }

  void _onLocation(Map m) {
    final la = (m['lat'] as num?)?.toDouble(), lo = (m['lon'] as num?)?.toDouble();
    if (la == null || lo == null) return;
    final speed = (m['speed'] as num?)?.toDouble() ?? 0;
    final b = (m['bearing'] as num?)?.toDouble();
    // la direction n'a de sens qu'en mouvement
    if (b != null && speed > 0.8) bearing = b;
    lat = la;
    lon = lo;
    unawaited(_updateMap());
  }

  double _dist(double la1, double lo1, double la2, double lo2) {
    const k = 111320.0;
    final dx = (lo2 - lo1) * k * math.cos(la1 * math.pi / 180), dy = (la2 - la1) * k;
    return math.sqrt(dx * dx + dy * dy);
  }

  Future<void> _updateMap({bool force = false}) async {
    final la = lat, lo = lon;
    if (la == null || lo == null || _mapBusy || !mapOn) return;
    final moved = _mapLat == null ? 1e9 : _dist(_mapLat!, _mapLon!, la, lo);
    var turn = (bearing - _mapBearing).abs() % 360;
    if (turn > 180) turn = 360 - turn;
    final age = DateTime.now().difference(_lastMap);
    if (!force && (age < const Duration(seconds: 3) || (moved < 12 && turn < 20))) return;
    _mapBusy = true;
    try {
      final im = await map.render(la, lo, bearing);
      if (im != null) {
        mapImage = im;
        _mapVersion++;
        _mapLat = la;
        _mapLon = lo;
        _mapBearing = bearing;
        _lastMap = DateTime.now();
        hub.refresh();
        if (isActive && navigating) _schedule();
      }
    } finally {
      _mapBusy = false;
    }
  }

  /// Pour les captures d'écran : position fixe.
  @visibleForTesting
  Future<void> debugLocation(double la, double lo, double b) async {
    lat = la;
    lon = lo;
    bearing = b;
    await _updateMap(force: true);
  }

  @override
  Future<void> enter() async {
    unawaited(_startLocation());
    _shown = '';
    if (navigating && step != null) {
      await draw(force: true);
    } else {
      await waiting();
    }
  }

  @override
  Future<void> exit() async {
    _pending?.cancel();
    _stopLocation();
  }

  @override
  Future<void> redraw() async {
    _shown = '';
    await enter();
  }

  @override
  Future<void> onInput(int kind) async {
    if (kind == inClick || kind == inTap || kind == inDouble) await redraw();
  }

  Future<void> waiting() => glasses.show(
        [Block(t('Lance un itinéraire dans Google Maps', 'Start a route in Google Maps'), HaloColor.grey, 18, maxLines: 3)],
        arcs: haloRing(HaloColor.green),
        arts: [Art(PxIcons.gps, 96, 46, scale: 4)],
        labels: [Label(t('On se balade ?', 'Going for a walk?'), 128, 118, HaloColor.white, 18, font: HaloFont.arcade)],
        top: 156,
        bottom: 220,
      );

  Future<void> showEnd() {
    unawaited(glasses.sound(sndPowerup));
    return glasses.show(
      [Block(step?.street ?? '', HaloColor.white, 18, maxLines: 2)],
      shapes: confetti(),
      arts: [Art(NavArrows.finish, 92, 44, scale: 3)],
      labels: [Label(t('Arrivé !', 'You made it!'), 128, 122, HaloColor.yellow, 24, font: HaloFont.arcade)],
      top: 168,
      bottom: 216,
    );
  }

  /// Côté du virage, pour allumer l'anneau du bon côté.
  int _turnSide(NavStep s) {
    final a = s.fallbackArrow;
    if (a == NavArrows.right) return 70;
    if (a == NavArrows.left) return 290;
    if (a == NavArrows.uturn) return 180;
    return 0;
  }

  Future<void> draw({bool force = false}) async {
    final s = step;
    if (s == null || ((!isActive || !hub.running) && !debugActive)) return;
    final sig = '${s.signature}|${mapOn ? _mapVersion : -1}';
    if (!force && sig == _shown) return;
    _shown = sig;
    _lastDraw = DateTime.now();

    final bits = s.arrowBits;
    final dist = s.distance;
    final street = s.street;
    final m = mapOn ? mapImage : null;

    if (m != null) {
      // flèche + distance en haut, rue, puis la mini-carte entourée de l'heure d'arrivée
      const mapX = 128 - 56, mapY = 114; // carte 56x56 zoomée x2 = 112 px
      final ring = <Shape>[];
      for (var k = 0; k < 36; k++) {
        final a = k * 2 * math.pi / 36;
        ring.add(Shape((128 + 59 * math.cos(a)).round() - 1, (mapY + 56 + 59 * math.sin(a)).round() - 1, 3, 3, HaloColor.green));
      }
      final distW = dist.isEmpty ? 0 : textWidth(dist.toUpperCase(), 26, bold: true).ceil();
      final arrowW = bits != null ? s.iconSize : 48;
      final x0 = 128 - (arrowW + 10 + distW) ~/ 2;
      await glasses.show(
        [if (street.isNotEmpty) Block(street, HaloColor.white, 19, bold: true, maxLines: 2)],
        pictures: [Picture(m.sprite, mapX, mapY, scale: 2)],
        monos: [if (bits != null) Mono(bits, s.iconSize, s.iconSize, x0, 22, HaloColor.green)],
        arts: [
          if (bits == null) Art(s.fallbackArrow, x0, 22, scale: 2),
          Art(PxIcons.me, 128 - 7, mapY + 56 - 6, scale: 2),
          if (s.eta.isNotEmpty) Art(PxIcons.clock, 44 - 8, 146, scale: 2),
        ],
        labels: [
          if (dist.isNotEmpty) Label(dist.toUpperCase(), x0 + arrowW + 10, 32, HaloColor.yellow, 26, bold: true, centered: false),
          if (s.eta.isNotEmpty) Label(s.eta, 44, 166, HaloColor.skyblue, 17, bold: true),
          if (s.remaining.isNotEmpty) Label(s.remaining, 213, 152, HaloColor.skyblue, 17, bold: true),
          if (s.total.isNotEmpty && s.total != dist) Label(s.total, 213, 174, HaloColor.grey, 15),
        ],
        arcs: haloRing(HaloColor.green, at: _turnSide(s), span: 60),
        shapes: ring,
        top: 74,
        bottom: 118,
      );
      return;
    }

    final bottom = [
      if (s.eta.isNotEmpty) s.eta,
      if (s.remaining.isNotEmpty) s.remaining,
      if (s.total.isNotEmpty && s.total != dist) s.total,
    ].join(' · ');

    await glasses.show(
      [if (street.isNotEmpty) Block(street, HaloColor.white, 22, bold: true, maxLines: 2)],
      monos: [if (bits != null) Mono(bits, s.iconSize, s.iconSize, 128 - s.iconSize, 24, HaloColor.green, scale: 2)],
      arts: [
        if (bits == null) Art(s.fallbackArrow, 80, 24, scale: 4),
        if (bottom.isNotEmpty) Art(PxIcons.clock, 128 - 7, 186, scale: 2),
      ],
      labels: [
        if (dist.isNotEmpty) Label(dist.toUpperCase(), 128, 126, HaloColor.yellow, 24, font: HaloFont.arcade),
        if (bottom.isNotEmpty) Label(bottom, 128, 202, HaloColor.skyblue, 15, bold: true, maxWidth: 190),
      ],
      arcs: haloRing(HaloColor.green, at: _turnSide(s), span: 60),
      top: dist.isEmpty ? 128 : 154,
      bottom: bottom.isEmpty ? 236 : 186,
    );
  }

  // ------------------------------------------------------------ téléphone

  @override
  Widget buildPanel(BuildContext context) {
    final s = step;
    final deepC = Color(deep);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (navigating && s != null)
        PxCard(
          bold: true,
          shadow: const Color(0xFF3EE08F),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _ArrowPreview(s),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (s.distance.isNotEmpty) Text(s.distance, style: Px.title(30, color: deepC)),
                  Text(s.street, style: Px.title(17, weight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Text([
                    if (s.eta.isNotEmpty) t('arrivée ${s.eta}', 'arrive ${s.eta}'),
                    if (s.remaining.isNotEmpty) s.remaining,
                    if (s.total.isNotEmpty) s.total,
                  ].join(' · '), style: Px.px(13, color: deepC)),
                ]),
              ),
            ]),
            if (mapOn && mapImage != null) ...[
              const SizedBox(height: 14),
              Row(children: [
                Container(
                  decoration: const BoxDecoration(color: Colors.black, shape: BoxShape.circle),
                  padding: const EdgeInsets.all(6),
                  child: RgbaView(mapImage!.rgba, mapImage!.size, mapImage!.size, scale: 2),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text('${t('Mini-carte, tête en haut', 'Mini-map, heading up')}\n${MiniMap.attribution}', style: Px.body(12, color: Px.sub))),
              ]),
            ],
          ]),
        )
      else
        PxCard(
          tint: Color(tint),
          child: Row(children: [
            PixelArtView(PxIcons.gps, scale: 3),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                  t('Lance un itinéraire dans Google Maps : la flèche, la distance, la rue et l’heure d’arrivée s’affichent dans les lunettes.',
                      'Start a route in Google Maps: arrow, distance, street and arrival time show up in your glasses.'),
                  style: Px.body(14, color: deepC)),
            ),
          ]),
        ),
      PxButton(t('Ouvrir Google Maps', 'Open Google Maps'), icon: Icons.map_rounded, expand: true, onPressed: () => native.invokeMethod('openMaps')),
      const SizedBox(height: 4),
      SectionTitle(t('Réglages', 'Settings')),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PxSwitch(
            label: t('Ouvrir le GPS automatiquement', 'Open GPS automatically'),
            help: t('Dès qu’un guidage démarre dans Google Maps.', 'As soon as Google Maps starts guiding.'),
            value: autoOpen,
            onChanged: (v) {
              autoOpen = v;
              hub.prefs.setBool('navAutoOpen', v);
              hub.refresh();
            },
          ),
          PxSwitch(
            label: t('Mini-carte dans les lunettes', 'Mini-map in the glasses'),
            help: locationOk || !mapOn
                ? t('Les rues autour de toi, en bleu discret, direction de marche en haut.', 'Streets around you in soft blue, heading up.')
                : t('Il faut autoriser la position du téléphone.', 'Phone location access is needed.'),
            value: mapOn,
            onChanged: (v) {
              mapOn = v;
              hub.prefs.setBool('navMap', v);
              if (v && isActive) {
                unawaited(_startLocation());
              } else if (!v) {
                _stopLocation();
              }
              hub.refresh();
              if (isActive) unawaited(redraw());
            },
          ),
          if (mapOn && !locationOk)
            PxButton(t('Autoriser la position', 'Allow location'), small: true, onPressed: () async {
              locationOk = await native.invokeMethod<bool>('askLocation') ?? false;
              hub.refresh();
              if (isActive) unawaited(_startLocation());
            }),
          PxSwitch(
            label: t('Voir les données brutes de Maps', 'Show raw Maps data'),
            help: t('Pour vérifier ce que Maps envoie.', 'To check what Maps sends.'),
            value: showRaw,
            onChanged: (v) {
              showRaw = v;
              hub.refresh();
            },
          ),
          if (showRaw && s != null)
            SelectableText(
              'title: ${s.title}\ntext: ${s.text}\nbig: ${s.big}\nsub: ${s.sub}\ninfo: ${s.info}\nsummary: ${s.summary}\n'
              'icon: ${s.icon == null ? '-' : '${s.iconSize}x${s.iconSize}'}',
              style: Px.body(12, color: Px.sub),
            ),
        ]),
      ),
    ]);
  }
}

class _ArrowPreview extends StatelessWidget {
  const _ArrowPreview(this.step);
  final NavStep step;

  @override
  Widget build(BuildContext context) {
    final bits = step.arrowBits;
    if (bits == null) return PixelArtView(step.fallbackArrow, scale: 3);
    return CustomPaint(size: Size(step.iconSize * 1.5, step.iconSize * 1.5), painter: _BitsPainter(bits, step.iconSize));
  }
}

class _BitsPainter extends CustomPainter {
  _BitsPainter(this.bits, this.n);
  final Uint8List bits;
  final int n;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / n;
    final p = Paint()
      ..color = const Color(0xFF2E9E62)
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (bits[y * n + x] == 1) canvas.drawRect(Rect.fromLTWH(x * s, y * s, s + 0.3, s + 0.3), p);
      }
    }
  }

  @override
  bool shouldRepaint(_BitsPainter o) => o.bits != bits;
}
