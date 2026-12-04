import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

class CalEvent {
  CalEvent(this.title, this.begin, this.end, this.location, this.allDay);
  final String title, location;
  final DateTime begin, end;
  final bool allDay;
  String get key => '$title|${begin.millisecondsSinceEpoch}';

  static CalEvent fromMap(Map m) => CalEvent(
        (m['title'] as String? ?? '').trim(),
        DateTime.fromMillisecondsSinceEpoch(m['begin'] as int),
        DateTime.fromMillisecondsSinceEpoch(m['end'] as int),
        (m['location'] as String? ?? '').trim(),
        m['allDay'] == true,
      );
}

/// Prochain rendez-vous de l'agenda du téléphone, avec un rappel avant.
class AgendaModule extends HaloModule {
  @override
  String get id => 'agenda';
  @override
  String get title => t('Agenda', 'Agenda');
  @override
  String get subtitle => t('Ton prochain rendez-vous, et un rappel avant', 'Your next appointment, with a reminder');
  @override
  String get tagline => t('Pas en retard !', 'Right on time!');
  @override
  PixelArt get icon => PxIcons.calendar;
  @override
  int get tint => 0xFFFFE3E0;
  @override
  int get deep => 0xFF9B2C2C;
  @override
  int get haloColor => HaloColor.red;
  @override
  String get status {
    if (!allowed) return t('accès à autoriser', 'needs access');
    final n = next;
    return n == null ? t('rien de prévu', 'nothing planned') : '${_hhmm(n.begin)} · ${n.title}';
  }

  @override
  String get gestures => t('Clic : rendez-vous suivant · Double clic : le prochain · Appui long : actualiser',
      'Click: next appointment · Double click: back to the first · Long press: refresh');

  bool allowed = false;
  int remindMin = 10; // 0 = pas de rappel
  List<CalEvent> events = [];
  int shown = 0;
  final Set<String> _reminded = {};
  String error = '';

  CalEvent? get next {
    final now = DateTime.now();
    for (final e in events) {
      if (!e.allDay && e.end.isAfter(now)) return e;
    }
    return events.isEmpty ? null : events.first;
  }

  List<CalEvent> get upcoming {
    final now = DateTime.now();
    return events.where((e) => e.end.isAfter(now)).toList();
  }

  @override
  Future<void> init() async {
    remindMin = hub.prefs.getInt('agendaRemind') ?? 10;
    try {
      allowed = await native.invokeMethod<bool>('hasPermission', {'name': 'calendar'}) ?? false;
    } catch (_) {}
    await refreshEvents();
  }

  /// Appelé chaque minute par l'app : actualise et lance les rappels.
  Future<void> tick() async {
    await refreshEvents();
    _checkReminders();
  }

  Future<void> refreshEvents() async {
    if (!allowed) return;
    try {
      final l = await native.invokeListMethod<Map>('nextEvents', {'hours': 48}) ?? [];
      events = [for (final m in l) CalEvent.fromMap(m)];
      error = '';
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
      if (e.code == 'perm') allowed = false;
    } catch (e) {
      error = '$e';
    }
    hub.refresh();
    if (isActive && hub.running) unawaited(redraw());
  }

  Future<void> askAccess() async {
    await native.invokeMethod('askPermission', {'name': 'calendar'});
    for (var i = 0; i < 20 && !allowed; i++) {
      await Future.delayed(const Duration(milliseconds: 700));
      allowed = await native.invokeMethod<bool>('hasPermission', {'name': 'calendar'}) ?? false;
    }
    await refreshEvents();
  }

  void _checkReminders() {
    if (remindMin <= 0 || !hub.running) return;
    final now = DateTime.now();
    for (final e in events) {
      if (e.allDay || _reminded.contains(e.key)) continue;
      final m = e.begin.difference(now).inSeconds / 60;
      if (m <= remindMin && m > -1) {
        _reminded.add(e.key);
        unawaited(_remind(e));
        break;
      }
    }
  }

  Future<void> _remind(CalEvent e) async {
    hub.note('📅 ${e.title} · ${_hhmm(e.begin)}');
    unawaited(glasses.sound(sndPickup, level: 0.5, always: true));
    await _drawEvent(e, reminder: true);
    if (!isActive) {
      Timer(const Duration(seconds: 12), () {
        if (hub.running && !isActive) unawaited(hub.redrawCurrent());
      });
    }
  }

  String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _when(CalEvent e) {
    final now = DateTime.now();
    if (e.allDay) return t('toute la journée', 'all day');
    if (e.begin.isBefore(now)) return t('en cours, fin à ${_hhmm(e.end)}', 'now, until ${_hhmm(e.end)}');
    final m = e.begin.difference(now).inMinutes;
    if (m < 1) return t('maintenant', 'now');
    if (m < 60) return t('dans $m min', 'in $m min');
    final h = m ~/ 60;
    final day = DateTime(e.begin.year, e.begin.month, e.begin.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    if (day == 1) return t('demain', 'tomorrow');
    if (day > 1) return t('dans $day jours', 'in $day days');
    return t('dans $h h ${(m % 60).toString().padLeft(2, '0')}', 'in ${h}h ${(m % 60).toString().padLeft(2, '0')}');
  }

  Future<void> _drawEvent(CalEvent e, {bool reminder = false}) => glasses.show(
        [
          Block(e.title, HaloColor.white, e.title.length > 30 ? 18 : 22, bold: true, maxLines: 3),
          if (e.location.isNotEmpty) Block(e.location, HaloColor.grey, 14, maxLines: 2),
          Block(_when(e), reminder ? HaloColor.yellow : HaloColor.red, 15),
        ],
        arcs: haloRing(HaloColor.red, span: reminder ? 140 : 56),
        arts: [Art(PxIcons.calendar, 64, 26, scale: 2)],
        labels: [Label(e.allDay ? '—' : _hhmm(e.begin), 148, 34, HaloColor.white, 24, font: HaloFont.arcade)],
        shapes: reminder ? sparkles(0, color: HaloColor.yellow) : const [],
        top: 78,
        bottom: 224,
      );

  @override
  Future<void> enter() async {
    shown = 0;
    await refreshEvents();
    await redraw();
  }

  @override
  Future<void> redraw() {
    if (!allowed) {
      return glasses.show(
        [Block(t('Autorise l’agenda sur le téléphone', 'Allow calendar access on the phone'), HaloColor.grey, 17, maxLines: 3)],
        arcs: haloRing(HaloColor.red),
        arts: [Art(PxIcons.calendar, 96, 40, scale: 4)],
        top: 120,
        bottom: 210,
      );
    }
    final list = upcoming;
    if (list.isEmpty) {
      return glasses.show(
        [Block(t('Rien de prévu d’ici demain', 'Nothing planned until tomorrow'), HaloColor.grey, 17, maxLines: 2)],
        arcs: haloRing(HaloColor.red),
        arts: [Art(Mascot.sleeping, 104, 54, scale: 3)],
        top: 130,
        bottom: 210,
      );
    }
    shown = shown.clamp(0, list.length - 1);
    return _drawEvent(list[shown]);
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        shown = upcoming.isEmpty ? 0 : (shown + 1) % upcoming.length;
        await redraw();
      case inDouble:
        shown = 0;
        await redraw();
      case inLong:
        await refreshEvents();
        await redraw();
      case inTap:
      case inDoubleTap:
        await redraw();
    }
  }

  @override
  Widget buildPanel(BuildContext context) {
    final list = upcoming;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!allowed)
        PxCard(
          tint: Color(tint),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('Hola a besoin de lire ton agenda (rien ne quitte le téléphone).', 'Hola needs to read your calendar (nothing leaves the phone).'),
                style: Px.body(14, color: Color(deep))),
            const SizedBox(height: 10),
            PxButton(t('Autoriser l’agenda', 'Allow calendar'), small: true, onPressed: askAccess),
          ]),
        ),
      if (error.isNotEmpty) Text('⚠️ $error', style: Px.body(12, color: Px.sub)),
      Row(children: [
        Expanded(child: SectionTitle(t('À venir', 'Upcoming'), trailing: '${list.length}')),
        IconButton(onPressed: refreshEvents, icon: const Icon(Icons.refresh_rounded, color: Px.sub)),
      ]),
      if (allowed && list.isEmpty) PxCard(child: Text(t('Rien de prévu dans les 48 h.', 'Nothing in the next 48 h.'), style: Px.body(14, color: Px.sub))),
      for (final e in list.take(15))
        PxCard(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 8),
          tint: e == next ? Color(tint) : null,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 56, child: Text(e.allDay ? t('jour', 'day') : _hhmm(e.begin), style: Px.title(16, color: Color(deep)))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.title, style: Px.body(15, bold: true)),
                Text([_when(e), if (e.location.isNotEmpty) e.location].join(' · '), style: Px.body(12, color: Px.sub)),
              ]),
            ),
          ]),
        ),
      SectionTitle(t('Rappel', 'Reminder')),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Le rendez-vous s’affiche par-dessus le mode en cours, avec un petit son.', 'The appointment pops up over the current mode with a soft sound.'),
              style: Px.body(13, color: Px.sub)),
          const SizedBox(height: 8),
          PxChoice<int>(
            options: [(0, t('Aucun', 'None')), (5, '5 min'), (10, '10 min'), (15, '15 min'), (30, '30 min')],
            value: remindMin,
            onChanged: (v) {
              remindMin = v;
              hub.prefs.setInt('agendaRemind', v);
              hub.refresh();
            },
          ),
        ]),
      ),
    ]);
  }
}
