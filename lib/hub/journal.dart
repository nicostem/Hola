import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Un moment de la journée (traduction, verdict, photo, trajet…).
class JournalEntry {
  JournalEntry(this.kind, this.title, {this.detail = '', this.badge = '', this.score, DateTime? time})
      : time = time ?? DateTime.now();
  factory JournalEntry.fromJson(Map m) => JournalEntry(
        '${m['k']}',
        '${m['t']}',
        detail: '${m['d'] ?? ''}',
        badge: '${m['b'] ?? ''}',
        score: m['s'] as int?,
        time: DateTime.fromMillisecondsSinceEpoch(m['at'] as int),
      );

  /// tr = traduction, bs = verdict du Bullshit-o-mètre, photo, nav = arrivée GPS
  final String kind;
  final String title, detail, badge;
  final int? score;
  final DateTime time;

  Map toJson() => {'k': kind, 't': title, 'd': detail, 'b': badge, if (score != null) 's': score, 'at': time.millisecondsSinceEpoch};
}

/// Journal des derniers jours, gardé sur le téléphone uniquement.
class Journal {
  Journal(this._prefs) {
    try {
      final raw = _prefs.getString('journal');
      if (raw != null) entries.addAll((jsonDecode(raw) as List).map((e) => JournalEntry.fromJson(e as Map)));
      final w = _prefs.getString('wear');
      if (w != null) (jsonDecode(w) as Map).forEach((k, v) => wear['$k'] = (v as num).toInt());
    } catch (_) {}
  }

  final SharedPreferences _prefs;
  final List<JournalEntry> entries = [];

  /// Minutes avec les lunettes connectées, par jour (« 2026-12-04 »).
  final Map<String, int> wear = {};

  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void add(JournalEntry e) {
    entries.insert(0, e);
    if (entries.length > 200) entries.removeRange(200, entries.length);
    _save();
  }

  List<JournalEntry> get today {
    final k = dayKey(DateTime.now());
    return entries.where((e) => dayKey(e.time) == k).toList();
  }

  int countToday(String kind, {bool Function(JournalEntry)? where}) =>
      today.where((e) => e.kind == kind && (where == null || where(e))).length;

  void addWearMinute() {
    final k = dayKey(DateTime.now());
    wear[k] = (wear[k] ?? 0) + 1;
    if (wear.length > 21) {
      final keys = wear.keys.toList()..sort();
      for (final old in keys.take(wear.length - 21)) {
        wear.remove(old);
      }
    }
    _prefs.setString('wear', jsonEncode(wear));
  }

  /// Minutes portées pour les 7 derniers jours (le plus ancien d'abord).
  List<(DateTime, int)> week() {
    final now = DateTime.now();
    return [
      for (var i = 6; i >= 0; i--)
        () {
          final d = DateTime(now.year, now.month, now.day).subtract(Duration(days: i));
          return (d, wear[dayKey(d)] ?? 0);
        }(),
    ];
  }

  void _save() => _prefs.setString('journal', jsonEncode(entries.map((e) => e.toJson()).toList()));
}
