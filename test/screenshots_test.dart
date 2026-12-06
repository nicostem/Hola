// Captures d'écran de Hola, avec le vrai code de l'app :
//  - l'app du téléphone, chaque mode (fichiers test/goldens/phone_*.png) ;
//  - tous les écrans envoyés aux lunettes, enregistrés tels quels
//    (build/halo_screens/*.bin), puis rejoués dans l'émulateur Halo officiel
//    avec l'app Lua des lunettes (tools/render_halo_screens.py).
//
// Lancer : flutter test test/screenshots_test.dart --update-goldens

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_halo/engines/memory_store.dart';
import 'package:hello_halo/engines/phrases.dart';
import 'package:hello_halo/engines/topics.dart';
import 'package:hello_halo/modules/compass.dart';
import 'package:hello_halo/modules/cards.dart';
import 'package:hello_halo/modules/find.dart';
import 'package:hello_halo/modules/scanner.dart';
import 'package:hello_halo/modules/weather.dart';
import 'package:hello_halo/engines/verdict.dart';
import 'package:hello_halo/hub/glasses.dart';
import 'package:hello_halo/hub/journal.dart';
import 'package:hello_halo/main.dart';
import 'package:hello_halo/modules/navigation.dart';
import 'package:hello_halo/modules/notifications.dart';
import 'package:hello_halo/modules/photo.dart';
import 'package:hello_halo/modules/translate.dart';
import 'package:hello_halo/render/pixel.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_brilliant_app/simple_brilliant_app.dart';

Future<void> _loadFonts() async {
  for (final (family, path) in [
    ('Pixel', 'assets/fonts/PixelifySans.ttf'),
    ('Arcade', 'assets/fonts/PressStart2P-Regular.ttf'),
  ]) {
    await (FontLoader(family)..addFont(rootBundle.load(path))).load();
  }
  for (final (family, path) in [('Sora', 'assets/fonts/Sora.ttf'), ('Inter', 'assets/fonts/Inter.ttf')]) {
    await (FontLoader(family)..addFont(rootBundle.load(path))).load();
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    }
    final roboto = File('$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
    if (roboto.existsSync()) {
      await (FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(roboto.readAsBytesSync())))).load();
    }
  }
}

/// Une photo de démonstration : coucher de soleil sur des collines.
Uint8List _demoPhoto() {
  final im = img.Image(width: 480, height: 480);
  for (var y = 0; y < 480; y++) {
    for (var x = 0; x < 480; x++) {
      final t = y / 480;
      var r = (255 * (0.98 - 0.25 * t)).round(), g = (140 + 80 * t).round(), b = (90 + 140 * t).round();
      final dx = x - 300, dy = y - 210;
      if (dx * dx + dy * dy < 60 * 60) {
        r = 255;
        g = 225;
        b = 90;
      }
      final hill = 300 + 50 * math.sin(x / 70) + 20 * math.sin(x / 23);
      if (y > hill) {
        r = 40;
        g = (110 + 30 * math.sin(x / 40)).round();
        b = 60;
      }
      if (y > 400) {
        r = 30;
        g = 80;
        b = 140;
      }
      im.setPixelRgb(x, y, r.clamp(0, 255), g.clamp(0, 255), b.clamp(0, 255));
    }
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

/// Icône d'app de démonstration 24x24 (bulle verte avec un combiné blanc), RGBA.
Uint8List _demoAppIcon() {
  final out = Uint8List(24 * 24 * 4);
  for (var y = 0; y < 24; y++) {
    for (var x = 0; x < 24; x++) {
      final i = (y * 24 + x) * 4;
      final dx = x - 11.5, dy = y - 11.5;
      final d = math.sqrt(dx * dx + dy * dy);
      final tail = x < 7 && y > 16 && (x + (23 - y)) < 10;
      if (d > 11 && !tail) continue;
      var c = [37, 211, 102];
      if (d < 8 && d > 5.5 && (dx < 0 || dy > 0)) c = [255, 255, 255];
      out
        ..[i] = c[0]
        ..[i + 1] = c[1]
        ..[i + 2] = c[2]
        ..[i + 3] = 255;
    }
  }
  return out;
}

/// Flèche « tourner à droite » 48x48 comme celle de Google Maps (intensités 0..255).
Uint8List _demoArrow() {
  final a = NavArrows.right;
  final out = Uint8List(48 * 48);
  for (var y = 0; y < 48; y++) {
    for (var x = 0; x < 48; x++) {
      if (a.at(x ~/ 2, y ~/ 2) != 0) out[y * 48 + x] = 255;
    }
  }
  return out;
}

void main() {
  final sw = Stopwatch()..start();
  const english = bool.fromEnvironment('SHOTS_EN');
  String L(String fr, String en) => english ? en : fr;
  void log(String s) => print('[${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s] $s');

  testWidgets('captures', timeout: const Timeout(Duration(minutes: 8)), (tester) async {
    log('polices');
    await tester.runAsync(_loadFonts);
    log('polices ok');
    SharedPreferences.setMockInitialValues({
      'allowed': ['com.whatsapp', 'com.google.android.gm'],
      'suggestions': true,
      'useNano': false,
      'appLang': english ? 'en' : 'fr',
      'wear': '{"${Journal.dayKey(DateTime.now().subtract(const Duration(days: 5)))}": 42, "${Journal.dayKey(DateTime.now().subtract(const Duration(days: 3)))}": 95, "${Journal.dayKey(DateTime.now().subtract(const Duration(days: 2)))}": 30, "${Journal.dayKey(DateTime.now().subtract(const Duration(days: 1)))}": 64, "${Journal.dayKey(DateTime.now())}": 38}',
    });
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('fr.halonotifications/native'), (call) async {
      switch (call.method) {
        case 'accessGranted':
          return true;
        case 'lastCrash':
          return '';
        case 'filesDir':
          return Directory.systemTemp.path;
        case 'navState':
          return null;
        case 'hasPermission':
          return true;
        case 'nextEvents':
          final now = DateTime.now();
          final b = DateTime(now.year, now.month, now.day, now.hour).add(const Duration(minutes: 90));
          return [
            {'title': L('Dentiste', 'Dentist'), 'begin': now.add(const Duration(minutes: 25)).millisecondsSinceEpoch, 'end': now.add(const Duration(minutes: 70)).millisecondsSinceEpoch, 'location': L('Rue de la Gare 12', '12 Station Road'), 'allDay': false},
            {'title': L('Réunion équipe', 'Team meeting'), 'begin': b.millisecondsSinceEpoch, 'end': b.add(const Duration(hours: 1)).millisecondsSinceEpoch, 'location': '', 'allDay': false},
          ];
        case 'mediaNow':
          return {'title': 'Midnight City', 'artist': 'M83', 'album': '', 'app': 'Spotify', 'playing': true, 'position': 95000, 'duration': 243000, 'art': null};
        case 'apps':
          return [
            {'package': 'com.whatsapp', 'label': 'WhatsApp'},
            {'package': 'com.google.android.gm', 'label': 'Gmail'},
          ];
      }
      return null;
    });
    messenger.setMockStreamHandler(
        const EventChannel('fr.halonotifications/events'), MockStreamHandler.inline(onListen: (args, sink) {}));

    MainAppState.autoConnectEnabled = false;
    MemoryStore.persist = false;
    tester.view.devicePixelRatio = 2.0;
    tester.view.physicalSize = const Size(412 * 2, 2600 * 2);
    addTearDown(tester.view.reset);

    log('lancement de l’app');
    await tester.pumpWidget(const MainApp());
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    final app = tester.state<MainAppState>(find.byType(MainApp));
    log('app prête');

    // lunettes « connectées » : les messages sont enregistrés au lieu d'être envoyés
    var current = <(int, Uint8List)>[];
    app.glasses.debugSink = (code, data) => current.add((code, Uint8List.fromList(data)));
    app.currentState = ApplicationState.running;
    final outDir = Directory('build/halo_screens')..createSync(recursive: true);

    Future<void> shot(String name, Future<void> Function() action) async {
      current = [];
      log('capture $name…');
      var done = false;
      await tester.runAsync(() async {
        action().then((_) => done = true, onError: (Object e, StackTrace st) {
          log('  ⚠ erreur : $e');
          done = true;
        });
      });
      // le rendu du texte en image a besoin que le test fasse avancer les images
      for (var i = 0; i < 400 && !done; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      if (!done) log('  ⚠ délai dépassé');
      await tester.runAsync(() => app.glasses.idle);
      log('  ${current.length} messages');
      final b = BytesBuilder();
      for (final (code, data) in current) {
        b.add([code, data.length >> 8, data.length & 0xFF]);
        b.add(data);
      }
      File('${outDir.path}/$name.bin').writeAsBytesSync(b.toBytes());
    }

    // ---------------------------------------------------------- données de démonstration
    final notif = PhoneNotification('com.whatsapp', 'WhatsApp', 'Marie',
        L('On se retrouve à 19 h devant le cinéma ? J’ai pris les places.', 'Meet at 7pm in front of the cinema? I got the tickets.'),
        icon: _demoAppIcon());
    app.notifs.history
      ..add(notif)
      ..add(PhoneNotification('com.google.android.gm', 'Gmail', L('Réunion de jeudi', 'Thursday meeting'),
          L('Bonjour, voici l’ordre du jour pour la réunion de jeudi matin.', 'Hi, here is the agenda for Thursday morning’s meeting.')));
    notif.shown = true;

    final ex = Exchange('Entschuldigung, wo ist der Bahnhof?', L('Excusez-moi, où est la gare ?', 'Excuse me, where is the train station?'), 'de')
      ..engine = 'ML Kit';
    ex.all.addAll([
      Suggestion('Geradeaus, dann links.', L('Tout droit, puis à gauche.', 'Straight on, then left.')),
      Suggestion('Danke schön!', L('Merci beaucoup !', 'Thank you very much!')),
    ]);
    final ex2 = Exchange('Möchten Sie einen Kaffee?', L('Voulez-vous un café ?', 'Would you like a coffee?'), 'de')..engine = 'ML Kit';
    ex2.all.add(Suggestion('Ja, gerne!', L('Oui, avec plaisir !', 'Yes, I’d love one!')));
    app.translate.history.addAll([ex2, ex]);

    final fake = Verdict(
      said: L("on n'utilise que dix pourcent de notre cerveau", 'we only use ten percent of our brain'),
      score: 95,
      claim: L("On n'utilise que 10 % de notre cerveau", 'We only use 10% of our brain'),
      short: L('Faux : on utilise tout le cerveau', 'False: we use all of our brain'),
      why: L('Toutes les zones servent, pas toutes en même temps.', 'Every area is used, just not all at once.'),
      source: L('Idée reçue connue', 'Known myth'),
    );
    final ok = Verdict(
      said: L("l'eau bout à 100 degrés au niveau de la mer", 'water boils at 100 degrees at sea level'),
      score: 8,
      claim: L("L'eau bout à 100 °C au niveau de la mer", 'Water boils at 100 °C at sea level'),
      short: L('Vrai', 'True'),
      why: L('C’est bien établi, à pression normale.', 'Well established, at normal pressure.'),
      source: 'Gemini Nano',
    );
    app.bullshit.verdicts.addAll([ok, fake]);

    final now = DateTime.now();
    for (final e in [
      JournalEntry('nav', L('Rue de la Gare', 'Station Road'), detail: '14:32 · 3,4 km', time: now.subtract(const Duration(days: 1, hours: 2))),
      JournalEntry('tr', ex2.heard, detail: ex2.translated, badge: 'DE', time: now.subtract(const Duration(hours: 3))),
      JournalEntry('photo', 'Photo', time: now.subtract(const Duration(hours: 2))),
      JournalEntry('bs', ok.claim, detail: ok.short, badge: '${ok.level.label} 8', score: 8, time: now.subtract(const Duration(minutes: 50))),
      JournalEntry('tr', ex.heard, detail: ex.translated, badge: 'DE', time: now.subtract(const Duration(minutes: 20))),
      JournalEntry('bs', fake.claim, detail: fake.short, badge: '${fake.level.label} 95', score: 95, time: now.subtract(const Duration(minutes: 5))),
    ]) {
      app.journal.add(e);
    }

    final photoBytes = _demoPhoto();
    app.photo.shots.add(Shot(photoBytes, 'content://demo'));

    app.gps
      ..step = NavStep({
        'title': '250 m',
        'text': L('Tournez à droite vers Rue de la Gare', 'Turn right onto Station Road'),
        'sub': '14:32 · 12 min · 3,4 km',
        'icon': _demoArrow(),
        'iconSize': 48,
      })
      ..navigating = true;

    // ---------------------------------------------------------- écrans des lunettes
    await shot('01_menu_favoris', () => app.backToMenu());
    for (final name in ['02_menu_parler', '03_menu_voir', '04_menu_journee', '05_menu_dehors']) {
      await shot(name, () => app.debugInput(inDown));
    }
    await shot('06_menu_voir_detail', () async {
      await app.debugInput(inDown); // -> Favoris
      await app.debugInput(inDown); // -> Parler
      await app.debugInput(inDown); // -> Voir
      await app.debugInput(inClick);
    });
    await shot('07_menu_voir_scanner', () => app.debugInput(inDown));
    await shot('08_menu_retour_categories', () => app.debugInput(inTriple));

    await shot('10_notifs_attente', () => app.notifs.idle());
    await shot('11_notifs_message', () async {
      await app.notifs.display(notif);
      await app.notifs.exit();
    });

    await shot('20_traduction_ecoute', () => app.translate.showIdle());
    await shot('21_traduction_phrase', () => app.translate.showTranslation(ex));
    await shot('22_traduction_reponses', () => app.translate.showSuggestions());
    await shot('23_traduction_pause', () => app.translate.showPause());

    await shot('30_bullshit_ecoute', () => app.bullshit.showIdle());
    await shot('31_bullshit_analyse', () => app.bullshit.showHeard(fake.said, L('analyse…', 'checking…')));
    await shot('32_bullshit_faux', () => app.bullshit.showVerdict(fake));
    await shot('33_bullshit_vrai', () => app.bullshit.showVerdict(ok));

    await shot('35_sujets_attente', () => app.topics.idle());
    await shot('36_sujet', () async {
      app.topics.current = topics[1];
      await app.topics.show();
    });
    await shot('37_sujet_relance', () => app.topics.showFollowUp());
    app.topics.seen.addAll([topics[1], topics[19], topics[40]]);
    // mémoire (données de démonstration)
    final mem = app.memory;
    final paul = mem.store.addPerson('Paul Weber')
      ..seen = 4
      ..faces.add(Float32List(192)..[0] = 1);
    final lea = mem.store.addPerson(L('Léa Martin', 'Lea Martin'))
      ..seen = 2
      ..faces.add(Float32List(192)..[1] = 1);
    final d = DateTime.now();
    for (final (txt, who, ago) in [
      (L('Paul travaille chez Arcelor, au service achats.', 'Paul works at Arcelor, in purchasing.'), paul, 40),
      (L('Paul a deux filles, Emma et Zoé.', 'Paul has two daughters, Emma and Zoe.'), paul, 40),
      (L('Léa prépare un marathon à Berlin en septembre.', 'Lea is training for the Berlin marathon in September.'), lea, 12),
      (L('Paul déménage à Metz en juin.', 'Paul is moving to Metz in June.'), paul, 3),
      (L('Paul m’a conseillé le restaurant Um Plateau.', 'Paul recommended the Um Plateau restaurant.'), paul, 3),
    ]) {
      mem.store.facts.add(Fact(txt, people: [who.id], date: d.subtract(Duration(days: ago))));
    }
    mem.store.facts.add(Fact(L('Marc va reprendre la boulangerie de son père.', 'Marc will take over his father’s bakery.'),
        date: d.subtract(const Duration(hours: 2)), pending: true));
    mem.lastAnswer = (
      L('Qu’est-ce que Paul m’a dit la semaine dernière ?', 'What did Paul tell me last week?'),
      L('Il déménage à Metz en juin et t’a conseillé le restaurant Um Plateau.', 'He’s moving to Metz in June and recommended the Um Plateau restaurant.'),
    );
    await shot('38_memoire_attente', () async {
      mem.listening = true;
      await mem.idle();
    });
    await shot('39_memoire_personne', () => mem.showPerson(paul));
    await shot('391_memoire_reponse', () => mem.showAnswer(mem.lastAnswer!.$1, mem.lastAnswer!.$2));

    app.timer.setDuration(600);
    // nouveaux modes
    await shot('70_appel', () async {
      app.calls.handle({'type': 'call', 'state': 'ringing', 'name': 'Paul Weber', 'app': L('Téléphone', 'Phone'), 'canAnswer': true});
      await app.glasses.idle;
    });
    app.calls.handle({'type': 'callEnd'});
    await shot('71_prompteur', () => app.prompter.redraw());
    await shot('72_agenda', () async {
      await app.agenda.refreshEvents();
      await app.agenda.redraw();
    });
    app.checklist.addText(L('Pain\nLait\nTomates\nCafé\nPiles AA\nFromage', 'Bread\nMilk\nTomatoes\nCoffee\nAA batteries\nCheese'));
    app.checklist.items[0].done = true;
    app.checklist.items[2].done = true;
    app.checklist.cursor = 1;
    await shot('73_courses', () => app.checklist.redraw());
    await shot('74_musique', () async {
      await app.music.poll();
      await app.music.redraw();
    });
    await shot('75_lire', () async {
      app.reader.debugShow(L('Bitte nicht rauchen. Notausgang links.', 'Bitte nicht rauchen. Notausgang links.'),
          L('Merci de ne pas fumer. Sortie de secours à gauche.', 'Please do not smoke. Emergency exit on the left.'), 'de');
      await app.reader.redraw();
    });

    await shot('80_accueil', () async {
      app.glasses.battery = 82;
      app.notifs.unread = 3;
      app.timer.debugRunning(222);
      await app.showHome();
    });
    app.timer.reset();
    await shot('81_sous_titres', () async {
      app.subtitles.lines.addAll([
        (DateTime.now(), L('On se retrouve devant la gare à midi ?', 'Shall we meet at the station at noon?')),
        (DateTime.now(), L('Oui, et je réserve une table pour quatre.', 'Yes, and I’ll book a table for four.')),
      ]);
      await app.subtitles.redraw();
    });
    await shot('82_vocabulaire', () async {
      app.vocab.next();
      app.vocab.revealed = true;
      await app.vocab.redraw();
    });
    await shot('83_boussole', () async {
      app.compass.places.add(Place(L('Ma voiture', 'My car'), 49.611, 6.131));
      app.compass.lat = 49.6100;
      app.compass.lon = 6.1290;
      app.compass.phoneHeading = 20;
      await app.compass.redraw();
    });
    await shot('84_meteo', () async {
      app.weather.temp = 7.4;
      app.weather.feels = 4.2;
      app.weather.wind = 18;
      app.weather.code = 3;
      final n = DateTime.now();
      app.weather.hours = [for (var i = 0; i < 12; i++) Hour(n.add(Duration(hours: i)), 7.0 - i * 0.4, i == 3 ? 70 : 10, i == 3 ? 61 : 3)];
      await app.weather.redraw();
    });

    await shot('85_cest_quoi', () async {
      app.look.found = [(L('Tournesol', 'Sunflower'), 0.91), (L('Fleur', 'Flower'), 0.88), (L('Plante', 'Plant'), 0.8)];
      await app.look.redraw();
    });
    await shot('86_prix_euros', () async {
      app.scanner.rates = {'CHF': 0.94, 'GBP': 0.85};
      app.scanner.ratesDate = '2026-12-04';
      app.scanner.prices = [(Price(12.90, 'CHF'), 12.90 / 0.94), (Price(4.50, 'CHF'), 4.50 / 0.94)];
      app.scanner.screen = 'prices';
      await app.scanner.redraw();
    });
    await shot('87_qr_wifi', () async {
      app.scanner.history.insert(0, Scanned('wifi', 'WIFI:S:Cafe;P:croissant42;;', ssid: L('Café du Coin', 'Corner Café'), password: 'croissant42'));
      app.scanner.screen = 'code';
      await app.scanner.redraw();
    });
    await shot('88_reunion', () async {
      app.meeting.recording = true;
      app.meeting.started = DateTime.now().subtract(const Duration(minutes: 23));
      app.meeting.lines.addAll([L('On valide le budget du salon pour mars.', 'We approve the trade-show budget for March.')]);
      await app.meeting.redraw();
      app.meeting.recording = false;
    });
    await shot('91_cote_carte', () async {
      app.cards.matches = [CardHit(id: 'sv03.5-006', name: L('Dracaufeu-ex', 'Charizard ex'), set: '151', number: '006/165', rarity: 'Double Rare', prices: {'trend': 38.5, 'avg30': 41.2, 'low': 29.9})];
      app.cards.screen = 'card';
      await app.cards.redraw();
    });
    await shot('89_ou_jai_mis', () async {
      final s = Spot('demo.jpg', L('Clés de la voiture', 'Car keys'), DateTime.now().subtract(const Duration(hours: 2)));
      app.find.jpegCache['demo.jpg'] = app.photo.shots.first.jpeg;
      app.find.spots.add(s);
      await app.find.enter();
    });
    await shot('90_accueil_ne_pas_deranger', () async {
      app.dndManual = true;
      await app.showHome();
      app.dndManual = false;
    });

    await shot('60_minuteur_attente', () => app.timer.draw());
    await shot('61_minuteur_en_cours', () async {
      app.timer.debugRunning(222);
      await app.timer.draw();
    });
    await shot('62_minuteur_decollage', () => app.timer.launch());

    await shot('40_photo_attente', () => app.photo.idle());
    await shot('41_photo_apercu', () => app.photo.preview(app.photo.shots.first));

    await shot('50_gps_attente', () => app.gps.waiting());
    app.gps.debugActive = true;
    app.gps.mapOn = false;
    await shot('51_gps_guidage_sans_carte', () => app.gps.draw(force: true));
    app.gps.mapOn = true;
    // vraie carte (tuiles téléchargées) : quartier de la gare de Luxembourg
    HttpOverrides.global = null;
    await shot('53_gps_guidage_carte', () async {
      await app.gps.debugLocation(49.6000, 6.1335, 30);
      log('  carte : ${app.gps.mapImage == null ? 'indisponible' : 'ok'} ${app.gps.map.debugStats}');
      await app.gps.draw(force: true);
    });
    app.gps.debugActive = false;
    await shot('52_gps_arrivee', () => app.gps.showEnd());

    // ---------------------------------------------------------- écrans du téléphone
    log('préchargement de la photo');
    await tester.runAsync(() async {
      final ctx = tester.element(find.byType(Scaffold));
      await precacheImage(MemoryImage(photoBytes), ctx).timeout(const Duration(seconds: 20), onTimeout: () => log('  ⚠ photo'));
    });
    log('écrans du téléphone');
    Future<void> phone(String name) async {
      log('  téléphone $name');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/phone_$name.png'));
    }

    await tester.runAsync(() => app.translate.showTranslation(ex));
    await tester.runAsync(() => app.glasses.idle);
    app.debugShowTab(null);
    await phone('0_accueil');
    app.debugShowTab(null, tab: 1);
    await phone('0_journal');
    app.debugShowTab(null, tab: 2);
    await phone('0_reglages');
    app.debugShowTab(null, legal: true);
    await phone('0_mentions');
    for (final m in app.modules) {
      app.debugShowTab(m);
      await phone(m.id);
    }
    app.debugDiag({'fw': '0.8.34', 'hw': 'halo', 'mem': '182', 'imu': '2,-1,0', 'cam': '1', 'mic': '1', 'spk': '1', 'disp': '1', 'cache': '12', 'micon': '0', 'asleep': '0'});
    app.debugShowTab(null, health: true);
    await phone('0_sante');
    app.debugShowTab(null);
    app.memory.openPerson = app.memory.store.byName('Paul');
    app.debugShowTab(app.memory);
    await phone('memory_person');
    app.memory.openPerson = null;
    await tester.runAsync(() => app.debugSetLanguage('en'));
    app.debugShowTab(null);
    await phone('0_home_en');
    app.debugShowTab(app.bullshit);
    await phone('bullshit_en');

    // fin : on démonte l'app pour arrêter ses minuteries
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
