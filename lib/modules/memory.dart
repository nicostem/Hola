import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../engines/asr.dart';
import '../engines/memory_store.dart';
import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

/// Visage vu mais pas encore nommé : reste en mémoire vive seulement
/// (vignette comprise) jusqu'à ce que tu le nommes ou l'ignores.
class UnknownFace {
  UnknownFace(this.embedding, this.thumb);
  final Float32List embedding;
  final Uint8List thumb;
  final DateTime time = DateTime.now();
  String suggested = ''; // nom entendu ou visage ressemblant
  final List<Fact> facts = []; // ce qui a été dit sur cette personne en attendant
}

/// Mémoire : reconnaît les gens (empreinte du visage, jamais de photo) et retient
/// les infos claires de ce qui se dit (jamais de son ni de transcription).
/// Tout est chiffré sur le téléphone.
class MemoryModule extends HaloModule {
  @override
  String get id => 'memory';
  @override
  String get title => t('Mémoire', 'Memory');
  @override
  String get subtitle => t('Se souvenir des gens et de ce qui s’est dit', 'Remembers people and what was said');
  @override
  String get tagline => t('Je me souviens…', 'I remember…');
  @override
  PixelArt get icon => PxIcons.brain;
  @override
  int get tint => 0xFFFFE9D6;
  @override
  int get deep => 0xFF8A4A12;
  @override
  int get haloColor => HaloColor.orange;
  @override
  String get status => t('${store.people.length} pers. · ${_kept.length} souvenirs', '${store.people.length} people · ${_kept.length} memories');
  @override
  bool get usesCamera => true;
  @override
  String get gestures => t('Clic : qui est-ce ? · Appui long : poser une question · Double clic : pause / reprise',
      'Click: who is this? · Long press: ask a question · Double click: pause / resume');

  final store = MemoryStore();
  List<Fact> get _kept => store.facts.where((f) => !f.pending).toList();

  // réglages
  bool autoListen = true;
  bool strict = true;
  int micGain = 8;

  // état
  bool listening = false;
  bool asking = false;
  int busy = 0;
  Person? present;
  UnknownFace? presentUnknown;
  DateTime _presentAt = DateTime(2000);
  final List<UnknownFace> unknown = [];
  final List<(DateTime, String)> _lines = []; // conversation en cours (mémoire vive seulement)
  Timer? _flushTimer;
  final _queue = Queue<Float32List>();
  bool _processing = false;
  (String, String)? lastAnswer;
  String lastNote = '';

  // photo en cours
  bool _shooting = false;
  final _chunks = BytesBuilder(copy: false);
  Timer? _shotTimeout;

  // navigation du panneau
  Person? openPerson;
  final askCtrl = TextEditingController();

  @override
  Future<void> init() async {
    final p = hub.prefs;
    autoListen = p.getBool('memAutoListen') ?? true;
    evening = p.getBool('memEvening') ?? true;
    strict = p.getBool('memStrict') ?? true;
    micGain = p.getInt('memMicGain') ?? 8;
    await store.load();
  }

  Future<void> save() async {
    final p = hub.prefs;
    await p.setBool('memAutoListen', autoListen);
    await p.setBool('memEvening', evening);
    await p.setBool('memStrict', strict);
    await p.setInt('memMicGain', micGain);
  }

  double get _sameFace => strict ? 0.68 : 0.62;

  // ------------------------------------------------------------ cycle de vie

  @override
  Future<void> enter() async {
    final v = hub.voice;
    v.listener = onUtterance;
    v.detector.configure(minSilence: 0.8, maxSpeech: 20);
    if (!v.asrReady) {
      await _message(t('Préparation', 'Getting ready'), v.setup.isEmpty ? t('un instant…', 'one moment…') : v.setup);
      try {
        await v.prepareAsr();
      } catch (e) {
        if (isActive) await _message(t('Oups', 'Oops'), '$e');
        return;
      }
      if (!isActive) return;
    }
    unawaited(v.prepareNano());
    await _setListening(autoListen);
    await idle();
  }

  @override
  Future<void> exit() async {
    _shotTimeout?.cancel();
    _shooting = false;
    asking = false;
    hub.voice.listener = null;
    hub.voice.detector.reset();
    await glasses.listen(false);
    await glasses.status(stNone);
    listening = false;
    unawaited(_flush());
  }

  @override
  Future<void> redraw() => idle();

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        await identify();
      case inLong:
        await startQuestion();
      case inDouble:
        await _setListening(!listening);
        await idle();
      case inTap:
      case inDoubleTap:
        await idle();
    }
  }

  @override
  void onMicState(int st) => hub.refresh();

  Future<void> _setListening(bool on) async {
    listening = on;
    hub.voice.detector.reset();
    hub.voice.detector.enabled = on || asking;
    await glasses.listen(on || asking, gain: micGain);
    await _status();
    if (!on) unawaited(_flush());
    hub.refresh();
  }

  Future<void> _status() async {
    if (!isActive) return;
    await glasses.status(busy > 0 ? stThink : (listening || asking ? stListen : stPause));
  }

  Future<void> _think(int d) async {
    busy = math.max(0, busy + d);
    await _status();
    hub.refresh();
  }

  void _note(String s) {
    lastNote = s;
    hub.note(s);
  }

  // ------------------------------------------------------------ écrans des lunettes

  Future<void> _message(String title, String text) => glasses.show(
        [Block(text, HaloColor.grey, 16, maxLines: 4)],
        arcs: haloRing(HaloColor.orange),
        arts: [Art(Mascot.listening, 104, 44, scale: 3)],
        labels: [Label(title, 128, 102, HaloColor.orange, 20, font: HaloFont.arcade)],
        top: 140,
        bottom: 222,
      );

  Future<void> idle() {
    final n = store.people.length;
    return glasses.show(
      [
        Block(listening ? t('j’écoute · clic : qui est-ce ?', 'listening · click: who is this?') : t('en pause · double clic : reprendre', 'paused · double click: resume'),
            HaloColor.grey, 15, maxLines: 2),
        Block(t('$n personne${n > 1 ? 's' : ''} · ${_kept.length} souvenirs', '$n ${n == 1 ? 'person' : 'people'} · ${_kept.length} memories'),
            HaloColor.orange, 13),
      ],
      arcs: haloRing(HaloColor.orange),
      arts: [Art(PxIcons.brain, 96, 40, scale: 4)],
      labels: [Label(t('Mémoire', 'Memory'), 128, 116, HaloColor.white, 22, font: HaloFont.arcade)],
      top: 150,
      bottom: 222,
    );
  }

  Future<void> showPerson(Person p, {String? hint}) {
    final last = store.factsOf(p.id).where((f) => !f.pending).take(2).toList();
    return glasses.show(
      [
        if (last.isEmpty) Block(t('rien de retenu pour l’instant', 'nothing remembered yet'), HaloColor.grey, 15),
        for (final f in last) Block(f.text, HaloColor.white, 16, maxLines: 3),
        if (hint != null) Block(hint, HaloColor.grey, 13),
      ],
      arcs: haloRing(HaloColor.orange, span: 80),
      arts: [Art(PxIcons.me, 120, 30, scale: 1)],
      labels: [Label(p.name, 128, 50, HaloColor.orange, 24, font: HaloFont.arcade, maxWidth: 200)],
      top: 90,
      bottom: 228,
    );
  }

  Future<void> showUnknown(UnknownFace u) => glasses.show(
        [
          Block(u.suggested.isEmpty ? t('Je ne connais pas cette personne', 'I don’t know this person') : t('C’est peut-être ${u.suggested} ?', 'Could be ${u.suggested}?'),
              HaloColor.white, 18, maxLines: 3),
          Block(t('nomme-la sur le téléphone', 'name them on the phone'), HaloColor.grey, 14),
        ],
        arcs: haloRing(HaloColor.grey),
        arts: [Art(Mascot.frown, 112, 52, scale: 2)],
        top: 100,
        bottom: 214,
      );

  Future<void> showAnswer(String q, String a) => glasses.show(
        [
          Block(q, HaloColor.grey, 13, maxLines: 2),
          Block(a, HaloColor.white, 17, maxLines: 6),
        ],
        arcs: haloRing(HaloColor.orange, at: 180, span: 70),
        arts: [Art(PxIcons.brain, 120, 26, scale: 1)],
        top: 50,
        bottom: 228,
      );

  // ------------------------------------------------------------ visages

  Future<void> identify() async {
    if (_shooting || !hub.running) return;
    _shooting = true;
    _chunks.clear();
    unawaited(glasses.sound(sndBlip));
    unawaited(_message(t('Qui est-ce ?', 'Who is this?'), t('je regarde…', 'looking…')));
    await glasses.photo(quality: 3);
    _shotTimeout?.cancel();
    _shotTimeout = Timer(const Duration(seconds: 25), () {
      if (!_shooting) return;
      _shooting = false;
      _note(t('⚠️ Mémoire : pas de photo reçue', '⚠️ Memory: no photo received'));
      if (isActive) unawaited(idle());
    });
  }

  @override
  void onData(List<int> data) {
    if (data.isEmpty || !_shooting) return;
    if (data[0] == msgPhotoChunk) {
      _chunks.add(data.sublist(1));
    } else if (data[0] == msgPhotoEnd) {
      _chunks.add(data.sublist(1));
      _shotTimeout?.cancel();
      unawaited(_onPhoto(_chunks.takeBytes()));
    }
  }

  Future<void> _onPhoto(Uint8List jpeg) async {
    await _think(1);
    try {
      final r = await native.invokeMapMethod<String, dynamic>('faceEmbed', {'jpeg': jpeg});
      // la photo n'est gardée nulle part : seule l'empreinte compte
      if (r == null || (r['count'] as int? ?? 0) == 0) {
        await _message(t('Personne', 'Nobody'), t('pas de visage dans le champ', 'no face in view'));
        return;
      }
      final eye = (r['eyeDist'] as num?)?.toDouble() ?? 0;
      final yaw = ((r['yaw'] as num?)?.toDouble() ?? 0).abs();
      if (eye < 14) {
        await _message(t('Trop loin', 'Too far'), t('approche-toi un peu', 'get a bit closer'));
        return;
      }
      if (yaw > 40) {
        await _message(t('De profil', 'Side view'), t('il faut voir le visage de face', 'I need to see the face from the front'));
        return;
      }
      await onFace(Float32List.fromList((r['embedding'] as List).cast<double>()), r['thumb'] as Uint8List);
    } catch (e) {
      _note('⚠️ ${t('Visage', 'Face')} : $e');
      if (isActive) unawaited(idle());
    } finally {
      _shooting = false;
      await _think(-1);
    }
  }

  /// Un visage vient d'être vu : on le reconnaît, ou il attend d'être nommé.
  Future<void> onFace(Float32List e, Uint8List thumb) async {
    final m = store.matchFace(e);
    if (m != null && m.score >= _sameFace) {
      final gap = DateTime.now().difference(m.person.lastSeen).inDays;
      final p = m.person
        ..lastSeen = DateTime.now()
        ..seen += 1;
      store.learnFace(p, e);
      store.changed();
      present = p;
      presentUnknown = null;
      _presentAt = DateTime.now();
      _note('🙂 ${p.name} (${(m.score * 100).round()} %)');
      unawaited(glasses.sound(sndPickup));
      String? hint;
      if (gap >= 45) {
        hint = gap >= 60 ? t('pas vu depuis ${gap ~/ 30} mois', 'not seen for ${gap ~/ 30} months') : t('pas vu depuis $gap jours', 'not seen for $gap days');
      }
      if (isActive) await showPerson(p, hint: hint);
      hub.refresh();
      return;
    }
    // déjà vu tout à l'heure sans nom ?
    UnknownFace? u;
    for (final x in unknown) {
      if (cosine(x.embedding, e) >= _sameFace) u = x;
    }
    if (u == null) {
      u = UnknownFace(e, thumb);
      if (m != null && m.score >= 0.5) u.suggested = m.person.name;
      unknown.insert(0, u);
      if (unknown.length > 12) unknown.removeLast();
    }
    present = null;
    presentUnknown = u;
    _presentAt = DateTime.now();
    _note(t('👤 Visage inconnu : à nommer sur le téléphone', '👤 Unknown face: name it on the phone'));
    if (isActive) await showUnknown(u);
    hub.refresh();
  }

  /// Donne un nom à un visage inconnu (nouvelle personne, ou personne déjà connue).
  void nameFace(UnknownFace u, String name, {Person? existing}) {
    final p = existing ?? store.byName(name) ?? store.addPerson(name);
    if (p.faces.isEmpty) {
      p.faces.add(u.embedding);
    } else {
      store.learnFace(p, u.embedding);
    }
    p.lastSeen = DateTime.now();
    for (final f in u.facts) {
      f.people = [p.id];
      store.addFact(f);
    }
    if (presentUnknown == u) {
      presentUnknown = null;
      present = p;
    }
    unknown.remove(u);
    store.changed();
    hub.refresh();
    if (isActive) unawaited(showPerson(p));
  }

  // ------------------------------------------------------------ conversation

  @override
  void onUtterance(Float32List audio) {
    while (_queue.length >= 3) {
      _queue.removeFirst();
    }
    _queue.add(audio);
    if (!_processing) _drain();
  }

  Future<void> _drain() async {
    _processing = true;
    while (_queue.isNotEmpty) {
      final a = _queue.removeFirst();
      try {
        await _process(a);
      } catch (e) {
        hub.note('⚠️ $e');
      }
    }
    _processing = false;
  }

  Future<void> _process(Float32List audio) async {
    final asr = hub.voice.asr;
    if (asr == null) return;
    await _think(1);
    String text;
    try {
      text = hub.voice.fix((await asr.transcribe(audio).timeout(const Duration(seconds: 30))).text.trim());
    } finally {
      await _think(-1);
    }
    // le son est déjà oublié ; le texte ne vit qu'en mémoire vive
    if (text.isEmpty || looksLikeHallucination(text)) return;
    if (asking) {
      asking = false;
      if (!listening) await _setListening(false);
      await answer(text);
      return;
    }
    _lines.add((DateTime.now(), text));
    _flushTimer?.cancel();
    if (_lines.length >= 10) {
      unawaited(_flush());
    } else {
      _flushTimer = Timer(const Duration(seconds: 40), _flush);
    }
  }

  /// Tire les infos claires de la conversation, puis l'oublie.
  Future<void> _flush() async {
    _flushTimer?.cancel();
    if (_lines.isEmpty) return;
    final lines = List.of(_lines);
    _lines.clear();
    final words = lines.fold<int>(0, (n, l) => n + l.$2.split(' ').length);
    if (words < 8) return;
    final v = hub.voice;
    if (!v.nanoReady) {
      _note(t('· Mémoire : IA du téléphone pas prête, rien retenu', '· Memory: phone AI not ready, nothing kept'));
      return;
    }
    await _think(1);
    try {
      final kept = await extract(lines);
      if (kept > 0) {
        _note(t('🧠 $kept souvenir${kept > 1 ? 's' : ''} retenu${kept > 1 ? 's' : ''}', '🧠 $kept memor${kept > 1 ? 'ies' : 'y'} kept'));
        if (isActive && listening) unawaited(glasses.sound(sndPickup));
      }
    } catch (e) {
      _note('⚠️ ${t('Mémoire', 'Memory')} : $e');
    } finally {
      await _think(-1);
      hub.refresh();
    }
  }

  bool get _presentNow => DateTime.now().difference(_presentAt) < const Duration(minutes: 15);

  Future<int> extract(List<(DateTime, String)> lines) async {
    final nano = hub.voice.nano;
    final talk = lines.map((l) => '- ${l.$2}').join('\n');
    final who = _presentNow ? (present?.name ?? (presentUnknown != null ? t('une personne inconnue', 'an unknown person') : '')) : '';
    final known = store.people.values.map((p) => p.name).take(40).join(', ');
    final lang = I18n.en ? 'English' : 'French';
    final prompt = 'You help someone remember the people they meet. Below is an automatic transcript of a conversation; '
        'it may contain recognition errors.\n'
        '${known.isEmpty ? '' : 'People already known: $known.\n'}'
        '${who.isEmpty ? '' : 'Person in front of the user: $who.\n'}'
        'CONVERSATION:\n$talk\n\n'
        'Extract ONLY durable, clear facts worth remembering: who someone is, their job, family, plans, dates, decisions, '
        'promises, tastes. Ignore small talk, greetings, incomplete or unclear sentences, and anything you are not sure about. '
        'Write in $lang. One line per fact, exactly in this format:\n'
        'FACT: <short self-contained sentence including the person\'s first name> | WHO: <first name, or ME, or ?> | SURE: <1-5>\n'
        'If someone introduces themselves, add a line: NAME: <first name last name>\n'
        'If nothing is clear, answer: NOTHING';
    final raw = await nano.generate(prompt, temperature: 0.1, maxTokens: 300).timeout(const Duration(seconds: 40));
    var kept = 0;
    final day = lines.first.$1;
    for (final line in raw.split('\n')) {
      final l = line.trim();
      final name = RegExp(r'^NAME\s*:\s*(.+)$', caseSensitive: false).firstMatch(l);
      if (name != null) {
        final n = name.group(1)!.trim();
        final pu = presentUnknown;
        if (_presentNow && pu != null && store.byName(n) == null && n.length > 1) pu.suggested = n;
        continue;
      }
      final m = RegExp(r'FACT\s*:\s*(.+?)\s*\|\s*WHO\s*:\s*(.+?)\s*\|\s*SURE\s*:\s*(\d)', caseSensitive: false).firstMatch(l);
      if (m == null) continue;
      final text = m.group(1)!.trim().replaceAll(RegExp(r'^["«“]+|["»”]+$'), '');
      final whoName = m.group(2)!.trim();
      final sure = int.tryParse(m.group(3)!) ?? 0;
      if (text.length < 8 || sure < (strict ? 4 : 3)) continue;
      // deuxième avis : l'info est-elle vraiment dite, claire et cohérente ?
      if (!await _confirmed(talk, text)) {
        hub.note('· ${t('écarté (pas clair)', 'dropped (unclear)')} : $text');
        continue;
      }
      final f = Fact(text, date: day);
      final upper = whoName.toUpperCase();
      if (upper == 'ME' || upper == 'MOI') {
        f.people = ['me'];
      } else {
        final p = store.byName(whoName) ?? (_presentNow && (whoName == '?' || whoName.isEmpty) ? present : null);
        if (p != null) {
          f.people = [p.id];
        } else if (_presentNow && presentUnknown != null && (whoName == '?' || presentUnknown!.suggested.toLowerCase() == whoName.toLowerCase())) {
          presentUnknown!.facts.add(f); // gardé en attendant que la personne soit nommée
          kept++;
          continue;
        } else {
          f.pending = true; // personne inconnue : à confirmer sur le téléphone
        }
      }
      if (_contradicts(f)) {
        f.pending = true; // contredit un souvenir : on demande
      }
      if (store.addFact(f) != null) kept++;
    }
    return kept;
  }

  Future<bool> _confirmed(String talk, String fact) async {
    final r = await hub.voice.nano
        .generate(
            'CONVERSATION (automatic transcript):\n$talk\n\nCLAIM: $fact\n\n'
            'Is this claim stated clearly in the conversation, not guessed, not contradictory, and does it make sense? '
            'Answer only YES or NO.',
            temperature: 0,
            maxTokens: 5)
        .timeout(const Duration(seconds: 20));
    return r.trim().toUpperCase().startsWith('YES') || r.trim().toUpperCase().startsWith('OUI');
  }

  /// Contradiction simple : même personne, mêmes mots-clés, mais nombre ou négation différents.
  bool _contradicts(Fact f) {
    if (f.people.isEmpty) return false;
    final nums = RegExp(r'\d+').allMatches(f.text).map((m) => m.group(0)).toSet();
    if (nums.isEmpty) return false;
    for (final o in store.factsOf(f.people.first).take(50)) {
      final on = RegExp(r'\d+').allMatches(o.text).map((m) => m.group(0)).toSet();
      final a = f.text.toLowerCase().replaceAll(RegExp(r'\d+'), '#');
      final b = o.text.toLowerCase().replaceAll(RegExp(r'\d+'), '#');
      if (a == b && on.isNotEmpty && on.difference(nums).isNotEmpty) return true;
    }
    return false;
  }

  // ------------------------------------------------------------ résumé du jour

  bool evening = true; // résumé automatique le soir
  String lastSummary = '';
  String _summaryDay = '';

  /// Résumé de ce qui a été retenu un jour donné.
  Future<String> daySummary([DateTime? day]) async {
    day ??= DateTime.now();
    final k = dayKey(day);
    final facts = store.facts.where((f) => !f.pending && dayKey(f.date) == k).toList();
    if (facts.isEmpty) return t('Rien de retenu ce jour-là.', 'Nothing remembered that day.');
    final list = facts.map((f) => '- ${store.describe(f, withDate: false)}').join('\n');
    if (!hub.voice.nanoReady) return facts.map((f) => store.describe(f, withDate: false)).join('\n');
    try {
      return (await hub.voice.nano
              .generate(
                  'Here is what the user learned today about the people they met:\n$list\n\n'
                  'Write a warm 2-3 sentence summary of the day in ${I18n.en ? 'English' : 'French'}, using only these facts.',
                  temperature: 0.3,
                  maxTokens: 160)
              .timeout(const Duration(seconds: 30)))
          .trim();
    } catch (_) {
      return facts.map((f) => store.describe(f, withDate: false)).join('\n');
    }
  }

  /// Appelé chaque minute : le résumé du soir, une fois par jour, vers 20 h.
  Future<void> eveningCheck() async {
    final now = DateTime.now();
    final k = dayKey(now);
    if (!evening || now.hour < 20 || _summaryDay == k || !hub.running) return;
    if (store.facts.where((f) => !f.pending && dayKey(f.date) == k).length < 2) return;
    _summaryDay = k;
    lastSummary = await daySummary(now);
    hub.note('🧠 ${t('Résumé du jour', 'Daily summary')} : $lastSummary');
    hub.refresh();
    unawaited(glasses.sound(sndPickup, level: 0.4, always: true));
    await glasses.show([Block(lastSummary, HaloColor.white, 15, maxLines: 8)],
        arcs: haloRing(HaloColor.orange, span: 120),
        labels: [Label(t('Ta journée', 'Your day'), 128, 30, HaloColor.orange, 13, font: HaloFont.arcade)],
        top: 50,
        bottom: 226);
    Timer(const Duration(seconds: 20), () {
      if (hub.running) unawaited(hub.redrawCurrent());
    });
  }

  // ------------------------------------------------------------ questions

  Future<void> startQuestion() async {
    asking = true;
    hub.voice.detector.reset();
    hub.voice.detector.enabled = true;
    await glasses.listen(true, gain: micGain);
    await _status();
    unawaited(glasses.sound(sndBlip));
    await _message(t('Je t’écoute', 'I’m listening'), t('pose ta question', 'ask your question'));
    hub.refresh();
  }

  Future<String> answer(String q) async {
    await _think(1);
    try {
      final rel = store.relevant(q);
      String a;
      if (rel.isEmpty) {
        a = t('Je n’ai rien retenu là-dessus.', 'I don’t remember anything about that.');
      } else if (!hub.voice.nanoReady) {
        a = rel.take(3).map((f) => store.describe(f)).join('\n');
      } else {
        final mem = rel.map((f) => '- ${store.describe(f)}').join('\n');
        final now = DateTime.now();
        a = (await hub.voice.nano
                .generate(
                    'You are the user\'s memory. Today is ${now.day}/${now.month}/${now.year}. Memories (date, people, fact):\n$mem\n\n'
                    'QUESTION: $q\n\nAnswer in ${I18n.en ? 'English' : 'French'} in one or two short sentences, using ONLY these memories. '
                    'If the answer is not in them, say you don\'t know.',
                    temperature: 0.1,
                    maxTokens: 120)
                .timeout(const Duration(seconds: 30)))
            .trim();
      }
      lastAnswer = (q, a);
      _note('❓ $q → $a');
      if (isActive && hub.running) await showAnswer(q, a);
      return a;
    } catch (e) {
      _note('⚠️ $e');
      return '';
    } finally {
      await _think(-1);
    }
  }

  // ------------------------------------------------------------ téléphone

  String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _ago(DateTime d) {
    final days = DateTime.now().difference(d).inDays;
    if (days <= 0) return t('aujourd’hui', 'today');
    if (days == 1) return t('hier', 'yesterday');
    if (days < 31) return t('il y a $days j', '$days d ago');
    return _date(d);
  }

  Future<String?> _ask(BuildContext context, String title, {String initial = '', String hint = '', bool multi = false, bool password = false}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: Px.title(18)),
        content: TextField(
          controller: c,
          autofocus: true,
          obscureText: password,
          minLines: multi ? 2 : 1,
          maxLines: multi ? 5 : 1,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<bool> _confirm(BuildContext context, String title, String text, String ok) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title, style: Px.title(18)),
          content: Text(text, style: Px.body(14)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('Annuler', 'Cancel'))),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB3261E)),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(ok)),
          ],
        ),
      ) ??
      false;

  void _snack(BuildContext context, String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _nameDialog(BuildContext context, UnknownFace u) async {
    final name = await _ask(context, t('Qui est-ce ?', 'Who is this?'), initial: u.suggested, hint: t('Prénom Nom', 'First Last'));
    if (name == null || name.isEmpty) return;
    nameFace(u, name);
  }

  Future<void> _editFact(BuildContext context, Fact f) async {
    final text = await _ask(context, t('Modifier le souvenir', 'Edit memory'), initial: f.text, multi: true);
    if (text == null) return;
    if (text.isEmpty) {
      store.forgetFact(f);
    } else {
      f
        ..text = text
        ..edited = DateTime.now()
        ..pending = false;
      store.changed();
    }
    hub.refresh();
  }

  Future<void> _addFact(BuildContext context, Person? p) async {
    final text = await _ask(context, p == null ? t('Nouveau souvenir', 'New memory') : t('Ajouter sur ${p.name}', 'Add about ${p.name}'),
        multi: true, hint: t('ex. Travaille chez Arcelor, 2 enfants', 'e.g. Works at Arcelor, 2 kids'));
    if (text == null || text.isEmpty) return;
    store.facts.add(Fact(text, people: p == null ? ['me'] : [p.id], source: 'manual'));
    store.changed();
    hub.refresh();
  }

  Future<void> _export(BuildContext context) async {
    final pw = await _ask(context, t('Mot de passe de la sauvegarde', 'Backup password'),
        password: true, hint: t('au moins 6 caractères', 'at least 6 characters'));
    if (pw == null || !context.mounted) return;
    if (pw.length < 6) return _snack(context, t('Mot de passe trop court', 'Password too short'));
    final again = await _ask(context, t('Encore une fois', 'Once more'), password: true);
    if (again == null || !context.mounted) return;
    if (again != pw) return _snack(context, t('Les mots de passe ne correspondent pas', 'Passwords don’t match'));
    try {
      final where = await store.export(pw);
      if (context.mounted) _snack(context, t('Sauvegarde : $where', 'Backup: $where'));
    } catch (e) {
      if (context.mounted) _snack(context, '⚠️ $e');
    }
  }

  Future<void> _import(BuildContext context) async {
    try {
      final file = await store.pickFile();
      if (file == null || !context.mounted) return;
      final pw = await _ask(context, t('Mot de passe de la sauvegarde', 'Backup password'), password: true);
      if (pw == null || !context.mounted) return;
      final replace = store.people.isNotEmpty || store.facts.isNotEmpty
          ? await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(t('Importer la mémoire', 'Import memory'), style: Px.title(18)),
                content: Text(
                    t('Ajouter la sauvegarde à la mémoire actuelle, ou remplacer la mémoire actuelle ?',
                        'Add the backup to the current memory, or replace the current memory?'),
                    style: Px.body(14)),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('Remplacer', 'Replace'))),
                  FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('Ajouter', 'Merge'))),
                ],
              ),
            )
          : true;
      if (replace == null) return;
      final r = await store.import(file, pw, replace: replace);
      hub.refresh();
      if (!context.mounted) return;
      _snack(
          context,
          r == null
              ? t('Mot de passe incorrect', 'Wrong password')
              : t('Importé : ${r.people} personnes, ${r.facts} souvenirs', 'Imported: ${r.people} people, ${r.facts} memories'));
    } catch (e) {
      if (context.mounted) _snack(context, '⚠️ $e');
    }
  }

  Widget _avatar(String letter, {double size = 44}) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: Color(tint), borderRadius: BorderRadius.circular(size / 3), border: Border.all(color: Color(deep), width: 1.5)),
        child: Text(letter, style: Px.title(size * 0.45, color: Color(deep))),
      );

  Widget _factTile(BuildContext context, Fact f, {bool showWho = false}) {
    final who = f.people.map((id) => id == 'me' ? t('moi', 'me') : (store.people[id]?.name ?? '')).where((x) => x.isNotEmpty).join(', ');
    return PxCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      margin: const EdgeInsets.only(bottom: 8),
      tint: f.pending ? const Color(0xFFFFF1CF) : null,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.text, style: Px.body(15)),
            const SizedBox(height: 4),
            Text(
                [
                  _date(f.date),
                  if (showWho && who.isNotEmpty) who,
                  if (f.source == 'manual') t('ajouté', 'added'),
                  if (f.edited != null) t('modifié', 'edited'),
                  if (f.pending) t('à confirmer', 'to confirm'),
                ].join(' · '),
                style: Px.px(11, color: Px.sub)),
          ]),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_rounded, color: Px.sub),
          onSelected: (a) async {
            switch (a) {
              case 'ok':
                f.pending = false;
                store.changed();
                hub.refresh();
              case 'edit':
                await _editFact(context, f);
              case 'who':
                final n = await _ask(context, t('C’est à propos de qui ?', 'Who is it about?'), hint: t('Prénom', 'First name'));
                if (n == null || n.isEmpty) return;
                final p = store.byName(n) ?? store.addPerson(n);
                f
                  ..people = [p.id]
                  ..pending = false;
                store.changed();
                hub.refresh();
              case 'forget':
                store.forgetFact(f);
                hub.refresh();
            }
          },
          itemBuilder: (_) => [
            if (f.pending) PopupMenuItem(value: 'ok', child: Text(t('Garder', 'Keep'))),
            PopupMenuItem(value: 'edit', child: Text(t('Modifier / compléter', 'Edit / complete'))),
            PopupMenuItem(value: 'who', child: Text(t('Changer la personne', 'Change person'))),
            PopupMenuItem(value: 'forget', child: Text(t('Oublier', 'Forget'))),
          ],
        ),
      ]),
    );
  }

  @override
  Widget buildPanel(BuildContext context) {
    final p = openPerson;
    if (p != null && store.people.containsKey(p.id)) return _personPage(context, p);
    openPerson = null;
    final v = hub.voice;
    final running = isActive && hub.running;
    final pending = store.pending;
    final recent = _kept.reversed.take(12).toList();
    Future<void> ask() async {
      final q = askCtrl.text.trim();
      if (q.isEmpty) return;
      FocusManager.instance.primaryFocus?.unfocus();
      await answer(q);
      hub.refresh();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Px.dark, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            PixelArtView(PxIcons.brain, scale: 2.5),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                    !running
                        ? t('Lance la Mémoire sur les lunettes', 'Start Memory on the glasses')
                        : busy > 0
                            ? t('Je réfléchis…', 'Thinking…')
                            : (listening ? t('J’écoute et je retiens', 'Listening and remembering') : 'Pause'),
                    style: Px.title(16, color: Px.onDark)),
                Text(
                    t('${store.people.length} personnes · ${_kept.length} souvenirs · ${(store.bytesOnDisk / 1024).toStringAsFixed(0)} Ko chiffrés',
                        '${store.people.length} people · ${_kept.length} memories · ${(store.bytesOnDisk / 1024).toStringAsFixed(0)} KB encrypted'),
                    style: Px.body(12, color: Px.onDarkSub)),
              ]),
            ),
          ]),
          if (!v.nanoReady) ...[
            const SizedBox(height: 8),
            Text(t('L’IA du téléphone (Gemini Nano) n’est pas prête : rien ne sera retenu des conversations.',
                    'The phone AI (Gemini Nano) isn’t ready: nothing will be kept from conversations.'),
                style: Px.body(12, color: Px.gold)),
          ],
          if (store.error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('⚠️ ${store.error}', style: Px.body(12, color: Px.gold)),
          ],
          if (lastNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(lastNote, style: Px.body(12, color: Px.onDarkSub), maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
          if (running) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              PxButton(listening ? 'Pause' : t('Écouter', 'Listen'), small: true, color: Px.onDark, onPressed: () async {
                await _setListening(!listening);
                await idle();
              }),
              PxButton(t('Qui est-ce ?', 'Who is this?'), small: true, color: Px.gold, onPressed: _shooting ? null : identify),
            ]),
          ],
        ]),
      ),
      PxCard(
        tint: Color(tint),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Demander à ma mémoire', 'Ask my memory'), style: Px.title(16, color: Color(deep))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: askCtrl,
                style: Px.body(15),
                decoration: InputDecoration(hintText: t('« Qu’a dit Paul le 12 mars ? »', '“What did Paul say on March 12?”')),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => ask(),
              ),
            ),
            const SizedBox(width: 8),
            PxButton('OK', small: true, onPressed: busy > 0 ? null : ask),
          ]),
          if (lastAnswer != null) ...[
            const SizedBox(height: 10),
            Text(lastAnswer!.$1, style: Px.body(13, color: Px.sub)),
            const SizedBox(height: 2),
            Text(lastAnswer!.$2, style: Px.body(15, bold: true)),
          ],
        ]),
      ),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(t('Résumé du jour', 'Daily summary'), style: Px.title(15))),
            TextButton(
                onPressed: busy > 0
                    ? null
                    : () async {
                        lastSummary = t('Je résume…', 'Summarising…');
                        hub.refresh();
                        lastSummary = await daySummary();
                        hub.refresh();
                      },
                child: Text(t('Résumer aujourd’hui', 'Summarise today'))),
          ]),
          if (lastSummary.isNotEmpty) Text(lastSummary, style: Px.body(14)),
        ]),
      ),
      if (unknown.isNotEmpty) ...[
        SectionTitle(t('Visages à nommer', 'Faces to name'), trailing: '${unknown.length}'),
        for (final u in unknown)
          PxCard(
            tint: const Color(0xFFFFF1CF),
            child: Row(children: [
              ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(u.thumb, width: 56, height: 56, gaplessPlayback: true)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(u.suggested.isEmpty ? t('Visage inconnu', 'Unknown face') : t('${u.suggested} ?', '${u.suggested}?'), style: Px.title(15)),
                  Text(
                      '${_ago(u.time)}${u.facts.isEmpty ? '' : t(' · ${u.facts.length} info(s) en attente', ' · ${u.facts.length} pending fact(s)')}\n${t('Vignette gardée seulement le temps de la nommer.', 'Thumbnail kept only until named.')}',
                      style: Px.body(12, color: Px.sub)),
                ]),
              ),
              Column(children: [
                if (u.suggested.isNotEmpty)
                  PxButton(t('Oui', 'Yes'), small: true, onPressed: () => nameFace(u, u.suggested))
                else
                  PxButton(t('Nommer', 'Name'), small: true, onPressed: () => _nameDialog(context, u)),
                TextButton(
                    onPressed: () {
                      if (u.suggested.isNotEmpty) {
                        _nameDialog(context, u);
                      } else {
                        unknown.remove(u);
                        if (presentUnknown == u) presentUnknown = null;
                        hub.refresh();
                      }
                    },
                    child: Text(u.suggested.isNotEmpty ? t('Autre nom', 'Other name') : t('Ignorer', 'Ignore'), style: Px.body(12, color: Px.sub))),
              ]),
            ]),
          ),
      ],
      if (pending.isNotEmpty) ...[
        SectionTitle(t('À confirmer', 'To confirm'), trailing: '${pending.length}'),
        for (final f in pending.reversed.take(10)) _factTile(context, f, showWho: true),
      ],
      SectionTitle(t('Les gens', 'People'), trailing: '${store.people.length}'),
      if (store.people.isEmpty)
        PxCard(
            child: Text(
                t('Personne pour l’instant. Clic sur les lunettes face à quelqu’un : « qui est-ce ? », puis nomme-le ici.',
                    'Nobody yet. Click on the glasses facing someone (“who is this?”), then name them here.'),
                style: Px.body(14, color: Px.sub))),
      for (final person in store.peopleSorted)
        PxCard(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 8),
          onTap: () {
            openPerson = person;
            hub.refresh();
          },
          child: Row(children: [
            _avatar(person.initial),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(person.name, style: Px.title(16)),
                Text(
                    t('${store.factsOf(person.id).length} souvenir${store.factsOf(person.id).length > 1 ? 's' : ''} · vu ${_ago(person.lastSeen)}',
                        '${store.factsOf(person.id).length} memor${store.factsOf(person.id).length == 1 ? 'y' : 'ies'} · seen ${_ago(person.lastSeen)}'),
                    style: Px.body(12, color: Px.sub)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: Px.sub),
          ]),
        ),
      Row(children: [
        Expanded(child: SectionTitle(t('Derniers souvenirs', 'Latest memories'))),
        TextButton.icon(onPressed: () => _addFact(context, null), icon: const Icon(Icons.add_rounded), label: Text(t('Ajouter', 'Add'))),
      ]),
      if (recent.isEmpty) PxCard(child: Text(t('Rien pour l’instant.', 'Nothing yet.'), style: Px.body(14, color: Px.sub))),
      for (final f in recent) _factTile(context, f, showWho: true),
      SectionTitle(t('Sauvegarde', 'Backup')),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              t('Pour changer de téléphone : exporte la mémoire (fichier chiffré avec ton mot de passe, dans Téléchargements › Hola), puis importe-la sur le nouveau.',
                  'To switch phones: export your memory (a file encrypted with your password, in Downloads › Hola), then import it on the new one.'),
              style: Px.body(13, color: Px.sub)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            PxButton(t('Exporter', 'Export'), small: true, icon: Icons.upload_rounded, onPressed: () => _export(context)),
            PxButton(t('Importer', 'Import'), small: true, filled: false, icon: Icons.download_rounded, onPressed: () => _import(context)),
          ]),
          const SizedBox(height: 6),
          Text(t('Sans ce mot de passe, le fichier est illisible : ne l’oublie pas.', 'Without the password the file can’t be read: don’t lose it.'),
              style: Px.body(12, color: Px.faint)),
        ]),
      ),
      SectionTitle(t('Réglages', 'Settings')),
      PxCard(
        child: Column(children: [
          PxSwitch(
            label: t('Écouter dès l’ouverture', 'Listen when opened'),
            help: t('Sinon, double clic sur les lunettes pour commencer.', 'Otherwise double click on the glasses to start.'),
            value: autoListen,
            onChanged: (x) {
              autoListen = x;
              save();
              hub.refresh();
            },
          ),
          PxSwitch(
            label: t('Résumé du soir', 'Evening summary'),
            help: t('Vers 20 h, un petit résumé de ta journée dans les lunettes.', 'Around 8 pm, a short summary of your day in the glasses.'),
            value: evening,
            onChanged: (x) {
              evening = x;
              save();
              hub.refresh();
            },
          ),
          PxSwitch(
            label: t('Très exigeant', 'Very strict'),
            help: t('Ne garde que les infos très claires, et reconnaît les visages avec plus de prudence.',
                'Keeps only very clear facts, and is more careful recognising faces.'),
            value: strict,
            onChanged: (x) {
              strict = x;
              save();
              hub.refresh();
            },
          ),
          PxSlider(
              label: t('Gain du micro des lunettes', 'Glasses mic gain'),
              valueText: '$micGain',
              value: micGain.toDouble(),
              min: 0,
              max: 10,
              divisions: 10,
              onChanged: (x) {
                micGain = x.round();
                hub.refresh();
              },
              onChangeEnd: (_) => save()),
        ]),
      ),
      Text(
          t('Ni photo, ni son, ni transcription ne sont gardés : seulement l’empreinte des visages (des nombres) et des phrases courtes, chiffrées sur ce téléphone.',
              'No photo, sound or transcript is kept: only face fingerprints (numbers) and short sentences, encrypted on this phone.'),
          style: Px.body(12, color: Px.faint)),
    ]);
  }

  Widget _personPage(BuildContext context, Person p) {
    final facts = store.factsOf(p.id);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () {
            openPerson = null;
            hub.refresh();
          },
          icon: const Icon(Icons.arrow_back_rounded),
          label: Text(t('Les gens', 'People')),
        ),
      ),
      PxCard(
        tint: Color(tint),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _avatar(p.initial, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: Px.title(22, color: Color(deep))),
                Text(
                    t('rencontré le ${_date(p.created)} · vu ${p.seen} fois · ${p.faces.length} angle${p.faces.length > 1 ? 's' : ''} du visage',
                        'met on ${_date(p.created)} · seen ${p.seen} times · ${p.faces.length} face angle${p.faces.length > 1 ? 's' : ''}'),
                    style: Px.body(12, color: Color(deep))),
              ]),
            ),
            IconButton(
              icon: Icon(Icons.edit_rounded, color: Color(deep)),
              onPressed: () async {
                final n = await _ask(context, t('Nom', 'Name'), initial: p.name);
                if (n == null || n.isEmpty) return;
                p.name = n;
                store.changed();
                hub.refresh();
              },
            ),
          ]),
          if (p.note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(p.note, style: Px.body(14)),
          ],
          const SizedBox(height: 6),
          TextButton(
            onPressed: () async {
              final n = await _ask(context, t('Note sur ${p.name}', 'Note about ${p.name}'), initial: p.note, multi: true);
              if (n == null) return;
              p.note = n;
              store.changed();
              hub.refresh();
            },
            child: Text(p.note.isEmpty ? t('Ajouter une note', 'Add a note') : t('Modifier la note', 'Edit note')),
          ),
        ]),
      ),
      Row(children: [
        Expanded(child: SectionTitle(t('Souvenirs', 'Memories'), trailing: '${facts.length}')),
        TextButton.icon(onPressed: () => _addFact(context, p), icon: const Icon(Icons.add_rounded), label: Text(t('Ajouter', 'Add'))),
      ]),
      if (facts.isEmpty) PxCard(child: Text(t('Rien de retenu pour l’instant.', 'Nothing remembered yet.'), style: Px.body(14, color: Px.sub))),
      for (final f in facts) _factTile(context, f),
      const SizedBox(height: 12),
      PxButton(t('Oublier ${p.name}', 'Forget ${p.name}'), filled: false, color: const Color(0xFFB3261E), icon: Icons.delete_outline_rounded, onPressed: () async {
        final ok = await _confirm(
            context,
            t('Oublier ${p.name} ?', 'Forget ${p.name}?'),
            t('Son visage et tous les souvenirs qui ne concernent que cette personne seront effacés. C’est définitif.',
                'Their face and every memory only about them will be erased. This can’t be undone.'),
            t('Oublier', 'Forget'));
        if (!ok) return;
        store.forgetPerson(p);
        if (present == p) present = null;
        openPerson = null;
        hub.refresh();
      }),
    ]);
  }
}
