import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';

/// Compte à rebours : une fusée fait le tour du cadran, puis décolle à la fin.
/// Dans les autres modes, le temps restant s'affiche en petit en bas de l'écran.
/// Un minuteur de plus (pâtes, four…), lancé depuis le téléphone.
class ExtraTimer {
  ExtraTimer(this.label, this.total) : endAt = DateTime.now().add(Duration(seconds: total));
  final String label;
  final int total;
  final DateTime endAt;
  int get left => math.max(0, (endAt.difference(DateTime.now()).inMilliseconds / 1000).ceil());
}

class TimerModule extends HaloModule {
  @override
  String get id => 'timer';
  @override
  String get title => t('Minuteur', 'Timer');
  @override
  String get subtitle => t('Un compte à rebours qui décolle', 'A countdown that takes off');
  @override
  String get tagline => t('3, 2, 1… décollage !', '3, 2, 1… liftoff!');
  @override
  PixelArt get icon => PxIcons.rocket;
  @override
  int get tint => 0xFFE4EEFF;
  @override
  int get deep => 0xFF2D4A86;
  @override
  int get haloColor => HaloColor.skyblue;
  @override
  String get status => running || paused ? '${_fmt(left)}${paused ? t(' · pause', ' · paused') : ''}' : _fmt(duration);
  @override
  String get gestures => t('Clic : lancer / pause · Double clic : +1 min · Appui long : remettre à zéro',
      'Click: start / pause · Double click: +1 min · Long press: reset');

  int duration = 300; // secondes
  bool badge = true; // compteur en bas de l'écran dans les autres modes
  DateTime? _endAt;
  int _pausedLeft = 0;
  bool paused = false;
  bool get running => _endAt != null;
  final List<ExtraTimer> extras = [];
  String _launchLabel = '';
  Timer? _tick;
  bool _launching = false;

  int get left {
    final e = _endAt;
    if (e != null) return math.max(0, (e.difference(DateTime.now()).inMilliseconds / 1000).ceil());
    return paused ? _pausedLeft : duration;
  }

  /// Durée totale de la course en cours (pour la position de la fusée).
  int _total = 300;

  @override
  Future<void> init() async {
    duration = hub.prefs.getInt('timerSecs') ?? 300;
    badge = hub.prefs.getBool('timerBadge') ?? true;
    _total = duration;
  }

  Future<void> save() async {
    await hub.prefs.setInt('timerSecs', duration);
    await hub.prefs.setBool('timerBadge', badge);
  }

  String _fmt(int s) {
    if (s >= 3600) return '${s ~/ 3600}:${((s ~/ 60) % 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  /// Pour les captures d'écran : minuteur lancé avec [secondsLeft] restantes.
  @visibleForTesting
  void debugRunning(int secondsLeft) {
    _total = duration;
    paused = false;
    _endAt = DateTime.now().add(Duration(seconds: secondsLeft));
  }

  // ------------------------------------------------------------ commandes

  void start() {
    if (running) return;
    _launchLabel = '';
    final secs = paused ? _pausedLeft : duration;
    if (!paused) _total = duration;
    if (secs <= 0) return;
    _endAt = DateTime.now().add(Duration(seconds: secs));
    paused = false;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    unawaited(glasses.sound(sndJump, level: 0.6));
    _sync();
  }

  void pause() {
    if (!running) return;
    _pausedLeft = left;
    _endAt = null;
    paused = true;
    if (extras.isEmpty) _tick?.cancel();
    _sync();
  }

  void reset() {
    if (extras.isEmpty) _tick?.cancel();
    _endAt = null;
    paused = false;
    _total = duration;
    _sync();
  }

  void addMinute() {
    if (running) {
      _endAt = _endAt!.add(const Duration(minutes: 1));
      _total += 60;
    } else if (paused) {
      _pausedLeft += 60;
      _total += 60;
    } else {
      duration = math.min(duration + 60, 5 * 3600);
      _total = duration;
      save();
    }
    _sync();
  }

  void setDuration(int s) {
    duration = s.clamp(5, 5 * 3600);
    if (!running && !paused) _total = duration;
    save();
    _sync();
  }

  /// Écran, badge et téléphone à jour.
  void _sync() {
    hub.refresh();
    unawaited(_badge());
    if (isActive && hub.running && !_launching) unawaited(draw());
  }

  /// Le petit compteur des autres modes (dessiné par les lunettes elles-mêmes).
  Future<void> _badge() async {
    if (!hub.running) return;
    // le plus proche de la fin, tous minuteurs confondus
    int? soon = running ? left : null;
    for (final e in extras) {
      if (soon == null || e.left < soon) soon = e.left;
    }
    final onlyPaused = soon == null && paused;
    final show = badge && !isActive && (soon != null || onlyPaused);
    await glasses.timerBadge(show ? (soon ?? left) : null, paused: onlyPaused);
  }

  void addExtra(String label, int seconds) {
    extras.add(ExtraTimer(label, seconds));
    if (!(_tick?.isActive ?? false)) _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    unawaited(glasses.sound(sndJump, level: 0.6));
    _sync();
  }

  void removeExtra(ExtraTimer e) {
    extras.remove(e);
    _sync();
  }

  /// Après une reconnexion : remet le badge.
  Future<void> resync() => _badge();

  void _onTick() {
    for (final e in List.of(extras)) {
      if (e.left <= 0) {
        extras.remove(e);
        unawaited(_finish(label: e.label, extra: true));
      }
    }
    if (!running) {
      if (extras.isEmpty) _tick?.cancel();
      hub.refresh();
      if (isActive && hub.running && !_launching && extras.isNotEmpty) unawaited(draw());
      return;
    }
    if (left <= 0) {
      if (extras.isEmpty) _tick?.cancel();
      unawaited(_finish());
      return;
    }
    hub.refresh();
    if (isActive && hub.running && !_launching) unawaited(draw());
  }

  Future<void> _finish({String label = '', bool extra = false}) async {
    if (!extra) {
      _endAt = null;
      paused = false;
    }
    _launchLabel = label;
    hub.note(t('🚀 Minuteur terminé ! $label', '🚀 Timer done! $label'));
    hub.refresh();
    if (!hub.running) return;
    await glasses.timerBadge(null);
    final behind = hub.active;
    Timer(const Duration(seconds: 9), () => unawaited(_badge()));
    await launch();
    if (!isActive) {
      // par-dessus un autre mode : on y revient après quelques secondes
      Timer(const Duration(seconds: 8), () {
        if (hub.running && hub.active == behind) {
          if (behind == null) {
            unawaited(hub.backToMenu());
          } else {
            unawaited(behind.redraw());
          }
        }
      });
    }
  }

  // ------------------------------------------------------------ lunettes

  @override
  Future<void> enter() async {
    await glasses.timerBadge(null);
    await draw();
  }

  @override
  Future<void> exit() async {
    _launching = false;
    // le badge revient dans les autres modes
    Timer(const Duration(milliseconds: 300), () => unawaited(_badge()));
  }

  @override
  Future<void> redraw() => draw();

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        running ? pause() : start();
      case inDouble:
        addMinute();
      case inLong:
        reset();
        unawaited(glasses.sound(sndBlip));
      case inTap:
      case inDoubleTap:
        await draw();
    }
  }

  final Map<int, PixelArt> _rot = {};
  PixelArt _rocketAt(int deg) => _rot.putIfAbsent(((deg + 22) ~/ 45 * 45) % 360, () => rotateArt(PxIcons.rocket, (((deg + 22) ~/ 45) * 45 % 360).toDouble()));

  Future<void> draw() {
    final l = left;
    final total = math.max(1, _total);
    final p = (running || paused) ? (1 - l / total).clamp(0.0, 1.0) : 0.0;
    final ang = (p * 360).round();
    const r = 104.0;
    final rad = ang * math.pi / 180;
    final rx = 128 + r * math.sin(rad), ry = 128 - r * math.cos(rad);
    final rocket = _rocketAt(ang + 90);
    final hint = running
        ? t('clic : pause', 'click: pause')
        : paused
            ? t('en pause · clic : reprendre', 'paused · click: resume')
            : t('clic : décollage', 'click: liftoff');
    return glasses.show(
      [
        Block(hint, HaloColor.grey, 14),
        for (final e in extras.take(2)) Block('${e.label} ${_fmt(e.left)}', HaloColor.yellow, 13, maxLines: 1),
      ],
      arcs: [
        Arc(0, 358, HaloColor.nightblue, r: 104, thickness: 2),
        if (ang > 2) Arc(0, ang, HaloColor.skyblue, r: 104, thickness: 3),
      ],
      arts: [Art(rocket, (rx - 16).round(), (ry - 16).round(), scale: 2)],
      shapes: ang < 8 ? sparkles(0, color: HaloColor.skyblue) : const [],
      labels: [
        Label(_fmt(l), 128, 94, paused ? HaloColor.grey : HaloColor.white, 40, font: HaloFont.arcade),
        Label(t('Minuteur', 'Timer'), 128, 66, HaloColor.skyblue, 13, font: HaloFont.arcade),
      ],
      top: 150,
      bottom: 212,
    );
  }

  /// Fin : la fusée décolle du centre de l'écran.
  Future<void> launch() async {
    _launching = true;
    unawaited(glasses.sound(sndPowerup, always: true));
    final stars = confetti();
    for (final y in [120, 96, 64, 24, -20]) {
      final g = glasses.newGen();
      await glasses.show(
        const [],
        gen: g,
        shapes: stars,
        arts: [
          Art(PxIcons.rocket, 104, y, scale: 3),
          Art(PxIcons.flame, 104, y + 46, scale: 3),
        ],
        labels: [if (y < 70) Label(t('Décollage !', 'Liftoff!'), 128, 180, HaloColor.yellow, 26, font: HaloFont.arcade)],
      );
      await glasses.idle;
      await Future.delayed(const Duration(milliseconds: 250));
      if (!hub.running) break;
    }
    unawaited(glasses.sound(sndPowerup, always: true));
    await glasses.show(
      [Block(t('clic : relancer', 'click: restart'), HaloColor.grey, 14)],
      shapes: confetti(),
      labels: [
        Label(t('Temps écoulé !', 'Time’s up!'), 128, 96, HaloColor.yellow, 20, font: HaloFont.arcade, maxWidth: 200),
        Label(_launchLabel.isNotEmpty ? _launchLabel : _fmt(_total), 128, 132, HaloColor.white, 18, font: HaloFont.arcade, maxWidth: 190),
      ],
      top: 170,
      bottom: 210,
    );
    _launching = false;
  }

  // ------------------------------------------------------------ téléphone

  @override
  Widget buildPanel(BuildContext context) {
    final l = left;
    final total = math.max(1, _total);
    final p = (running || paused) ? (1 - l / total).clamp(0.0, 1.0) : 0.0;
    Widget step(String label, int d) => PxButton(label, small: true, filled: false, onPressed: () => setDuration(duration + d));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Px.dark, borderRadius: BorderRadius.circular(24)),
        child: Column(children: [
          SizedBox(
            width: 190,
            height: 190,
            child: CustomPaint(
              painter: _RingPainter(p.toDouble()),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  PixelArtView(PxIcons.rocket, scale: 2.5),
                  const SizedBox(height: 6),
                  Text(_fmt(l), style: Px.title(38, color: paused ? Px.onDarkSub : Px.onDark)),
                  if (paused) Text(t('en pause', 'paused'), style: Px.px(11, color: Px.onDarkSub)),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: PxButton(
                running ? 'Pause' : (paused ? t('Reprendre', 'Resume') : t('Décollage', 'Liftoff')),
                icon: running ? Icons.pause_rounded : Icons.rocket_launch_rounded,
                color: Px.gold,
                onPressed: running ? pause : start,
              ),
            ),
            const SizedBox(width: 8),
            PxButton(t('Zéro', 'Reset'), small: true, color: Px.dark2, onPressed: running || paused ? reset : null),
          ]),
        ]),
      ),
      SectionTitle(t('Durée', 'Duration'), trailing: _fmt(duration)),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in [1, 3, 5, 10, 15, 20, 25, 30, 45, 60])
              ChoiceChip(
                label: Text('$m min', style: Px.body(14, bold: true)),
                selected: duration == m * 60,
                onSelected: (_) => setDuration(m * 60),
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            for (final (l, d) in [('−1 min', -60), ('+1 min', 60), ('−10 s', -10), ('+10 s', 10)]) ...[
              Expanded(child: step(l, d)),
              if (d != 10) const SizedBox(width: 6),
            ],
          ]),
        ]),
      ),
      SectionTitle(t('Autres minuteurs', 'Other timers'), trailing: extras.isEmpty ? null : '${extras.length}'),
      for (final e in extras)
        PxCard(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            const Icon(Icons.timer_outlined, color: Px.sub),
            const SizedBox(width: 10),
            Expanded(child: Text(e.label, style: Px.body(15, bold: true))),
            Text(_fmt(e.left), style: Px.title(18)),
            IconButton(onPressed: () => removeExtra(e), icon: const Icon(Icons.close_rounded, color: Px.sub)),
          ]),
        ),
      PxButton(t('Ajouter un minuteur', 'Add a timer'), small: true, filled: false, icon: Icons.add_rounded, onPressed: () async {
        final label = TextEditingController(text: t('Pâtes', 'Pasta'));
        var mins = 10;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, set) => AlertDialog(
              title: Text(t('Nouveau minuteur', 'New timer'), style: Px.title(18)),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: label, decoration: InputDecoration(hintText: t('Nom', 'Name'))),
                const SizedBox(height: 12),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final m in [1, 3, 5, 8, 10, 12, 15, 20, 30, 45, 60])
                    ChoiceChip(label: Text('$m min'), selected: mins == m, onSelected: (_) => set(() => mins = m)),
                ]),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('Annuler', 'Cancel'))),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('Lancer', 'Start'))),
              ],
            ),
          ),
        );
        if (ok == true) addExtra(label.text.trim().isEmpty ? '$mins min' : label.text.trim(), mins * 60);
      }),
      SectionTitle(t('Réglages', 'Settings')),
      PxCard(
        child: PxSwitch(
          label: t('Compteur dans les autres modes', 'Countdown in other modes'),
          help: t('Le temps restant reste affiché en petit en bas de l’écran, et la fusée décolle par-dessus à la fin.',
              'The time left stays small at the bottom of the screen, and the rocket takes off on top at the end.'),
          value: badge,
          onChanged: (v) {
            badge = v;
            save();
            _sync();
          },
        ),
      ),
    ]);
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.p);
  final double p;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 8;
    canvas.drawCircle(c, r, Paint()
      ..color = const Color(0xFF2A3350)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4);
    if (p > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, p * 2 * math.pi, false,
          Paint()
            ..color = const Color(0xFF87CEEB)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 6);
    }
    final a = -math.pi / 2 + p * 2 * math.pi;
    canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * r, 7, Paint()..color = const Color(0xFFF2B544));
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.p != p;
}
