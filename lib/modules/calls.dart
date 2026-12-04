import 'dart:async';

import 'package:flutter/material.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

class CallInfo {
  CallInfo(this.name, this.app);
  final String name, app;
  final DateTime time = DateTime.now();
  bool answered = false;
  DateTime? answeredAt;
}

/// Appel entrant : qui appelle s'affiche par-dessus tout, avec répondre / refuser.
class CallsModule extends HaloModule {
  @override
  String get id => 'calls';
  @override
  String get title => t('Appels', 'Calls');
  @override
  String get subtitle => t('Qui t’appelle, et répondre d’un clic', 'Who’s calling, and answer with a click');
  @override
  String get tagline => t('Allô ?', 'Hello?');
  @override
  PixelArt get icon => PxIcons.phone;
  @override
  int get tint => 0xFFDDF3E5;
  @override
  int get deep => 0xFF25603E;
  @override
  int get haloColor => HaloColor.green;
  @override
  String get status => ringing != null ? t('ça sonne !', 'ringing!') : (recent.isEmpty ? t('prêt', 'ready') : t('${recent.length} récents', '${recent.length} recent'));
  @override
  String get gestures => t('Quand ça sonne : clic pour répondre · appui long pour refuser · triple clic pour masquer',
      'When it rings: click to answer · long press to decline · triple click to hide');

  bool enabled = true;
  bool ring = true;

  /// Donne un souvenir sur la personne (branché sur la Mémoire).
  String? Function(String name)? memoryHint;

  CallInfo? ringing;
  CallInfo? ongoing;
  final List<CallInfo> recent = [];
  Timer? _ringTimer;
  bool _shown = false;
  bool _canAnswer = false;

  @override
  Future<void> init() async {
    enabled = hub.prefs.getBool('callsOn') ?? true;
    ring = hub.prefs.getBool('callsRing') ?? true;
  }

  Future<void> save() async {
    await hub.prefs.setBool('callsOn', enabled);
    await hub.prefs.setBool('callsRing', ring);
  }

  /// Événements du téléphone : {type: call, state: ringing|ongoing, name, app} et {type: callEnd}.
  void handle(Map m) {
    if (m['type'] == 'callEnd') {
      _end();
      return;
    }
    final name = (m['name'] as String? ?? '').trim();
    final app = m['app'] as String? ?? '';
    if (m['state'] == 'ringing') {
      if (ringing != null && ringing!.name == name) return;
      final c = CallInfo(name.isEmpty ? t('Numéro inconnu', 'Unknown number') : name, app);
      ringing = c;
      _canAnswer = m['canAnswer'] == true;
      recent.insert(0, c);
      if (recent.length > 20) recent.removeLast();
      hub.note('📞 ${c.name}');
      hub.refresh();
      if (enabled && hub.running) unawaited(_showRinging());
    } else {
      final c = ringing ?? (recent.isNotEmpty ? recent.first : null);
      ringing = null;
      _ringTimer?.cancel();
      if (c != null) {
        c.answered = true;
        c.answeredAt ??= DateTime.now();
        ongoing = c;
      }
      hub.refresh();
      if (_shown && hub.running) unawaited(_showOngoing());
    }
  }

  void _end() {
    _ringTimer?.cancel();
    final wasShown = _shown;
    ringing = null;
    ongoing = null;
    _shown = false;
    hub.refresh();
    if (wasShown && hub.running) unawaited(hub.redrawCurrent());
  }

  /// Gestes quand un appel est affiché (prioritaires sur le mode en cours).
  bool takeInput(int kind) {
    // pendant un appel : un tap montre qui est en ligne et depuis combien de temps
    if (!_shown && ongoing != null && kind == inTap) {
      _shown = true;
      unawaited(_showOngoing());
      return true;
    }
    if (!_shown) return false;
    switch (kind) {
      case inClick:
        if (ringing != null) unawaited(answer());
      case inLong:
        unawaited(decline());
      case inTriple:
        _shown = false;
        _ringTimer?.cancel();
        unawaited(hub.redrawCurrent());
      default:
        break;
    }
    return true;
  }

  Future<void> answer() async {
    final ok = await native.invokeMethod<bool>('callAction', {'action': 'answer'}) ?? false;
    if (!ok) hub.note(t('⚠️ Impossible de répondre depuis les lunettes avec cette app de téléphone', '⚠️ Can’t answer from the glasses with this phone app'));
  }

  Future<void> decline() async {
    await native.invokeMethod<bool>('callAction', {'action': ongoing != null ? 'hangup' : 'decline'});
  }

  Future<void> _showRinging() async {
    final c = ringing;
    if (c == null) return;
    _shown = true;
    final hint = memoryHint?.call(c.name);
    await glasses.show(
      [
        Block(c.name, HaloColor.white, c.name.length > 14 ? 22 : 28, bold: true, maxLines: 2),
        if (hint != null) Block(hint, HaloColor.orange, 14, maxLines: 2),
        Block(_canAnswer ? t('clic : répondre · long : refuser', 'click: answer · long: decline') : c.app, HaloColor.grey, 13),
      ],
      arcs: haloRing(HaloColor.green, span: 120),
      arts: [Art(PxIcons.phone, 104, 30, scale: 3)],
      shapes: sparkles(0, color: HaloColor.green),
      top: 86,
      bottom: 220,
    );
    _ringTimer?.cancel();
    if (ring) {
      unawaited(glasses.sound(sndBlip, level: 0.4, ms: 80, always: true));
      _ringTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
        if (ringing == null || !_shown) {
          _ringTimer?.cancel();
          return;
        }
        unawaited(glasses.sound(sndBlip, level: 0.4, ms: 80, always: true));
      });
    }
  }

  Future<void> _showOngoing() async {
    final c = ongoing;
    if (c == null) return;
    await glasses.show(
      [
        Block(c.name, HaloColor.white, 22, bold: true, maxLines: 2),
        Block(_duration(c), HaloColor.green, 22, font: HaloFont.arcade),
        Block(t('appui long : raccrocher · tap : revoir', 'long press: hang up · tap: show again'), HaloColor.grey, 12),
      ],
      arcs: haloRing(HaloColor.green, span: 360),
      arts: [Art(PxIcons.phone, 112, 44, scale: 2)],
      top: 96,
      bottom: 200,
    );
    // l'écran se libère au bout de quelques secondes, l'appel continue
    Timer(const Duration(seconds: 6), () {
      if (_shown && ongoing == c) {
        _shown = false;
        unawaited(hub.redrawCurrent());
      }
    });
  }

  // ------------------------------------------------------------ comme un mode

  @override
  Future<void> enter() => redraw();

  @override
  Future<void> redraw() {
    if (ringing != null) return _showRinging();
    return glasses.show(
      [
        if (recent.isEmpty) Block(t('Aucun appel récent', 'No recent calls'), HaloColor.grey, 16),
        for (final c in recent.take(3)) Block('${c.name}  ${_hhmm(c.time)}', c.answered ? HaloColor.white : HaloColor.red, 15, maxLines: 1),
      ],
      arcs: haloRing(HaloColor.green),
      arts: [Art(PxIcons.phone, 112, 34, scale: 2)],
      labels: [Label(t('Appels', 'Calls'), 128, 74, HaloColor.green, 16, font: HaloFont.arcade)],
      top: 104,
      bottom: 214,
    );
  }

  String _duration(CallInfo c) {
    final s = DateTime.now().difference(c.answeredAt ?? c.time).inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PxCard(
          tint: Color(tint),
          child: Row(children: [
            PixelArtView(PxIcons.phone, scale: 3),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                  t('Quand on t’appelle, le nom s’affiche par-dessus le mode en cours (avec un souvenir de la Mémoire si la personne y est). Clic : répondre, appui long : refuser.',
                      'When someone calls, their name shows on top of the current mode (with a Memory note if you know them). Click: answer, long press: decline.'),
                  style: Px.body(14, color: Color(deep))),
            ),
          ]),
        ),
        PxCard(
          child: Column(children: [
            PxSwitch(
              label: t('Afficher les appels', 'Show calls'),
              help: t('Utilise l’accès aux notifications déjà accordé.', 'Uses the notification access already granted.'),
              value: enabled,
              onChanged: (v) {
                enabled = v;
                save();
                hub.refresh();
              },
            ),
            PxSwitch(
              label: t('Petite sonnerie dans les lunettes', 'Soft ring in the glasses'),
              help: t('Un bip léger toutes les 2-3 secondes tant que ça sonne.', 'A soft beep every 2-3 seconds while it rings.'),
              value: ring,
              onChanged: (v) {
                ring = v;
                save();
                hub.refresh();
              },
            ),
          ]),
        ),
        SectionTitle(t('Appels récents', 'Recent calls'), trailing: recent.isEmpty ? null : '${recent.length}'),
        if (recent.isEmpty) PxCard(child: Text(t('Rien depuis l’ouverture de l’app.', 'Nothing since the app was opened.'), style: Px.body(14, color: Px.sub))),
        for (final c in recent)
          PxCard(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Icon(c.answered ? Icons.call_received_rounded : Icons.call_missed_rounded, color: c.answered ? Color(deep) : const Color(0xFFB3261E)),
              const SizedBox(width: 10),
              Expanded(child: Text(c.name, style: Px.body(15, bold: true))),
              Text('${_hhmm(c.time)} · ${c.app}', style: Px.body(12, color: Px.sub)),
            ]),
          ),
      ]);
}
