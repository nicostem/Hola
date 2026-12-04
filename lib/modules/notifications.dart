import 'dart:async';
import 'dart:typed_data';

import 'package:brilliant_msg/brilliant_msg.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/quant.dart';
import '../render/screen.dart';
import '../ui/theme.dart';

const native = MethodChannel('fr.halonotifications/native');

class PhoneNotification {
  PhoneNotification(this.package, this.app, this.title, this.text, {this.icon, this.iconSize = 24});
  factory PhoneNotification.fromMap(Map m) => PhoneNotification(
        '${m['package'] ?? ''}',
        '${m['app'] ?? ''}',
        '${m['title'] ?? ''}',
        '${m['text'] ?? ''}',
        icon: m['icon'] is Uint8List ? m['icon'] as Uint8List : null,
        iconSize: (m['iconSize'] as int?) ?? 24,
      );
  final String package, app, title, text;
  final Uint8List? icon; // icône de l'app, RGBA
  final int iconSize;
  final DateTime time = DateTime.now();
  bool shown = false;

  bool get hasIcon => icon != null && icon!.length == iconSize * iconSize * 4;
  late final TxSprite? iconSprite = hasIcon ? rgbaToSprite(icon!, iconSize, iconSize) : null;

  /// Couleur dominante de l'icône, ramenée à une couleur vive des lunettes.
  late final int accent = _accent();

  int _accent() {
    if (!hasIcon) return HaloColor.yellow;
    final counts = <int, int>{};
    for (var i = 0; i < iconSize * iconSize; i++) {
      final r = icon![i * 4], g = icon![i * 4 + 1], b = icon![i * 4 + 2], a = icon![i * 4 + 3];
      if (a < 128) continue;
      final mx = [r, g, b].reduce((x, y) => x > y ? x : y), mn = [r, g, b].reduce((x, y) => x < y ? x : y);
      if (mx - mn < 50 || mx < 80) continue; // gris, blanc, noir : on cherche la couleur de la marque
      final k = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5);
      counts.update(k, (v) => v + 1, ifAbsent: () => 1);
    }
    if (counts.isEmpty) return HaloColor.white;
    final k = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    final r = ((k >> 6) & 7) * 36, g = ((k >> 3) & 7) * 36, b = (k & 7) * 36;
    const choices = [
      HaloColor.yellow, HaloColor.orange, HaloColor.red, HaloColor.pink, HaloColor.green,
      HaloColor.lightgreen, HaloColor.skyblue, HaloColor.seablue,
    ];
    var best = HaloColor.white, bestD = 1 << 30;
    for (final c in choices) {
      final p = HaloColor.rgb(c);
      final dr = r - ((p >> 16) & 0xFF), dg = g - ((p >> 8) & 0xFF), db = b - (p & 0xFF);
      final d = dr * dr + dg * dg + db * db;
      if (d < bestD) {
        bestD = d;
        best = c;
      }
    }
    return best;
  }
}

class AppInfo {
  AppInfo(this.package, this.label);
  final String package, label;
}

/// Notifications du téléphone dans les lunettes. Actif : elles s'affichent en
/// grand. Dans les autres modes : elles passent par-dessus quelques secondes.
class NotificationsModule extends HaloModule {
  @override
  String get id => 'notifs';
  @override
  String get title => t('Notifs', 'Notifs');
  @override
  String get subtitle => t('Messages, SMS, mails… dans les lunettes', 'Messages, texts, emails… in your glasses');
  @override
  String get tagline => t('Quoi de neuf ?', 'What’s new?');
  @override
  PixelArt get icon => PxIcons.bell;
  @override
  int get tint => 0xFFFFF1CF;
  @override
  int get deep => 0xFF7A5A16;
  @override
  int get haloColor => HaloColor.yellow;
  @override
  String get status {
    final recent = history.where((n) => DateTime.now().difference(n.time) < const Duration(hours: 12)).length;
    if (!access) return t('accès à autoriser', 'access needed');
    if (allowed.isEmpty) return t('choisis tes apps', 'pick your apps');
    return recent == 0 ? t('rien de neuf', 'nothing new') : t('$recent récentes', '$recent recent');
  }

  @override
  String get gestures =>
      t('Clic : effacer · Double clic ou tap : revoir la dernière', 'Click: clear · Double click or tap: show the last one again');

  Set<String> allowed = {};
  int seconds = 10;
  double textSize = 22;
  bool overlay = true; // par-dessus les autres modes
  bool ping = true; // petit bip très léger à l'arrivée
  bool access = false;
  final List<PhoneNotification> history = [];
  Timer? _clearTimer;
  Timer? _overlayTimer;

  PhoneNotification? get last => history.isEmpty ? null : history.first;

  @override
  Future<void> init() async {
    final p = hub.prefs;
    allowed = (p.getStringList('allowed') ?? []).toSet();
    seconds = p.getInt('seconds') ?? 10;
    textSize = p.getDouble('notifTextSize2') ?? 22;
    overlay = p.getBool('notifOverlay') ?? true;
    ping = p.getBool('notifPing') ?? true;
    await checkAccess();
  }

  Future<void> save() async {
    final p = hub.prefs;
    await p.setBool('notifPing', ping);
    await p.setStringList('allowed', allowed.toList());
    await p.setInt('seconds', seconds);
    await p.setDouble('notifTextSize2', textSize);
    await p.setBool('notifOverlay', overlay);
  }

  Future<void> checkAccess() async {
    try {
      access = await native.invokeMethod<bool>('accessGranted') ?? false;
      hub.refresh();
    } catch (_) {}
  }

  /// Toutes les notifications du téléphone passent par ici.
  void handle(PhoneNotification n) {
    if (!allowed.contains(n.package)) return;
    history.insert(0, n);
    if (!isActive) unread++;
    if (history.length > 50) history.removeLast();
    hub.refresh();
    if (!hub.running) return;
    if (hub.quiet && !isActive) return; // ne pas déranger : on garde, on montrera plus tard
    if (ping && !hub.quiet && (isActive || overlay)) unawaited(glasses.sound(sndBlip, level: 0.3, ms: 60, always: true));
    if (isActive) {
      unawaited(display(n));
    } else if (overlay) {
      unawaited(_showOver(n)); // par-dessus le mode en cours ou le menu
    }
  }

  // ------------------------------------------------------------ écrans des lunettes

  String ago(DateTime t0) {
    final m = DateTime.now().difference(t0).inMinutes;
    if (m < 1) return t('à l’instant', 'just now');
    if (m < 60) return t('il y a $m min', '$m min ago');
    return '${t0.hour.toString().padLeft(2, '0')}:${t0.minute.toString().padLeft(2, '0')}';
  }

  Future<void> display(PhoneNotification n, {bool asOverlay = false}) async {
    final body = n.text.isEmpty || n.text == n.title ? '' : n.text;
    final c = n.accent;
    await glasses.show(
      [
        if (n.title.isNotEmpty) Block(n.title, c, textSize * 0.82, bold: true, maxLines: 1),
        if (body.isNotEmpty) Block(body, HaloColor.white, textSize),
      ],
      arcs: haloRing(c, span: 96),
      pictures: [if (n.iconSprite != null) Picture(n.iconSprite!, 128 - n.iconSize, 18, scale: 2)],
      arts: [if (n.iconSprite == null) Art(PxIcons.bell, 112, 20, scale: 2)],
      labels: [Label('${n.app} · ${ago(n.time)}', 128, 214, HaloColor.grey, 13, maxWidth: 170)],
      top: 74,
      bottom: 210,
    );
    n.shown = true;
    hub.refresh();
    if (!asOverlay) _scheduleClear(seconds);
  }

  Future<void> _showOver(PhoneNotification n) async {
    final behind = hub.active;
    await display(n, asOverlay: true);
    _overlayTimer?.cancel();
    _overlayTimer = Timer(Duration(seconds: seconds), () {
      if (!hub.running) return;
      if (hub.active == behind) {
        if (behind == null) {
          unawaited(hub.backToMenu());
        } else {
          unawaited(behind.redraw());
        }
      }
    });
  }

  Future<void> idle() => glasses.show(
        [
          Block(
              last == null
                  ? t('Rien de neuf pour l’instant', 'Nothing new yet')
                  : t('Double clic : revoir la dernière', 'Double click: see the last one'),
              HaloColor.grey,
              18),
        ],
        arcs: haloRing(HaloColor.yellow),
        arts: [Art(Mascot.happy, 104, 58, scale: 3)],
        labels: [Label(t('Notifs', 'Notifs'), 128, 116, HaloColor.white, 22, font: HaloFont.arcade)],
        top: 160,
        bottom: 214,
      );

  void _scheduleClear(int s) {
    _clearTimer?.cancel();
    _clearTimer = Timer(Duration(seconds: s), () {
      if (isActive && hub.running) unawaited(idle());
    });
  }

  /// Notifications arrivées hors du mode Notifs (pastille de l'écran d'accueil).
  int unread = 0;

  @override
  Future<void> enter() async {
    unread = 0;
    final l = last;
    if (l != null && DateTime.now().difference(l.time) < const Duration(minutes: 2)) {
      await display(l);
    } else {
      await idle();
    }
  }

  @override
  Future<void> exit() async {
    _clearTimer?.cancel();
  }

  @override
  Future<void> redraw() => idle();

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
      case inDoubleTap:
        _clearTimer?.cancel();
        await idle();
      case inDouble:
      case inTap:
        final l = last;
        if (l != null) await display(l);
    }
  }

  Future<void> test() async {
    final n = PhoneNotification(
        'test',
        'Hola',
        t('Test réussi !', 'Test passed!'),
        t('Si tu lis ce message dans les lunettes, tout fonctionne. Accents : é è à ç ô.',
            'If you can read this in your glasses, everything works.'));
    history.insert(0, n);
    hub.refresh();
    if (hub.running) {
      if (isActive) {
        await display(n);
      } else {
        await _showOver(n);
      }
    }
  }

  // ------------------------------------------------------------ téléphone

  Future<void> chooseApps(BuildContext context) async {
    List<AppInfo> apps;
    try {
      final raw = await native.invokeListMethod<Map>('apps') ?? [];
      apps = raw.map((m) => AppInfo('${m['package']}', '${m['label']}')).toList();
    } catch (e) {
      hub.note('⚠️ Apps : $e');
      return;
    }
    if (!context.mounted) return;
    final chosen = {...allowed};
    var filter = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final visible = apps.where((a) => filter.isEmpty || a.label.toLowerCase().contains(filter.toLowerCase())).toList()
          ..sort((a, b) {
            final ca = chosen.contains(a.package) ? 0 : 1, cb = chosen.contains(b.package) ? 0 : 1;
            return ca != cb ? ca - cb : a.label.toLowerCase().compareTo(b.label.toLowerCase());
          });
        return AlertDialog(
          title: Text(t('Apps affichées (${chosen.length})', 'Apps shown (${chosen.length})'), style: Px.title(20)),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          content: SizedBox(
            width: double.maxFinite,
            height: 460,
            child: Column(children: [
              TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('Rechercher', 'Search')),
                onChanged: (v) => setD(() => filter = v),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  children: visible
                      .map((a) => CheckboxListTile(
                            dense: true,
                            title: Text(a.label, style: Px.body(15)),
                            value: chosen.contains(a.package),
                            onChanged: (v) => setD(() => v == true ? chosen.add(a.package) : chosen.remove(a.package)),
                          ))
                      .toList(),
                ),
              ),
            ]),
          ),
          actions: [
            PxButton(t('Annuler', 'Cancel'), small: true, filled: false, onPressed: () => Navigator.pop(ctx, false)),
            PxButton('OK', small: true, onPressed: () => Navigator.pop(ctx, true)),
          ],
        );
      }),
    );
    if (ok == true) {
      allowed = chosen;
      hub.refresh();
      await save();
    }
  }

  @override
  Widget buildPanel(BuildContext context) {
    final deepC = Color(deep);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!access)
        PxCard(
          bold: true,
          shadow: Px.gold,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('1. Autorise l’accès aux notifications', '1. Allow notification access'), style: Px.title(17)),
            const SizedBox(height: 6),
            Text(
                t('Active « Hola » dans la liste. Si Android parle de « paramètre restreint » : Infos de l’app > menu ⋮ > « Autoriser les paramètres restreints », puis recommence.',
                    'Turn on “Hola” in the list. If Android says “restricted setting”: App info > ⋮ menu > “Allow restricted settings”, then try again.'),
                style: Px.body(14, color: Px.sub)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              PxButton(t('Ouvrir le réglage', 'Open setting'), small: true, onPressed: () => native.invokeMethod('openAccessSettings')),
              PxButton(t('Infos de l’app', 'App info'), small: true, filled: false, onPressed: () => native.invokeMethod('openAppDetails')),
            ]),
          ]),
        ),
      PxCard(
        tint: Color(tint),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  allowed.isEmpty
                      ? t('Choisis les apps à afficher', 'Pick the apps to show')
                      : t('${allowed.length} app${allowed.length > 1 ? 's' : ''} affichée${allowed.length > 1 ? 's' : ''}',
                          '${allowed.length} app${allowed.length > 1 ? 's' : ''} shown'),
                  style: Px.title(17, color: deepC)),
              Text('WhatsApp, Messages, Gmail…', style: Px.body(13, color: deepC)),
            ]),
          ),
          PxButton(t('Choisir', 'Choose'), small: true, onPressed: () => chooseApps(context)),
        ]),
      ),
      PxButton(t('Envoyer une notification de test', 'Send a test notification'),
          icon: Icons.send_rounded, expand: true, onPressed: hub.running ? test : null),
      const SizedBox(height: 4),
      SectionTitle(t('Dernières notifications', 'Latest notifications')),
      if (history.isEmpty)
        PxCard(child: Text(t('Elles apparaîtront ici.', 'They will show up here.'), style: Px.body(14, color: Px.sub)))
      else
        ...history.take(12).map((n) => PxCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              margin: const EdgeInsets.only(bottom: 8),
              onTap: hub.running ? () => display(n) : null,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: Px.bg, borderRadius: BorderRadius.circular(14)),
                  alignment: Alignment.center,
                  child: n.hasIcon ? RgbaView(n.icon!, n.iconSize, n.iconSize, scale: 1.4) : PixelArtView(PxIcons.bell, scale: 2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                          child: Text(n.title.isEmpty ? n.app : n.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: Px.body(15, bold: true))),
                      Text(ago(n.time), style: Px.body(12, color: Px.faint)),
                    ]),
                    Text(n.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: Px.body(14, color: Px.sub)),
                    Text(n.app, style: Px.px(12, color: Px.faint)),
                  ]),
                ),
              ]),
            )),
      SectionTitle(t('Réglages', 'Settings')),
      PxCard(
        child: Column(children: [
          PxSlider(
            label: t('Durée d’affichage', 'Display time'),
            valueText: '$seconds s',
            value: seconds.toDouble(),
            min: 3,
            max: 30,
            divisions: 27,
            onChanged: (v) {
              seconds = v.round();
              hub.refresh();
            },
            onChangeEnd: (_) => save(),
          ),
          PxSlider(
            label: t('Taille du texte', 'Text size'),
            valueText: '${textSize.round()}',
            value: textSize,
            min: 16,
            max: 32,
            divisions: 8,
            onChanged: (v) {
              textSize = v;
              hub.refresh();
            },
            onChangeEnd: (_) => save(),
          ),
          PxSwitch(
            label: t('Petit bip à l’arrivée', 'Soft beep on arrival'),
            help: t('Un bip très léger et très court dans les lunettes.', 'A very soft, very short beep in the glasses.'),
            value: ping,
            onChanged: (v) {
              ping = v;
              hub.refresh();
              save();
              if (v) unawaited(glasses.sound(sndBlip, level: 0.3, ms: 60, always: true));
            },
          ),
          PxSwitch(
            label: t('Par-dessus les autres modes', 'On top of other modes'),
            help: t('Une notification s’affiche quelques secondes même pendant la traduction, le GPS…',
                'A notification shows for a few seconds even during translation, GPS…'),
            value: overlay,
            onChanged: (v) {
              overlay = v;
              hub.refresh();
              save();
            },
          ),
        ]),
      ),
    ]);
  }
}
