import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

const _native = MethodChannel('fr.halonotifications/native');

String _id() {
  final r = math.Random.secure();
  return List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join();
}

String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Une personne connue : un nom, des notes et des empreintes de visage
/// (jamais de photo).
class Person {
  Person(this.name, {String? id, this.note = '', DateTime? created, DateTime? lastSeen, List<Float32List>? faces, this.seen = 0})
      : id = id ?? _id(),
        created = created ?? DateTime.now(),
        lastSeen = lastSeen ?? DateTime.now(),
        faces = faces ?? [];

  final String id;
  String name;
  String note;
  final DateTime created;
  DateTime lastSeen;
  int seen;
  final List<Float32List> faces; // empreintes (max 6)

  String get initial => name.isEmpty ? '?' : name.characters.first.toUpperCase();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'note': note,
        'created': created.toIso8601String(),
        'lastSeen': lastSeen.toIso8601String(),
        'seen': seen,
        'faces': [for (final f in faces) base64Encode(f.buffer.asUint8List(f.offsetInBytes, f.lengthInBytes))],
      };

  static Person fromJson(Map<String, dynamic> j) => Person(
        j['name'] as String? ?? '?',
        id: j['id'] as String?,
        note: j['note'] as String? ?? '',
        created: DateTime.tryParse(j['created'] as String? ?? ''),
        lastSeen: DateTime.tryParse(j['lastSeen'] as String? ?? ''),
        seen: j['seen'] as int? ?? 0,
        faces: [
          for (final s in (j['faces'] as List? ?? const []))
            Float32List.view(Uint8List.fromList(base64Decode(s as String)).buffer),
        ],
      );
}

/// Un souvenir : un fait court, daté, lié à des personnes.
class Fact {
  Fact(this.text, {String? id, DateTime? date, List<String>? people, this.source = 'conv', this.pending = false, DateTime? edited})
      : id = id ?? _id(),
        date = date ?? DateTime.now(),
        people = people ?? [],
        edited = edited;

  final String id;
  String text;
  DateTime date;
  List<String> people; // ids ; 'me' = moi
  String source; // conv (entendu), face (vu), manual (ajouté), import
  bool pending; // à confirmer
  DateTime? edited;

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'date': date.toIso8601String(),
        'people': people,
        'source': source,
        if (pending) 'pending': true,
        if (edited != null) 'edited': edited!.toIso8601String(),
      };

  static Fact fromJson(Map<String, dynamic> j) => Fact(
        j['text'] as String? ?? '',
        id: j['id'] as String?,
        date: DateTime.tryParse(j['date'] as String? ?? ''),
        people: [for (final p in (j['people'] as List? ?? const [])) p as String],
        source: j['source'] as String? ?? 'conv',
        pending: j['pending'] as bool? ?? false,
        edited: DateTime.tryParse(j['edited'] as String? ?? ''),
      );
}

/// La mémoire, chiffrée sur le téléphone (clé du Keystore Android).
class MemoryStore {
  final Map<String, Person> people = {};
  final List<Fact> facts = [];
  int bytesOnDisk = 0;
  bool loaded = false;
  String error = '';
  Timer? _saveTimer;

  /// Pour les tests : pas de canal natif.
  static bool persist = true;

  Future<void> load() async {
    if (!persist) {
      loaded = true;
      return;
    }
    try {
      final data = await _native.invokeMethod<Uint8List>('memLoad');
      if (data != null) _fromBytes(data, replace: true);
      loaded = true;
    } catch (e) {
      error = '$e';
      loaded = true; // on continue avec une mémoire vide (sans écraser le fichier)
      _readOnly = true;
    }
  }

  bool _readOnly = false;

  Uint8List toBytes() => Uint8List.fromList(utf8.encode(jsonEncode({
        'v': 1,
        'people': [for (final p in people.values) p.toJson()],
        'facts': [for (final f in facts) f.toJson()],
      })));

  /// Fusionne (ou remplace) depuis des données déchiffrées.
  ({int people, int facts}) _fromBytes(Uint8List data, {required bool replace}) {
    final j = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
    if (replace) {
      people.clear();
      facts.clear();
    }
    var np = 0, nf = 0;
    for (final pj in (j['people'] as List? ?? const [])) {
      final p = Person.fromJson(pj as Map<String, dynamic>);
      if (!people.containsKey(p.id)) np++;
      people[p.id] = p;
    }
    final have = {for (final f in facts) f.id};
    for (final fj in (j['facts'] as List? ?? const [])) {
      final f = Fact.fromJson(fj as Map<String, dynamic>);
      if (have.contains(f.id)) continue;
      facts.add(f);
      nf++;
    }
    facts.sort((a, b) => a.date.compareTo(b.date));
    return (people: np, facts: nf);
  }

  void changed() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), save);
  }

  Future<void> save() async {
    _saveTimer?.cancel();
    if (!persist || _readOnly) return;
    try {
      bytesOnDisk = await _native.invokeMethod<int>('memSave', {'data': toBytes()}) ?? bytesOnDisk;
      error = '';
    } catch (e) {
      error = '$e';
    }
  }

  // ------------------------------------------------------------ export / import

  Future<String?> export(String password) async {
    await save();
    return _native.invokeMethod<String>('memExport', {'data': toBytes(), 'password': password});
  }

  Future<Uint8List?> pickFile() => _native.invokeMethod<Uint8List>('memPickFile');

  /// Importe un fichier d'export. Renvoie null si le mot de passe est faux.
  Future<({int people, int facts})?> import(Uint8List file, String password, {required bool replace}) async {
    final plain = await _native.invokeMethod<Uint8List>('memUnlock', {'data': file, 'password': password});
    if (plain == null) return null;
    final r = _fromBytes(plain, replace: replace);
    _readOnly = false;
    await save();
    return r;
  }

  // ------------------------------------------------------------ personnes et faits

  List<Person> get peopleSorted => people.values.toList()..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));

  List<Fact> factsOf(String personId) => facts.where((f) => f.people.contains(personId)).toList().reversed.toList();

  List<Fact> get pending => facts.where((f) => f.pending).toList();

  Person? byName(String name) {
    final n = _norm(name);
    if (n.isEmpty) return null;
    for (final p in people.values) {
      if (_norm(p.name) == n) return p;
    }
    for (final p in people.values) {
      final first = _norm(p.name).split(' ').first;
      if (first == n || first == n.split(' ').first) return p;
    }
    return null;
  }

  Person addPerson(String name, {Float32List? face}) {
    final p = Person(name.trim());
    if (face != null) p.faces.add(face);
    people[p.id] = p;
    changed();
    return p;
  }

  void forgetPerson(Person p) {
    people.remove(p.id);
    facts.removeWhere((f) => f.people.length == 1 && f.people.first == p.id);
    for (final f in facts) {
      f.people.remove(p.id);
    }
    changed();
  }

  void forgetFact(Fact f) {
    facts.remove(f);
    changed();
  }

  /// Ajoute un fait s'il n'existe pas déjà (même sens, mots très proches).
  Fact? addFact(Fact f) {
    final words = _words(f.text);
    for (final o in facts.reversed.take(400)) {
      if (o.people.join() != f.people.join()) continue;
      if (_jaccard(words, _words(o.text)) > 0.7) return null;
    }
    facts.add(f);
    changed();
    return f;
  }

  /// Personne dont le visage ressemble le plus (similarité cosinus).
  ({Person person, double score})? matchFace(Float32List e) {
    Person? best;
    var bestScore = -1.0;
    for (final p in people.values) {
      for (final f in p.faces) {
        final s = cosine(e, f);
        if (s > bestScore) {
          bestScore = s;
          best = p;
        }
      }
    }
    return best == null ? null : (person: best, score: bestScore);
  }

  /// Retient un nouvel angle du visage (pour mieux reconnaître la personne).
  void learnFace(Person p, Float32List e) {
    final closest = p.faces.isEmpty ? 0.0 : p.faces.map((f) => cosine(e, f)).reduce(math.max);
    if (closest > 0.9) return; // déjà connu sous cet angle
    p.faces.add(e);
    if (p.faces.length > 6) p.faces.removeAt(1); // on garde la première
    changed();
  }

  /// Souvenirs utiles pour répondre à une question (personne, date, mots).
  List<Fact> relevant(String question, {DateTime? now}) {
    now ??= DateTime.now();
    final q = _norm(question);
    final qWords = _words(question);
    final day = parseDay(question, now);
    final named = [for (final p in people.values) if (p.name.isNotEmpty && q.contains(_norm(p.name).split(' ').first)) p.id];
    final scored = <(double, Fact)>[];
    for (final f in facts) {
      if (f.pending) continue;
      var s = 0.0;
      if (day != null && dayKey(f.date) == dayKey(day)) s += 5;
      if (named.any(f.people.contains)) s += 3;
      final w = _words(f.text);
      s += 2 * w.intersection(qWords).length;
      if (s > 0) scored.add((s + f.date.millisecondsSinceEpoch / 1e14, f));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final x in scored.take(30)) x.$2];
  }

  String describe(Fact f, {bool withDate = true}) {
    final who = [for (final id in f.people) id == 'me' ? 'moi' : (people[id]?.name ?? '?')].join(', ');
    final d = f.date;
    final date = '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    return '${withDate ? '[$date] ' : ''}${who.isEmpty ? '' : '($who) '}${f.text}';
  }
}

double cosine(Float32List a, Float32List b) {
  var s = 0.0;
  final n = math.min(a.length, b.length);
  for (var i = 0; i < n; i++) {
    s += a[i] * b[i];
  }
  return s;
}

String _norm(String s) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().characters) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().trim();
}

const _stop = {
  'le', 'la', 'les', 'un', 'une', 'des', 'de', 'du', 'et', 'a', 'au', 'aux', 'en', 'est', 'il', 'elle', 'on', 'que', 'qui', 'quoi',
  'pour', 'par', 'sur', 'dans', 'avec', 'ce', 'cette', 'ces', 'son', 'sa', 'ses', 'ne', 'pas', 'se', 'je', 'tu', 'nous', 'vous',
  'ils', 'elles', 'the', 'an', 'of', 'to', 'in', 'is', 'and', 'he', 'she', 'it', 'we', 'you', 'they', 'what', 'who', 'did', 'was',
  'quand', 'when', 'dit', 'said', 'avons', 'ont', 'ai', 'as', 'moi', 'me', 'my', 'mon', 'ma', 'mes',
};

Set<String> _words(String s) =>
    _norm(s).split(RegExp(r"[^a-z0-9]+")).where((w) => w.length > 1 && !_stop.contains(w)).toSet();

double _jaccard(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  return a.intersection(b).length / a.union(b).length;
}

const _months = {
  'janvier': 1, 'fevrier': 2, 'mars': 3, 'avril': 4, 'mai': 5, 'juin': 6, 'juillet': 7, 'aout': 8, 'septembre': 9,
  'octobre': 10, 'novembre': 11, 'decembre': 12, 'january': 1, 'february': 2, 'march': 3, 'april': 4, 'may': 5, 'june': 6,
  'july': 7, 'august': 8, 'september': 9, 'october': 10, 'november': 11, 'december': 12,
};
const _weekdays = {
  'lundi': 1, 'mardi': 2, 'mercredi': 3, 'jeudi': 4, 'vendredi': 5, 'samedi': 6, 'dimanche': 7,
  'monday': 1, 'tuesday': 2, 'wednesday': 3, 'thursday': 4, 'friday': 5, 'saturday': 6, 'sunday': 7,
};

/// Reconnaît une date dans une question : « hier », « lundi », « le 12 mars », « 12/03 ».
DateTime? parseDay(String text, DateTime now) {
  final q = _norm(text);
  final today = DateTime(now.year, now.month, now.day);
  if (q.contains('avant-hier') || q.contains('avant hier')) return today.subtract(const Duration(days: 2));
  if (q.contains('hier') || q.contains('yesterday')) return today.subtract(const Duration(days: 1));
  if (q.contains("aujourd") || q.contains('today')) return today;
  var m = RegExp(r'\b(\d{1,2})[/.](\d{1,2})(?:[/.](\d{2,4}))?\b').firstMatch(q);
  if (m != null) {
    final d = int.parse(m.group(1)!), mo = int.parse(m.group(2)!);
    var y = m.group(3) == null ? now.year : int.parse(m.group(3)!);
    if (y < 100) y += 2000;
    final r = DateTime(y, mo, d);
    return m.group(3) == null && r.isAfter(today) ? DateTime(y - 1, mo, d) : r;
  }
  for (final e in _months.entries) {
    m = RegExp('\\b(\\d{1,2})(?:er)? ${e.key}\\b(?: (\\d{4}))?').firstMatch(q) ??
        RegExp('\\b${e.key} (\\d{1,2})(?:st|nd|rd|th)?\\b(?:,? (\\d{4}))?').firstMatch(q);
    if (m != null) {
      final d = int.parse(m.group(1)!);
      final y = m.group(2) == null ? now.year : int.parse(m.group(2)!);
      final r = DateTime(y, e.value, d);
      return m.group(2) == null && r.isAfter(today) ? DateTime(y - 1, e.value, d) : r;
    }
  }
  for (final e in _weekdays.entries) {
    if (RegExp('\\b${e.key}\\b').hasMatch(q)) {
      var back = (today.weekday - e.value) % 7;
      if (back == 0) back = 7;
      return today.subtract(Duration(days: back));
    }
  }
  return null;
}
