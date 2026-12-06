import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:brilliant_ble/brilliant_device.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_brilliant_app/simple_brilliant_app.dart';

import 'about.dart';
import 'engines/languages.dart';
import 'engines/speech.dart' show Ear;
import 'engines/voice.dart';
import 'hub/glasses.dart';
import 'hub/journal.dart';
import 'hub/lua_min.dart';
import 'hub/module.dart';
import 'i18n.dart';
import 'modules/agenda.dart';
import 'modules/bullshit.dart';
import 'modules/calls.dart';
import 'modules/checklist.dart';
import 'modules/compass.dart';
import 'modules/cards.dart';
import 'modules/find.dart';
import 'modules/look.dart';
import 'modules/meeting.dart';
import 'modules/memory.dart';
import 'modules/music.dart';
import 'modules/navigation.dart';
import 'modules/notifications.dart';
import 'modules/photo.dart';
import 'modules/prompter.dart';
import 'modules/reader.dart';
import 'modules/scanner.dart';
import 'modules/subtitles.dart';
import 'modules/timer.dart';
import 'modules/topics.dart';
import 'modules/translate.dart';
import 'modules/vocab.dart';
import 'modules/weather.dart';
import 'render/pixel.dart';
import 'render/screen.dart';
import 'ui/flags.dart';
import 'ui/health.dart';
import 'ui/legal.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Px.bg,
    systemNavigationBarColor: Px.bg,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));
  runApp(const MainApp());
}

final _log = Logger('Hola');
const appVersion = About.appVersion;
const _events = EventChannel('fr.halonotifications/events');
const _watch = EventChannel('fr.halonotifications/watch');

class MainApp extends StatefulWidget {
  const MainApp({super.key});
  @override
  MainAppState createState() => MainAppState();
}

class MainAppState extends State<MainApp> with SimpleFrameAppState, WidgetsBindingObserver implements Hub {
  // modules (dans l'ordre du menu)
  final notifs = NotificationsModule();
  final translate = TranslateModule();
  final bullshit = BullshitModule();
  final photo = PhotoModule();
  final gps = NavigationModule();
  final topics = TopicsModule();
  final memory = MemoryModule();
  final timer = TimerModule();
  final calls = CallsModule();
  final prompter = PrompterModule();
  final agenda = AgendaModule();
  final checklist = ChecklistModule();
  final music = MusicModule();
  late final reader = ReaderModule(sourceLang: () => translate.src);
  final subtitles = SubtitlesModule();
  late final vocab = VocabModule(
      myTranslations: () => [
            for (final e in journal.entries.where((e) => e.kind == 'tr' && e.detail.isNotEmpty).take(200)) (e.detail, e.title),
          ]);
  final weather = WeatherModule();
  final compass = CompassModule();
  final meeting = MeetingModule();
  final look = LookModule();
  final scanner = ScannerModule();
  final find = FindModule();
  final cards = CardsModule();
  late final List<HaloModule> modules = [
    notifs, calls, translate, subtitles, reader, look, scanner, cards, bullshit, topics, memory, meeting, vocab, //
    prompter, agenda, checklist, find, music, weather, compass, timer, photo, gps, //
  ];

  /// Catégories du menu des lunettes (le premier, Favoris, est calculé).
  late final List<MenuCat> cats = [
    MenuCat('fav', 'Favoris', 'Favourites', PxIcons.bigStar, HaloColor.yellow, const []),
    MenuCat('talk', 'Parler', 'Talk', PxIcons.translate, HaloColor.skyblue,
        [translate, subtitles, bullshit, topics, memory, meeting, prompter, vocab]),
    MenuCat('see', 'Voir', 'See', PxIcons.eye, HaloColor.cloudblue, [look, scanner, cards, reader, photo, find]),
    MenuCat('day', 'Ma journée', 'My day', PxIcons.calendar, HaloColor.orange, [notifs, calls, agenda, checklist, timer, music]),
    MenuCat('out', 'Dehors', 'Outside', PxIcons.compass, HaloColor.green, [gps, compass, weather]),
  ];
  bool menuCats = true; // menu par catégories (sinon : tous les modes en cercle)
  MenuCat? _cat; // catégorie ouverte (null = liste des catégories)
  int _catIndex = 0;

  List<HaloModule> modsOf(MenuCat c) {
    if (c.id != 'fav') return c.mods.where((m) => !hidden.contains(m.id)).toList();
    final used = menuModules.where((m) => (usage[m.id] ?? 0) > 0).take(5).toList();
    if (used.length >= 3) return used;
    return [...used, ...[notifs, translate, look, timer, photo].where((m) => !used.contains(m) && !hidden.contains(m.id))].take(5).toList();
  }

  List<MenuCat> get menuCatList => cats.where((c) => modsOf(c).isNotEmpty).toList();

  /// Les modes affichés au niveau du menu où l'on est.
  List<HaloModule> get _menuList => menuCats ? (_cat == null ? const [] : modsOf(_cat!)) : menuModules;

  /// Place le curseur du menu sur un mode (dans sa catégorie).
  void _focus(HaloModule m) {
    if (menuCats) {
      if (_cat == null || !modsOf(_cat!).contains(m)) {
        _cat = cats.skip(1).where((c) => c.mods.contains(m)).firstOrNull;
      }
      _catIndex = _cat == null ? 0 : math.max(0, menuCatList.indexOf(_cat!));
    }
    _menuIndex = math.max(0, _menuList.indexOf(m));
  }

  /// Nombre d'ouvertures de chaque mode (pour trier le menu).
  Map<String, int> usage = {};
  bool sortByUsage = true;

  /// Modes masqués du menu des lunettes (réglage).
  Set<String> hidden = {};
  List<HaloModule> get menuModules {
    var l = modules.where((m) => !hidden.contains(m.id)).toList();
    if (l.isEmpty) l = List.of(modules);
    if (sortByUsage) {
      final order = {for (var i = 0; i < modules.length; i++) modules[i]: i};
      l.sort((a, b) {
        final c = (usage[b.id] ?? 0).compareTo(usage[a.id] ?? 0);
        return c != 0 ? c : order[a]!.compareTo(order[b]!);
      });
    }
    return l;
  }

  @override
  final glasses = Glasses();
  @override
  late final VoiceEngine voice = VoiceEngine(onChange: refresh, note: note);
  @override
  late SharedPreferences prefs;
  @override
  late Journal journal;

  HaloModule? _active; // null = menu
  @override
  HaloModule? get active => _active;
  HaloModule? _lastModule; // pour revenir au même mode après une reconnexion
  int _menuIndex = 0;
  bool _ready = false;
  bool _lowBattWarned = false;
  BytesBuilder? _micTest;
  String _micResult = '';
  int _micGainTest = 8;
  String _crash = '';

  // navigation du téléphone
  int _tab = 0; // 0 accueil, 1 journal, 2 réglages
  HaloModule? _page; // page d'un mode ouverte
  bool _legal = false;
  final _scroll = ScrollController();

  // réglages généraux
  int tiltThreshold = 18;
  int sleepSecs = 30; // veille de l'écran (0 = jamais)
  int wakeDegrees = 4; // mouvement de tête qui rallume l'écran
  bool tiltInvert = false;
  bool tiltNav = true; // mouvements de tête pour naviguer (le réveil de l'écran reste actif)
  bool resumeLast = true;

  // ne pas déranger
  bool dndManual = false;
  bool dndSchedule = false;
  int dndFrom = 22, dndTo = 7;

  @override
  bool get quiet {
    if (dndManual) return true;
    if (!dndSchedule || dndFrom == dndTo) return false;
    final h = DateTime.now().hour;
    return dndFrom < dndTo ? (h >= dndFrom && h < dndTo) : (h >= dndFrom || h < dndTo);
  }

  Future<void> _setDnd(bool on) async {
    dndManual = on;
    await prefs.setBool('dndManual', on);
    note(on ? t('🌙 Ne pas déranger activé', '🌙 Do not disturb on') : t('🔔 Ne pas déranger désactivé', '🔔 Do not disturb off'));
    refresh();
    if (running && _active == null && _onHome) unawaited(showHome());
  }

  StreamSubscription? _notifSubs;
  StreamSubscription? _watchSubs;
  StreamSubscription<List<int>>? _dataSubs;
  StreamSubscription<String>? _printSubs;
  Timer? _linkTimer, _wearTimer;
  bool _connecting = false;
  final List<String> _log2 = [];

  @override
  bool get running => currentState == ApplicationState.running && glasses.connected;

  MainAppState() {
    Logger.root.level = Level.INFO;
    Logger.root.onRecord.listen((r) => debugPrint('${r.level.name}: [${r.loggerName}] ${r.message}'));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notifSubs?.cancel();
    _watchSubs?.cancel();
    _dataSubs?.cancel();
    _printSubs?.cancel();
    _linkTimer?.cancel();
    _wearTimer?.cancel();
    _watchTimer?.cancel();
    voice.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _ready) notifs.checkAccess();
  }

  @override
  void refresh() {
    if (mounted) setState(() {});
    if (_watchSeen) _sendWatchStatus();
  }

  @override
  void note(String s) {
    _log.info(s);
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    _log2.insert(0, '${two(now.hour)}:${two(now.minute)}:${two(now.second)}  $s');
    if (_log2.length > 100) _log2.removeLast();
    refresh();
  }

  Future<void> _init() async {
    prefs = await SharedPreferences.getInstance();
    journal = Journal(prefs);
    I18n.lang = prefs.getString('appLang') ?? _systemLang();
    tiltThreshold = prefs.getInt('tiltThreshold') ?? 18;
    sleepSecs = prefs.getInt('sleepSecs') ?? 30;
    dndManual = prefs.getBool('dndManual') ?? false;
    dndSchedule = prefs.getBool('dndSchedule') ?? false;
    dndFrom = prefs.getInt('dndFrom') ?? 22;
    dndTo = prefs.getInt('dndTo') ?? 7;
    usePhoneMic = prefs.getBool('phoneMic') ?? false;
    if (usePhoneMic) {
      glasses.micOverride = _phoneListen;
      unawaited(native.invokeMethod('micService', {'on': true}));
    }
    hidden = (prefs.getStringList('hiddenModes') ?? const <String>[]).toSet();
    try {
      (jsonDecode(prefs.getString('usage') ?? '{}') as Map).forEach((k, v) => usage[k as String] = v as int);
    } catch (_) {}
    sortByUsage = prefs.getBool('sortByUsage') ?? true;
    micNapMin = prefs.getInt('micNap') ?? 2;
    startOnHome = prefs.getBool('startHome') ?? true;
    customWords = prefs.getString('customWords') ?? '';
    voice.vocabulary = () => [
          ...memory.store.people.values.map((p) => p.name),
          ...customWords.split(RegExp(r'[,\n]')).map((w) => w.trim()).where((w) => w.isNotEmpty),
        ];
    calls.memoryHint = (name) {
      final p = memory.store.byName(name);
      if (p == null) return null;
      final f = memory.store.factsOf(p.id).where((f) => !f.pending);
      return f.isEmpty ? null : f.first.text;
    };
    wakeDegrees = prefs.getInt('wakeDegrees') ?? 4;
    tiltInvert = prefs.getBool('tiltInvert') ?? false;
    tiltNav = prefs.getBool('tiltNav') ?? true;
    glasses.tiltAllowed = tiltNav;
    resumeLast = prefs.getBool('resumeLast') ?? true;
    glasses
      ..soundOn = prefs.getBool('soundOn') ?? true
      ..beeps = prefs.getBool('beeps') ?? true
      ..volume = prefs.getInt('masterVolume') ?? 60
      ..ear = Ear.values[(prefs.getInt('ear') ?? 0).clamp(0, 2)]
      ..antiBuzz = prefs.getBool('antiBuzz') ?? true;
    HaloFonts.readable = prefs.getBool('readableFont') ?? true;
    HaloFonts.smooth = prefs.getBool('smoothText') ?? true;
    final lastId = prefs.getString('lastModule');
    for (final m in modules) {
      m.hub = this;
      try {
        await m.init();
      } catch (e) {
        _log.warning('init ${m.id}: $e');
      }
    }
    final found = modules.where((m) => m.id == lastId);
    _lastModule = found.isEmpty ? null : found.first;
    menuCats = prefs.getBool('menuCats') ?? true;
    if (_lastModule != null) _focus(_lastModule!);
    try {
      _crash = await voice.tts.lastCrash();
    } catch (_) {}
    setState(() => _ready = true);

    _watchSubs = _watch.receiveBroadcastStream().listen((e) => unawaited(_onWatch(e as String)), onError: (Object e) => _log.warning('montre : $e'));
    _notifSubs = _events.receiveBroadcastStream().listen((e) {
      final m = e as Map;
      switch (m['type']) {
        case 'nav':
        case 'navEnd':
          gps.handle(m);
        case 'call':
        case 'callEnd':
          calls.handle(m);
        default:
          notifs.handle(PhoneNotification.fromMap(m));
      }
    }, onError: (Object e) => note('⚠️ Notifications : $e'));

    // surveillance de la liaison ; nouvel essai de connexion toutes les 20 s
    var tick = 0;
    var lastState = currentState;
    _linkTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (glasses.connected && currentState == ApplicationState.disconnected) _onLost();
      if (currentState != lastState) {
        lastState = currentState;
        _busySince = DateTime.now();
      }
      final stuck = currentState == ApplicationState.scanning ||
          currentState == ApplicationState.connecting ||
          currentState == ApplicationState.starting;
      if (stuck && DateTime.now().difference(_busySince) > const Duration(seconds: 120)) {
        _connecting = false;
        note(t('⚠️ Connexion bloquée : je recommence', '⚠️ Connection stuck: starting over'));
        unawaited(_resetLink());
      }
      if (++tick % 10 == 0) _autoConnect();
      if (tick % 30 == 0) unawaited(agenda.tick());
      // micro en veille après un long silence (il se rallume au moindre geste)
      if (micNapMin > 0 && running && glasses.micOn && !glasses.napping && _micTest == null &&
          DateTime.now().difference(voice.detector.lastVoice).inMinutes >= micNapMin) {
        unawaited(glasses.nap());
        note(t('💤 Micro en veille (silence) : un geste le rallume', '💤 Mic asleep (silence): any gesture wakes it'));
      }
    });
    _wearTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(memory.eveningCheck());
      unawaited(_updateWidget());
      if (running && _onHome && _active == null) unawaited(showHome());
      if (running) {
        journal.addWearMinute();
        refresh();
      }
    });
    await _autoConnect();
  }

  String _systemLang() {
    final l = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    return l == 'fr' ? 'fr' : 'en';
  }

  /// Désactivé dans les tests (captures d'écran).
  @visibleForTesting
  static bool autoConnectEnabled = true;

  @visibleForTesting
  Future<void> debugInput(int kind) => _onInput(kind);

  @visibleForTesting
  void debugShowTab(HaloModule? m, {int tab = 0, bool legal = false, bool health = false}) => setState(() {
        _page = m;
        _tab = tab;
        _legal = legal;
        _healthOpen = health;
      });

  @visibleForTesting
  void debugDiag(Map<String, String> d) {
    _diag = d;
    _diagAt = DateTime.now();
    _diagMs = 180;
  }

  @visibleForTesting
  Future<void> debugSetLanguage(String lang) => _setLanguage(lang);

  Future<void> _autoConnect() async {
    if (!autoConnectEnabled) return;
    if (_connecting || currentState != ApplicationState.disconnected) return;
    _connecting = true;
    try {
      await tryScanAndConnectAndStart(andRun: true);
    } catch (e) {
      _log.warning('connexion : $e');
      note('⚠️ ${t('Connexion', 'Connection')} : $e');
      _linkError = '$e';
      await _resetLink();
    } finally {
      _connecting = false;
    }
  }

  /// Étape en cours pendant l'envoi de l'app aux lunettes (affichée sur l'accueil).
  String _startStep = '';
  bool _uploadSkipped = false;
  int _startMs = 0;
  String _linkError = '';
  String _glassesError = ''; // erreur affichée par une app de démarrage (main.lua) des lunettes
  bool _repairNext = false;
  DateTime _busySince = DateTime.now();

  /// Envoi de l'app aux lunettes, en plus robuste que celui du SDK : le script
  /// principal est allégé, on laisse le temps aux lunettes de le démarrer, et
  /// un échec ne laisse pas l'app bloquée sur « J'envoie l'app ».
  @override
  Future<void> startApplication() async {
    setState(() {
      currentState = ApplicationState.starting;
      _startStep = '';
    });
    final f = frame!;
    if (_repairNext) {
      // retire main.lua (l'app qui démarre toute seule sur les lunettes) puis redémarre leur Lua
      _repairNext = false;
      await f.sendRemoveSignal();
      await Future.delayed(const Duration(milliseconds: 800));
      note(t('🧹 App de démarrage des lunettes retirée', '🧹 Glasses start-up app removed'));
      _glassesError = '';
    }
    // tout ce que les lunettes disent pendant le démarrage (erreurs comprises) va dans le journal
    final heard = <String>[];
    final spy = f.stringResponse.listen((s) {
      final x = s.trim();
      if (x.isEmpty || x.startsWith('k') && int.tryParse(x.substring(1)) != null) return;
      heard.add(x);
      if (x.contains('.lua') && (x.contains('attempt') || x.contains('error') || x.contains(':'))) {
        _glassesError = x;
        note('👓 ${t('Lunettes', 'Glasses')} : $x');
      }
    });
    try {
      await _start(f);
    } finally {
      await spy.cancel();
    }
  }

  Future<void> _start(BrilliantDevice f) async {
    await f.sendBreakSignal();
    await Future.delayed(const Duration(milliseconds: 300));
    await f.sendBreakSignal(); // deux fois : l'app des lunettes peut être occupée à dessiner
    await f.drainPrintChannel(maxTotal: const Duration(seconds: 2)); // bannières, erreurs de main.lua…
    await showLoadingScreen();
    const files = [
      'packages/brilliant_msg/lua/data.min.lua',
      'packages/brilliant_msg/lua/code.min.lua',
      'packages/brilliant_msg/lua/audio.min.lua',
      'packages/brilliant_msg/lua/camera.min.lua',
      'assets/frame_app.lua',
    ];
    final sw = Stopwatch()..start();
    // l'app est-elle déjà dans les lunettes, dans cette version ? (on gagne 10 à 20 s)
    final sources = <String, String>{};
    var h = 0x811c9dc5;
    for (final path in files) {
      final name = path.split('/').last;
      var src = await rootBundle.loadString(path);
      if (name == 'frame_app.lua') src = minifyLua(src);
      sources[name] = src;
      for (final c in src.codeUnits) {
        h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
      }
    }
    final version = h.toRadixString(16);
    String? onGlasses;
    try {
      final wait = f.stringResponse.firstWhere((s) => s.startsWith('hv:')).timeout(const Duration(seconds: 6));
      await f.sendString("if package then package.loaded['hola_ver']=nil end local ok,v=pcall(require,'hola_ver') print('hv:'..(ok and v or 'none'))",
          awaitResponse: false, log: false);
      onGlasses = (await wait).substring(3);
    } catch (_) {}
    if (onGlasses?.trim() == version) {
      _uploadSkipped = true;
      note(t('⚡ App déjà à jour dans les lunettes', '⚡ App already up to date on the glasses'));
    } else {
      _uploadSkipped = false;
      var i = 0;
      for (final e in sources.entries) {
        setState(() => _startStep = '${++i}/${files.length + 1}');
        await _upload(f, e.key, e.value);
      }
      await _upload(f, 'hola_ver.lua', "return '$version'");
      note(t('📤 App envoyée aux lunettes en ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
          '📤 App sent to the glasses in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s'));
    }
    _startMs = sw.elapsedMilliseconds;
    setState(() => _startStep = '${files.length + 1}/${files.length + 1}');
    // l'app des lunettes répond « Hola pret » quand elle tourne
    final r = await f.sendString('if package then package.loaded["frame_app"]=nil end require("frame_app")', awaitResponse: true, timeout: const Duration(seconds: 45));
    if (r != null && !r.contains('pret')) note('lunettes : $r');
    _glassesError = '';
    _linkError = '';
    setState(() {
      _startStep = '';
      currentState = ApplicationState.ready;
    });
  }

  int _tok = 0;

  /// Envoie une commande Lua et attend SA réponse (un jeton unique), en ignorant
  /// tout ce qui arrive d'autre entre-temps (messages de l'app, lignes vides…).
  Future<void> _cmd(BrilliantDevice f, String lua, {Duration timeout = const Duration(seconds: 10)}) async {
    final tok = 'k${++_tok}';
    final wait = f.stringResponse.firstWhere((s) => s.trim() == tok).timeout(timeout);
    await f.sendString('$lua;print("$tok")', awaitResponse: false, log: false);
    try {
      await wait;
    } on TimeoutException {
      throw Exception(t('pas de réponse des lunettes', 'no answer from the glasses'));
    }
  }

  static String _luaEscape(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll('\r\n', '\\n')
      .replaceAll('\n', '\\n')
      .replaceAll('\r', '\\n')
      .replaceAll("'", "\\'")
      .replaceAll('"', '\\"');

  /// Envoi d'un fichier, tolérant aux messages parasites (remplace uploadScript du SDK).
  Future<void> _upload(BrilliantDevice f, String name, String contents) async {
    for (var attempt = 1;; attempt++) {
      try {
        await _cmd(f, 'f=frame.file.open("$name","w")');
        final max = (f.maxStringLength ?? 200) - 32;
        final buf = StringBuffer();
        var len = 0;
        Future<void> flush() async {
          if (buf.isEmpty) return;
          await _cmd(f, "f:write('$buf')");
          buf.clear();
          len = 0;
        }

        for (final r in contents.runes) {
          final e = _luaEscape(String.fromCharCode(r));
          final n = utf8.encode(e).length;
          if (len + n > max) await flush();
          buf.write(e);
          len += n;
        }
        await flush();
        await _cmd(f, 'f:close()');
        return;
      } catch (e) {
        if (attempt >= 3) rethrow;
        note(t('↻ Envoi de $name : nouvel essai ($e)', '↻ Sending $name: retrying ($e)'));
        await f.sendBreakSignal();
        await Future.delayed(const Duration(milliseconds: 600));
        try {
          await _cmd(f, 'pcall(function() f:close() end)', timeout: const Duration(seconds: 4));
        } catch (_) {}
      }
    }
  }

  /// Remet la liaison à zéro après un échec (pour que la reconnexion automatique reprenne).
  Future<void> _resetLink() async {
    if (currentState == ApplicationState.running || currentState == ApplicationState.disconnected) return;
    try {
      await disconnectFrame().timeout(const Duration(seconds: 5));
    } catch (_) {}
    glasses.detach();
    _startStep = '';
    if (mounted) setState(() => currentState = ApplicationState.disconnected);
  }

  void _onLost() {
    if (!glasses.connected) return;
    note(t('📴 Lunettes déconnectées', '📴 Glasses disconnected'));
    final a = _active;
    _active = null;
    glasses.detach();
    if (a != null) unawaited(a.exit().catchError((Object _) {}));
    refresh();
  }

  // ------------------------------------------------------------ cycle de vie lunettes

  @override
  Future<void> run() async {
    if (frame!.type != BrilliantDeviceType.halo) note(t('⚠️ Hola est faite pour les lunettes Halo', '⚠️ Hola is made for Halo glasses'));
    glasses.attach(frame!);
    setState(() => currentState = ApplicationState.running);
    await _dataSubs?.cancel();
    _dataSubs = frame!.dataResponse.listen(_onData);
    await _printSubs?.cancel();
    _printSubs = frame!.stringResponse.listen((s) {
      if (s.startsWith('cache:')) {
        glasses.cache.clear(); // les lunettes ont perdu un dessin : on renverra tout
        glasses.forgetShown();
      }
      note('lunettes : $s');
    });
    note(t('✅ Lunettes connectées', '✅ Glasses connected'));
    _linkError = '';
    unawaited(glasses.sound(sndPowerup));
    unawaited(glasses.sleepAfter(sleepSecs, degrees: wakeDegrees));
    unawaited(timer.resync());
    final again = _lastModule;
    if (resumeLast && again != null) {
      await openModule(again);
    } else if (startOnHome) {
      await showHome();
    } else {
      await backToMenu();
    }
    unawaited(_updateWidget());
  }

  @override
  Future<void> cancel() async {
    setState(() => currentState = ApplicationState.canceling);
    try {
      final a = _active;
      _active = null;
      if (a != null) await a.exit();
      await glasses.mode(tilt: false);
      await glasses.clear();
    } catch (e) {
      _log.warning('cancel: $e');
    } finally {
      await _dataSubs?.cancel();
      _dataSubs = null;
      await _printSubs?.cancel();
      _printSubs = null;
      if (mounted) setState(() => currentState = ApplicationState.ready);
    }
  }

  /// Son du micro (lunettes ou téléphone), PCM 16 bits 16 kHz.
  void _onAudio(List<int> pcm) {
    final test = _micTest;
    if (test != null) {
      test.add(pcm);
    } else if (voice.listener != null) {
      voice.detector.feedBytes(pcm);
    }
  }

  // ---------------------------------------------------------------- micro du téléphone
  static const _phoneMic = EventChannel('fr.halonotifications/phonemic');
  bool usePhoneMic = false;
  StreamSubscription? _phoneMicSub;

  Future<void> _phoneListen(bool on) async {
    if (on) {
      if (_phoneMicSub != null) return;
      final ok = await native.invokeMethod<bool>('hasPermission', {'name': 'mic'}) ?? false;
      if (!ok) {
        note(t('⚠️ Autorise le micro du téléphone dans les réglages de Hola', '⚠️ Allow the phone microphone in Hola’s settings'));
        return;
      }
      _phoneMicSub = _phoneMic.receiveBroadcastStream().listen((b) => _onAudio(b as Uint8List), onError: (Object e) => note('⚠️ Micro : $e'));
      _active?.onMicState(1);
    } else {
      await _phoneMicSub?.cancel();
      _phoneMicSub = null;
      if (voice.listener != null) voice.detector.flush();
      _active?.onMicState(0);
    }
  }

  Future<void> _setPhoneMic(bool on) async {
    if (on) {
      await native.invokeMethod('askPermission', {'name': 'mic'});
      for (var i = 0; i < 20; i++) {
        if (await native.invokeMethod<bool>('hasPermission', {'name': 'mic'}) == true) break;
        await Future.delayed(const Duration(milliseconds: 600));
      }
    }
    // l'écoute en cours passe d'un micro à l'autre
    final wasListening = _phoneMicSub != null;
    if (!on) await _phoneListen(false);
    setState(() => usePhoneMic = on);
    await prefs.setBool('phoneMic', on);
    glasses.micOverride = on ? _phoneListen : null;
    await native.invokeMethod('micService', {'on': on});
    if (running) _redrawGlasses();
    if (on && wasListening) await _phoneListen(true);
    if (running && _active != null) {
      // relance l'écoute du mode en cours sur le bon micro
      final a = _active!;
      await a.exit();
      await a.enter();
    }
  }

  void _onData(List<int> data) {
    if (data.isEmpty) return;
    switch (data[0]) {
      case msgAudio:
        if (data.length > 1) _onAudio(data.sublist(1));
      case msgAudioEnd:
        if (voice.listener != null) voice.detector.flush();
      case msgDiagOut:
        _diag = {
          for (final kv in String.fromCharCodes(data.sublist(1)).split(';'))
            if (kv.contains('=')) kv.substring(0, kv.indexOf('=')): kv.substring(kv.indexOf('=') + 1),
        };
        _diagMs = _diagSent == null ? null : DateTime.now().difference(_diagSent!).inMilliseconds;
        _diagAt = DateTime.now();
        refresh();
      case msgBattery:
        if (data.length > 2) {
          glasses
            ..battery = data[1]
            ..charging = data[2] == 1;
          if (glasses.battery <= 10 && !glasses.charging && !_lowBattWarned) {
            _lowBattWarned = true;
            note(t('🪫 Batterie des lunettes faible : ${glasses.battery} %', '🪫 Glasses battery low: ${glasses.battery}%'));
          }
          if (glasses.battery > 20) _lowBattWarned = false;
          refresh();
        }
      case msgMic:
        if (data.length > 1) _active?.onMicState(data[1]);
      case msgInput:
        if (data.length > 1) unawaited(_onInput(data[1], fromGlasses: true));
      case msgPhotoChunk:
      case msgPhotoEnd:
        _snap.onData(data);
        (_active ?? photo).onData(data);
    }
  }

  // ------------------------------------------------------------ montre (Wear OS)

  bool _watchSeen = false; // une montre a parlé : on lui envoie l'état du menu
  bool _watchOpen = false; // l'app de la montre est à l'écran : la tête ne navigue plus
  String _watchSent = '';
  Timer? _watchTimer; // sans nouvelles de la montre (app fermée brutalement) : la tête reprend la main

  /// La tête navigue seulement si le réglage le permet et que la montre n'est pas en main.
  void _applyTilt() => unawaited(glasses.setTiltAllowed(tiltNav && !_watchOpen));

  /// Commande de la montre : lunette rotative, glissements, toucher, touche Retour.
  Future<void> _onWatch(String cmd) async {
    _watchSeen = true;
    final open = cmd != 'bye';
    _watchTimer?.cancel();
    if (open) {
      _watchTimer = Timer(const Duration(minutes: 3), () {
        _watchOpen = false;
        _applyTilt();
      });
    }
    if (open != _watchOpen) {
      _watchOpen = open;
      _applyTilt();
    }
    const kinds = {'prev': inUp, 'next': inDown, 'ok': inClick, 'long': inLong, 'double': inDouble, 'back': inTriple};
    final k = kinds[cmd];
    if (k != null && running) {
      glasses.forgetShown(); // l'écran repart même identique (réveille les lunettes en veille)
      await _onInput(k, fromWatch: true);
    }
    if (open) _sendWatchStatus(force: true);
  }

  static Map<String, Object> _watchItem(String title, PixelArt icon, int color) =>
      {'t': title, 'i': icon.rows, 'c': HaloColor.rgb(color)};

  /// Ce que la montre affiche (JSON) : le même anneau de pictos que dans les lunettes.
  String get _watchState {
    final back = t('Retour', 'Back');
    Map<String, Object?> st;
    if (!running) {
      st = {'screen': 'off', 'title': t('Lunettes', 'Glasses'), 'sub': t('non connectées', 'not connected')};
    } else if (_active case final a?) {
      st = {
        'screen': 'module',
        'title': a.title,
        'sub': a.tagline,
        'items': [_watchItem(a.title, a.icon, a.haloColor)],
        'index': 0,
        'hint': t('◀ ▶ pages · toucher = clic', '◀ ▶ pages · tap = click'),
        'back': t('Menu', 'Menu'),
      };
    } else if (_onHome) {
      st = {
        'screen': 'home',
        'title': t('Accueil', 'Home'),
        'sub': t('toucher = menu', 'tap = menu'),
        'items': [_watchItem('Hola', PxIcons.home, HaloColor.skyblue)],
        'index': 0,
        'back': back,
      };
    } else if (menuCats && _cat == null) {
      final l = menuCatList;
      final i = l.isEmpty ? 0 : _catIndex.clamp(0, l.length - 1);
      st = {
        'screen': 'cats',
        'title': l.isEmpty ? 'Menu' : l[i].title,
        'sub': l.isEmpty ? '' : modsOf(l[i]).map((m) => m.title).join(' · '),
        'pos': '${i + 1}/${l.length}',
        'items': [for (final c in l) _watchItem(c.title, c.icon, c.color)],
        'index': i,
        'back': t('Accueil', 'Home'),
      };
    } else {
      final l = _menuList;
      final i = l.isEmpty ? 0 : _menuIndex.clamp(0, l.length - 1);
      final cat = menuCats ? _cat : null;
      st = {
        'screen': 'menu',
        'title': l.isEmpty ? 'Menu' : l[i].title,
        'sub': l.isEmpty ? '' : l[i].tagline,
        'pos': '${cat != null ? '${cat.title} · ' : ''}${i + 1}/${l.length}',
        'items': [for (final m in l) _watchItem(m.title, m.icon, m.haloColor)],
        'index': i,
        'back': cat != null ? t('Catégories', 'Categories') : t('Accueil', 'Home'),
      };
    }
    st['tilt'] = glasses.tiltAllowed;
    return jsonEncode(st);
  }

  void _sendWatchStatus({bool force = false}) {
    if (!_watchOpen && !force) return;
    final s = _watchState;
    if (!force && s == _watchSent) return;
    _watchSent = s;
    unawaited(native.invokeMethod('watchStatus', s).catchError((_) => null));
  }

  Future<void> _onInput(int kind, {bool fromWatch = false, bool fromGlasses = false}) async {
    var k = kind;
    if (fromGlasses && (k == inUp || k == inDown)) {
      if (!glasses.tiltAllowed) return; // tête coupée (réglage ou montre en main)
      if (tiltInvert) k = k == inUp ? inDown : inUp;
    }
    if (await glasses.wakeMic()) note(t('🎙 Micro rallumé', '🎙 Mic back on'));
    if (k == inWake) {
      await glasses.resend();
      return;
    }
    if (_micTest != null) return;
    if (calls.takeInput(k)) return;
    if (k == inTriple) {
      // mode -> menu ; menu -> accueil ; accueil -> menu
      if (_active != null) {
        await backToMenu();
      } else if (_onHome) {
        _cat = null; // depuis l'accueil : la liste des catégories
        await backToMenu();
      } else if (menuCats && _cat != null) {
        _cat = null; // sous-menu -> catégories
        unawaited(glasses.sound(sndBlip));
        await _showMenu();
      } else {
        await showHome();
      }
      return;
    }
    final a = _active;
    if (a == null && _onHome) {
      if (k == inLong) {
        await _setDnd(!dndManual);
        unawaited(glasses.sound(sndBlip, always: true));
      } else if (k == inClick) {
        await backToMenu();
      } else {
        await showHome();
      }
      return;
    }
    if (a == null) {
      // dans le menu
      final atCats = menuCats && _cat == null;
      final n = atCats ? menuCatList.length : _menuList.length;
      switch (k) {
        case inUp:
        case inDown:
          final d = k == inUp ? -1 : 1;
          if (atCats) {
            _catIndex = (_catIndex + d + n) % n;
          } else {
            _menuIndex = (_menuIndex + d + n) % n;
          }
          unawaited(glasses.sound(sndBlip));
          await _showMenu();
        case inClick:
          if (atCats) {
            _cat = menuCatList[_catIndex.clamp(0, n - 1)];
            _menuIndex = 0;
            unawaited(glasses.sound(sndPickup));
            await _showMenu();
          } else {
            await openModule(_menuList[_menuIndex.clamp(0, n - 1)]);
          }
        case inDouble:
        case inTap:
          await _showMenu();
      }
      refresh();
      return;
    }
    await a.onInput(k);
  }

  // ------------------------------------------------------------ menu et modules

  @override
  Future<void> openModule(HaloModule m) async {
    if (!running) {
      _page = m;
      refresh();
      return;
    }
    final old = _active;
    if (old == m) {
      await m.redraw();
      return;
    }
    _active = null;
    if (old != null) await old.exit();
    _active = m;
    _onHome = false;
    usage[m.id] = (usage[m.id] ?? 0) + 1;
    unawaited(prefs.setString('usage', jsonEncode(usage)));
    glasses.tag = m.id;
    _lastModule = m;
    _focus(m);
    await prefs.setString('lastModule', m.id);
    refresh();
    note('▶ ${m.title}');
    await glasses.mode(tilt: m.usesTilt, threshold: tiltThreshold, camera: m.usesCamera);
    unawaited(glasses.sound(sndPickup));
    try {
      await m.enter();
    } catch (e) {
      note('⚠️ ${m.title} : $e');
    }
    refresh();
  }

  @override
  Future<void> backToMenu() async {
    final old = _active;
    _active = null;
    _onHome = false;
    glasses.tag = 'menu';
    if (old != null) {
      _focus(old);
      await old.exit();
      note('◀ Menu');
    }
    await prefs.remove('lastModule');
    _lastModule = null;
    refresh();
    if (!running) return;
    await glasses.mode(tilt: true, threshold: tiltThreshold);
    await glasses.status(stNone);
    await _showMenu();
  }

  // ------------------------------------------------------------ accueil des lunettes

  bool _onHome = false;
  bool startOnHome = true;
  int _phoneBattery = -1;

  static const _days = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
  static const _daysEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];
  static const _monthsEn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// Ce qui tourne en fond, en petites icônes (comme la barre d'état d'un téléphone).
  List<(PixelArt, String, int)> get _background {
    final out = <(PixelArt, String, int)>[];
    String mmss(int s) => s >= 3600 ? '${s ~/ 3600}h${((s ~/ 60) % 60).toString().padLeft(2, '0')}' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    if (notifs.unread > 0) out.add((PxIcons.bell, '${notifs.unread}', HaloColor.yellow));
    final missed = calls.recent.where((c) => !c.answered && DateTime.now().difference(c.time).inHours < 12).length;
    if (missed > 0) out.add((PxIcons.phone, '$missed', HaloColor.red));
    if (timer.running || timer.extras.isNotEmpty) {
      var soon = timer.running ? timer.left : null;
      for (final e in timer.extras) {
        if (soon == null || e.left < soon) soon = e.left;
      }
      out.add((PxIcons.rocket, mmss(soon ?? 0), HaloColor.skyblue));
    }
    if (gps.navigating) out.add((PxIcons.gps, gps.step?.distance ?? '', HaloColor.green));
    if (music.track?.playing == true) out.add((PxIcons.music, '', HaloColor.pink));
    final ev = agenda.next;
    if (ev != null && !ev.allDay && ev.begin.difference(DateTime.now()).inMinutes.abs() < 120) {
      out.add((PxIcons.calendar, '${ev.begin.hour}:${ev.begin.minute.toString().padLeft(2, '0')}', HaloColor.red));
    }
    if (checklist.left > 0 && _active == null) out.add((PxIcons.cart, '${checklist.left}', HaloColor.yellow));
    return out;
  }

  /// Écran d'accueil des lunettes : l'heure, les batteries, et ce qui tourne en fond.
  Future<void> showHome() async {
    _onHome = true;
    glasses.tag = 'home';
    try {
      _phoneBattery = await native.invokeMethod<int>('phoneBattery') ?? -1;
    } catch (_) {}
    if (!running) return;
    await glasses.mode(tilt: false);
    final now = DateTime.now();
    final hm = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final date = I18n.en
        ? '${_daysEn[now.weekday - 1]} ${_monthsEn[now.month - 1]} ${now.day}'
        : '${_days[now.weekday - 1]} ${now.day} ${_months[now.month - 1]}';
    final bg = _background.take(5).toList();
    final arts = <Art>[];
    final labels = <Label>[
      Label(hm, 128, 58, HaloColor.white, 48, font: HaloFont.arcade),
      Label(date, 128, 118, HaloColor.grey, 15),
    ];
    if (quiet) arts.add(Art(PxIcons.moon, 112, 14, scale: 2));
    // batteries
    final gb = glasses.battery;
    final batt = [
      if (gb >= 0) t('lunettes ${gb} %', 'glasses $gb%'),
      if (_phoneBattery >= 0) t('tél. $_phoneBattery %', 'phone $_phoneBattery%'),
    ].join('  ·  ');
    if (batt.isNotEmpty) labels.add(Label(batt, 128, 144, gb >= 0 && gb <= 15 ? HaloColor.red : HaloColor.green, 13, maxWidth: 210));
    // icônes des apps en fond
    const y = 172;
    final step = 40;
    final x0 = 128 - (bg.length * step) ~/ 2 + 4;
    for (var i = 0; i < bg.length; i++) {
      final (art, text, color) = bg[i];
      arts.add(Art(art, x0 + i * step, y, scale: 2));
      if (text.isNotEmpty) labels.add(Label(text, x0 + i * step + 16, y + 34, color, 11, maxWidth: 40));
    }
    await glasses.show(
      const [],
      arcs: [Arc(0, 358, HaloColor.grey, r: 122, thickness: 1), Arc(330, 30, HaloColor.yellow, r: 122, thickness: 3)],
      arts: arts,
      labels: labels,
    );
  }

  // ------------------------------------------------------------ widget du téléphone

  String _widgetLast = '';
  Future<void> _updateWidget() async {
    final title = running && glasses.battery >= 0 ? t('Hola · lunettes ${glasses.battery} %', 'Hola · glasses ${glasses.battery}%') : 'Hola';
    final line = !running
        ? t('Lunettes pas connectées', 'Glasses not connected')
        : (_active?.title ?? (_onHome ? t('Accueil', 'Home') : 'Menu')) +
            (timer.running ? ' · ⏱ ${timer.left ~/ 60}:${(timer.left % 60).toString().padLeft(2, '0')}' : '');
    final sig = '$title|$line';
    if (sig == _widgetLast) return;
    _widgetLast = sig;
    try {
      await native.invokeMethod('updateWidget', {'title': title, 'line': line});
    } catch (_) {}
  }

  // ------------------------------------------------------------ santé

  Map<String, String> _diag = {};
  DateTime? _diagAt, _diagSent;
  int? _diagMs;
  bool _healthOpen = false, _healthBusy = false;
  final _snap = PhotoSnap();
  String _camResult = '';
  int micNapMin = 2;
  String customWords = '';

  Future<void> _runHealth() async {
    setState(() => _healthBusy = true);
    await notifs.checkAccess();
    if (running) {
      _diagSent = DateTime.now();
      await glasses.requestDiag();
      for (var i = 0; i < 20 && (_diagAt == null || _diagAt!.isBefore(_diagSent!)); i++) {
        await Future.delayed(const Duration(milliseconds: 150));
      }
    }
    try {
      _perms = {
        for (final p in ['calendar', 'mic']) p: await native.invokeMethod<bool>('hasPermission', {'name': p}) ?? false,
      };
    } catch (_) {}
    if (mounted) setState(() => _healthBusy = false);
  }

  Map<String, bool> _perms = {};

  Future<void> _testCamera() async {
    if (!running || _snap.busy) return;
    setState(() => _camResult = t('Photo en cours…', 'Taking a photo…'));
    await glasses.mode(tilt: false, camera: true);
    await Future.delayed(const Duration(milliseconds: 600));
    final sw = Stopwatch()..start();
    final jpeg = await _snap.take(glasses, quality: 2, timeout: const Duration(seconds: 20));
    setState(() => _camResult = jpeg == null
        ? t('Aucune photo reçue en 20 s', 'No photo received within 20 s')
        : t('Photo reçue : ${(jpeg.length / 1024).toStringAsFixed(0)} Ko en ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
            'Photo received: ${(jpeg.length / 1024).toStringAsFixed(0)} KB in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s'));
    final a = _active;
    await glasses.mode(tilt: a == null ? !_onHome : a.usesTilt, threshold: tiltThreshold, camera: a?.usesCamera ?? false);
  }

  List<HealthItem> _healthItems() {
    final d = _diag;
    final fresh = _diagAt != null && DateTime.now().difference(_diagAt!).inMinutes < 5;
    final gl = t('Lunettes', 'Glasses'), ph = t('Téléphone', 'Phone'), ai = t('IA et voix', 'AI and voice');
    Health okIf(bool b, {bool warn = false}) => b ? Health.ok : (warn ? Health.warn : Health.bad);
    final mem = int.tryParse(d['mem'] ?? '');
    final imu = d['imu'] ?? '';
    final bat = glasses.battery;
    return [
      HealthItem(gl, t('Connexion Bluetooth', 'Bluetooth link'), okIf(running), running ? t('connectées', 'connected') : t('pas connectées', 'not connected'),
          weight: 3, fix: t('Allume les lunettes et ferme l’app Noa.', 'Turn on the glasses and close the Noa app.')),
      if (running)
        HealthItem(gl, t('Réponse des lunettes', 'Glasses response'), !fresh ? Health.bad : okIf((_diagMs ?? 9999) < 1500, warn: true),
            !fresh ? t('pas de réponse', 'no answer') : '${_diagMs ?? '?'} ms',
            weight: 2, fix: t('Redémarre les lunettes.', 'Restart the glasses.')),
      if (fresh) HealthItem(gl, 'Firmware', Health.ok, '${d['fw'] ?? '?'} · ${d['hw'] ?? '?'}'),
      HealthItem(gl, t('Batterie', 'Battery'), bat < 0 ? Health.unknown : (bat <= 10 ? Health.bad : (bat <= 25 ? Health.warn : Health.ok)),
          bat < 0 ? '—' : '$bat %${glasses.charging ? t(' · en charge', ' · charging') : ''}',
          fix: t('Recharge les lunettes.', 'Charge the glasses.')),
      if (fresh) ...[
        HealthItem(gl, t('Mémoire Lua', 'Lua memory'), mem == null ? Health.unknown : (mem > 400 ? Health.warn : Health.ok), mem == null ? '?' : '$mem Ko',
            fix: t('Beaucoup de mémoire utilisée : reconnecte les lunettes.', 'Lots of memory in use: reconnect the glasses.')),
        HealthItem(gl, t('Capteur de mouvement', 'Motion sensor'), okIf(imu != 'err' && imu.isNotEmpty), imu == 'err' ? t('erreur', 'error') : t('tangage, roulis : $imu', 'pitch, roll: $imu')),
        HealthItem(gl, t('Caméra', 'Camera'), okIf(d['cam'] == '1'), _camResult.isNotEmpty ? _camResult : (d['cam'] == '1' ? t('présente', 'present') : t('absente', 'missing'))),
        HealthItem(gl, t('Micro', 'Microphone'), okIf(d['mic'] == '1'), d['micon'] == '1' ? t('en écoute', 'listening') : t('prêt', 'ready')),
        HealthItem(gl, t('Haut-parleurs', 'Speakers'), okIf(d['spk'] == '1' || d['snd'] == '1'), d['spk'] == '1' ? t('prêts', 'ready') : t('sons seulement', 'beeps only')),
        HealthItem(gl, t('Écran', 'Display'), okIf(d['disp'] == '1'), d['asleep'] == '1' ? t('en veille', 'asleep') : t('allumé', 'on')),
        HealthItem(gl, t('Dessins en cache', 'Cached drawings'), Health.ok, '${d['cache'] ?? 0} · ${glasses.stats.screens} ${t('écrans', 'screens')}, ${glasses.stats.skipped} ${t('évités', 'skipped')}'),
        HealthItem(gl, t('Démarrage', 'Startup'), Health.ok, '${(_startMs / 1000).toStringAsFixed(1)} s${_uploadSkipped ? t(' (app déjà à jour)', ' (app up to date)') : ''}'),
      ],
      HealthItem(ph, t('Accès aux notifications', 'Notification access'), okIf(notifs.access), notifs.access ? t('autorisé', 'allowed') : t('refusé', 'denied'),
          weight: 2, fix: t('Notifs, GPS, Appels et Musique en ont besoin : mode Notifs › Autoriser.', 'Notifs, GPS, Calls and Music need it: Notifs mode › Allow.')),
      HealthItem(ph, t('Micro du téléphone', 'Phone microphone'), _perms['mic'] == true ? Health.ok : (usePhoneMic ? Health.bad : Health.unknown),
          _perms['mic'] == true ? t('autorisé', 'allowed') : t('non autorisé', 'not allowed'), fix: t('Réglages › Micro › Téléphone.', 'Settings › Microphone › Phone.')),
      HealthItem(ph, t('Agenda', 'Calendar'), _perms['calendar'] == true ? Health.ok : (hidden.contains('agenda') ? Health.unknown : Health.warn),
          _perms['calendar'] == true ? t('autorisé', 'allowed') : t('non autorisé', 'not allowed'), fix: t('Mode Agenda › Autoriser l’agenda.', 'Agenda mode › Allow calendar.')),
      HealthItem(ph, t('Position', 'Location'), gps.locationOk ? Health.ok : Health.unknown, gps.locationOk ? t('autorisée', 'allowed') : t('pas encore demandée', 'not asked yet')),
      HealthItem(ph, t('Mémoire chiffrée', 'Encrypted memory'), okIf(memory.store.error.isEmpty, warn: true),
          memory.store.error.isEmpty ? '${memory.store.people.length} ${t('pers.', 'people')} · ${(memory.store.bytesOnDisk / 1024).toStringAsFixed(0)} Ko' : memory.store.error),
      HealthItem(ph, t('Dernier plantage', 'Last crash'), _crash.isEmpty ? Health.ok : Health.warn, _crash.isEmpty ? t('aucun', 'none') : t('voir l’accueil', 'see home')),
      HealthItem(ph, 'Hola', Health.ok, 'v$appVersion'),
      HealthItem(ai, t('Reconnaissance vocale', 'Speech recognition'), voice.asrReady ? Health.ok : Health.unknown,
          voice.asrReady ? (voice.asr?.kind ?? 'ok') : t('pas encore chargée', 'not loaded yet'), fix: t('Elle se charge à l’ouverture de Traduction, Sous-titres…', 'It loads when you open Translate, Subtitles…')),
      HealthItem(ai, 'Gemini Nano', voice.nanoReady ? Health.ok : (voice.nanoState.contains('erreur') || voice.nanoState.contains('error') ? Health.bad : Health.warn), voice.nanoState,
          weight: 2, fix: t('Nécessaire pour la Mémoire et le Bullshit-o-mètre : Pixel récent ou Galaxy S24+.', 'Needed for Memory and Bullshit-o-meter: recent Pixel or Galaxy S24+.')),
      HealthItem(ai, t('Traduction hors ligne', 'Offline translation'), voice.translatorReady ? Health.ok : Health.unknown, voice.translatorReady ? t('prête', 'ready') : t('se prépare au besoin', 'prepared when needed')),
      HealthItem(ai, t('Voix de lecture', 'Text to speech'), voice.ttsReady ? Health.ok : Health.unknown, voice.ttsReady ? t('prête', 'ready') : t('se prépare au besoin', 'prepared when needed')),
      HealthItem(ai, t('Micro utilisé', 'Mic in use'), Health.ok, usePhoneMic ? t('téléphone', 'phone') : t('lunettes', 'glasses')),
      if (_micResult.isNotEmpty) HealthItem(ai, t('Test du micro', 'Mic test'), _micResult.contains('Il manque') || _micResult.contains('missing') || _micResult.contains('sature') || _micResult.contains('clipping') ? Health.warn : Health.ok, _micResult.split('\n').first),
    ];
  }

  /// Menu des lunettes : le mode choisi en grand au centre, les autres en
  /// petit tout autour de l'anneau (ils tournent quand on penche la tête).
  Future<void> _showMenu() {
    glasses.tag = 'menu';
    if (menuCats && _cat != null && modsOf(_cat!).isEmpty) _cat = null;
    if (menuCats && _cat == null) return _showCats();
    final menu = _menuList;
    final inCat = menuCats ? _cat : null;
    final n = menu.length;
    _menuIndex = _menuIndex.clamp(0, n - 1);
    final cur = menu[_menuIndex];
    final arts = <Art>[Art(cur.icon, 96, 50, scale: 4)];
    for (var i = 1; i < n; i++) {
      final m = menu[(_menuIndex + i) % n];
      final a = (i * 360 / n) * math.pi / 180;
      const r = 96.0;
      final cx = 128 + r * math.sin(a), cy = 128 - r * math.cos(a);
      final s = m.icon.width * 2;
      arts.add(Art(m.icon, (cx - s / 2).round(), (cy - s / 2).round(), scale: 2));
    }
    return glasses.show(
      const [],
      arcs: haloRing(cur.haloColor, at: 0, span: 64),
      arts: arts,
      shapes: sparkles(0, color: cur.haloColor),
      labels: [
        Label(cur.title, 128, 124, HaloColor.white, 24, font: HaloFont.arcade),
        Label(cur.tagline, 128, 156, HaloColor.grey, 13, maxWidth: 142),
        if (inCat != null)
          Label('${inCat.title} · ${_menuIndex + 1}/$n', 128, 180, inCat.color, 11, maxWidth: 120)
        else if (glasses.battery >= 0)
          Label('${glasses.battery} %', 128, 178, glasses.battery <= 15 ? HaloColor.red : HaloColor.green, 11, maxWidth: 60),
      ],
    );
  }

  /// Premier niveau : les catégories (Favoris, Parler, Voir, Ma journée, Dehors).
  Future<void> _showCats() {
    final list = menuCatList;
    final n = list.length;
    _catIndex = _catIndex.clamp(0, n - 1);
    final cur = list[_catIndex];
    final arts = <Art>[Art(cur.icon, 96, 50, scale: 4)];
    for (var i = 1; i < n; i++) {
      final c = list[(_catIndex + i) % n];
      final a = (i * 360 / n) * math.pi / 180;
      const r = 96.0;
      final cx = 128 + r * math.sin(a), cy = 128 - r * math.cos(a);
      final sz = c.icon.width * 2;
      arts.add(Art(c.icon, (cx - sz / 2).round(), (cy - sz / 2).round(), scale: 2));
    }
    final mods = modsOf(cur);
    return glasses.show(
      const [],
      arcs: haloRing(cur.color, at: 0, span: 64),
      arts: arts,
      shapes: sparkles(0, color: cur.color),
      labels: [
        Label(cur.title, 128, 124, HaloColor.white, 24, font: HaloFont.arcade),
        Label(mods.map((m) => m.title).join(' · '), 128, 156, HaloColor.grey, 12, maxWidth: 150),
        if (glasses.battery >= 0)
          Label('${glasses.battery} %', 128, 194, glasses.battery <= 15 ? HaloColor.red : HaloColor.green, 11, maxWidth: 60),
      ],
    );
  }

  Future<void> _saveSettings() async {
    await prefs.setBool('soundOn', glasses.soundOn);
    await prefs.setBool('beeps', glasses.beeps);
    await prefs.setInt('masterVolume', glasses.volume);
    await prefs.setInt('ear', glasses.ear.index);
    await prefs.setBool('antiBuzz', glasses.antiBuzz);
    await prefs.setBool('readableFont', HaloFonts.readable);
    await prefs.setBool('smoothText', HaloFonts.smooth);
    await prefs.setInt('tiltThreshold', tiltThreshold);
    await prefs.setBool('tiltInvert', tiltInvert);
    await prefs.setBool('tiltNav', tiltNav);
    await prefs.setBool('resumeLast', resumeLast);
    await prefs.setInt('sleepSecs', sleepSecs);
    await prefs.setBool('dndSchedule', dndSchedule);
    await prefs.setInt('dndFrom', dndFrom);
    await prefs.setInt('dndTo', dndTo);
    await prefs.setInt('wakeDegrees', wakeDegrees);
  }

  Future<void> _setLanguage(String lang) async {
    if (I18n.lang == lang) return;
    setState(() => I18n.lang = lang);
    await prefs.setString('appLang', lang);
    translate.languageChanged();
    _redrawGlasses();
  }

  Future<void> _disconnect() async {
    await cancel();
    await disconnectFrame();
    _onLost();
  }

  @override
  Future<void> redrawCurrent() async {
    if (!running) return;
    final a = _active;
    if (a == null) {
      await (_onHome ? showHome() : _showMenu());
    } else {
      await a.redraw();
    }
  }

  void _redrawGlasses() {
    if (!running) return;
    final a = _active;
    if (a == null) {
      unawaited(_showMenu());
    } else {
      unawaited(a.redraw());
    }
  }

  void _audioChanged() {
    glasses.applyAudio();
    refresh();
    _saveSettings();
  }

  bool _testing = false;

  Future<void> _testSound() async {
    if (_testing || !running) return;
    setState(() => _testing = true);
    try {
      await voice.prepareTts(I18n.lang);
      final (audio, rate) = await voice.tts.synthesize(
          t('Bonjour ! Voici le son des lunettes.', 'Hello! This is how the glasses sound.'),
          voice: translate.voiceName,
          lang: I18n.lang);
      await glasses.speaker?.play(audio, rate);
    } catch (e) {
      note('⚠️ ${t('Test du son', 'Sound test')} : $e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  /// Enregistre 5 s avec le micro des lunettes, mesure le niveau et le rejoue sur le téléphone.
  Future<void> _testMic() async {
    if (!running || _micTest != null) return;
    if (_active != null) await backToMenu();
    setState(() {
      _micTest = BytesBuilder(copy: false);
      _micResult = t('Parle normalement pendant 5 secondes…', 'Speak normally for 5 seconds…');
    });
    await glasses.listen(true, gain: _micGainTest);
    await Future.delayed(const Duration(seconds: 5));
    await glasses.listen(false);
    await Future.delayed(const Duration(milliseconds: 400));
    final bytes = _micTest!.takeBytes();
    _micTest = null;
    final n = bytes.length ~/ 2;
    if (n < 1600) {
      setState(() => _micResult = t('Presque rien reçu des lunettes (${bytes.length} octets) : le son se perd en route.',
          'Almost nothing received from the glasses (${bytes.length} bytes): audio is getting lost.'));
      return;
    }
    final v = ByteData.sublistView(bytes);
    var sum = 0.0, peak = 0, clip = 0;
    for (var i = 0; i < n; i++) {
      final x = v.getInt16(i * 2, Endian.little);
      final a = x.abs();
      sum += x * x.toDouble();
      if (a > peak) peak = a;
      if (a > 32000) clip++;
    }
    final rms = math.sqrt(sum / n);
    final db = rms <= 0 ? -99.0 : 20 * math.log(rms / 32768) / math.ln10;
    final secs = n / micRate;
    final clipPct = 100 * clip / n;
    String verdict;
    if (secs < 4.2) {
      verdict = t('Il manque ${(5 - secs).toStringAsFixed(1)} s de son : la liaison Bluetooth perd des morceaux, d’où des mots mal compris.',
          '${(5 - secs).toStringAsFixed(1)} s of audio missing: the Bluetooth link drops chunks, hence misheard words.');
    } else if (clipPct > 0.5) {
      verdict = t('Le son sature : baisse le gain du micro.', 'Audio is clipping: lower the mic gain.');
    } else if (db < -42) {
      verdict = t('Le son est faible : monte le gain du micro ou rapproche-toi.', 'Audio is quiet: raise the mic gain or get closer.');
    } else {
      verdict = t('Niveau correct.', 'Level looks fine.');
    }
    setState(() => _micResult = t(
        '${secs.toStringAsFixed(1)} s reçues · niveau ${db.toStringAsFixed(0)} dB · saturation ${clipPct.toStringAsFixed(1)} %\n$verdict\nRéécoute sur le téléphone…',
        '${secs.toStringAsFixed(1)} s received · level ${db.toStringAsFixed(0)} dB · clipping ${clipPct.toStringAsFixed(1)}%\n$verdict\nPlaying it back on the phone…'));
    try {
      await native.invokeMethod('playPcm', {'pcm': bytes, 'rate': micRate});
    } catch (e) {
      note('⚠️ $e');
    }
  }

  void _openUrl(String url) => native.invokeMethod('openUrl', {'url': url});

  void _coffee(BuildContext context) {
    if (About.coffeeUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('Le lien arrive bientôt ☕', 'Link coming soon ☕'))));
      return;
    }
    _openUrl(About.coffeeUrl);
  }

  // ------------------------------------------------------------ interface du téléphone

  String get _stateText => switch (currentState) {
        ApplicationState.running =>
          _active == null ? t('Connectées · menu', 'Connected · menu') : t('Connectées · ${_active!.title}', 'Connected · ${_active!.title}'),
        ApplicationState.scanning => t('Je cherche tes lunettes…', 'Looking for your glasses…'),
        ApplicationState.connecting => t('Connexion…', 'Connecting…'),
        ApplicationState.starting => t('J’envoie l’app aux lunettes… $_startStep', 'Sending the app to the glasses… $_startStep'),
        ApplicationState.disconnected => t('Lunettes pas connectées', 'Glasses not connected'),
        _ => currentState.name,
      };

  String get _mascotLine {
    if (!running && _glassesError.isNotEmpty) {
      return t('Les lunettes affichent une erreur de leur app de démarrage : « $_glassesError ». Touche « Réparer » pour la retirer (l’app Noa la remettra si tu la rouvres).',
          'The glasses show an error from their start-up app: “$_glassesError”. Tap “Repair” to remove it (the Noa app will put it back if you open it again).');
    }
    if (!running && _linkError.isNotEmpty) {
      return t('Oups, la connexion a coincé (« $_linkError »). Je réessaie toute seule.', 'Oops, the connection got stuck (“$_linkError”). I’m retrying.');
    }
    if (!running) return t('Allume tes lunettes, je m’occupe du reste !', 'Turn on your glasses, I’ll do the rest!');
    final a = _active;
    if (a == null) return t('Penche la tête pour choisir, un clic pour valider.', 'Tilt your head to choose, one click to confirm.');
    return '${a.tagline} ${t('Trois clics pour revenir au menu.', 'Three clicks to go back to the menu.')}';
  }

  Widget _hero() {
    final ok = running;
    final busy = !ok && currentState != ApplicationState.disconnected;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(color: Px.dark, borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: const DotsPainter(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Pill(_stateText, dot: ok ? Px.mint : (busy ? Px.gold : Px.red)),
              const Spacer(),
              if (glasses.battery >= 0) Pill('${t('Lunettes', 'Glasses')} ${glasses.battery} %${glasses.charging ? ' ⚡' : ''}', dot: glasses.battery <= 15 ? Px.red : Px.mint),
            ]),
            const SizedBox(height: 16),
            Center(
              child: ValueListenableBuilder(
                valueListenable: glasses.mirror,
                builder: (_, im, __) => LensView(
                  image: ok ? im : null,
                  size: 210,
                  ring: ok ? Color(_active == null ? 0xFFF2B544 : _active!.tint) : const Color(0xFF2A2832),
                  placeholder: PixelArtView(ok ? Mascot.happy : Mascot.sleeping, scale: 5),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Center(child: Text(t('ce que tu vois dans les lunettes', 'what you see in your glasses'), style: Px.px(11, color: Px.onDarkSub))),
            const SizedBox(height: 14),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              PixelArtView(busy ? Mascot.listening : (ok ? Mascot.happy : Mascot.sleeping), scale: 3),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: const BoxDecoration(
                    color: Px.dark2,
                    borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(18), topRight: Radius.circular(18), bottomRight: Radius.circular(18), bottomLeft: Radius.circular(4)),
                  ),
                  child: Text(_mascotLine, style: Px.body(14, color: Px.onDark)),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(t('tête haut/bas : choisir', 'head up/down: choose'), pixel: true),
              Pill(t('1 clic : valider', '1 click: confirm'), pixel: true),
              Pill(t('3 clics : menu', '3 clicks: menu'), pixel: true),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              if (busy)
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3, color: Px.gold))
              else if (ok) ...[
                Expanded(child: PxButton(t('Menu', 'Menu'), small: true, color: Px.gold, onPressed: () {
                  _cat = null;
                  backToMenu();
                })),
                const SizedBox(width: 8),
                Expanded(child: PxButton(t('Accueil', 'Home'), small: true, color: Px.gold, onPressed: () async {
                  final a = _active;
                  if (a != null) {
                    _active = null;
                    await a.exit();
                    await prefs.remove('lastModule');
                  }
                  await showHome();
                  refresh();
                })),
                const SizedBox(width: 8),
                PxButton(t('Couper', 'Disconnect'), small: true, color: Px.dark2, onPressed: _disconnect),
              ] else ...[
                Expanded(child: PxButton(t('Connecter les lunettes', 'Connect glasses'), small: true, color: Px.gold, onPressed: _autoConnect)),
                if (_glassesError.isNotEmpty || _linkError.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  PxButton(t('Réparer', 'Repair'), small: true, color: Px.dark2, onPressed: () {
                    _repairNext = true;
                    _linkError = '';
                    _autoConnect();
                  }),
                ],
              ],
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _modeCard(HaloModule m) {
    final live = _active == m;
    final deep = Color(m.deep);
    return PxCard(
      tint: Color(m.tint),
      bold: live,
      shadow: live ? deep : null,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 10),
      onTap: () {
        setState(() {
          _page = m;
          _legal = false;
        });
        if (running) openModule(m);
      },
      child: Row(children: [
        LensView(image: glasses.lastByTag[m.id], size: 64, ring: deep.withValues(alpha: 0.4), placeholder: PixelArtView(m.icon, scale: 2)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(m.title, style: Px.title(18, color: deep))),
              if (live) ...[const SizedBox(width: 8), Sticker(t('EN COURS', 'LIVE'), bg: deep, fg: Color(m.tint), angle: -0.04)],
            ]),
            const SizedBox(height: 2),
            Text(m.subtitle, style: Px.body(13, color: deep.withValues(alpha: 0.85)), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Text(m.status.toUpperCase(), style: Px.px(11, color: deep)),
          ]),
        ),
        Icon(Icons.chevron_right_rounded, color: deep),
      ]),
    );
  }

  Widget _stat(String value, String label, PixelArt icon, Color tint) => Expanded(
        child: PxCard(
          tint: tint,
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PixelArtView(icon, scale: 2),
            const SizedBox(height: 6),
            Text(value, style: Px.title(22)),
            Text(label, style: Px.body(12, color: Px.sub), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      );

  Widget _home() {
    final tr = journal.countToday('tr');
    final bs = journal.countToday('bs', where: (e) => (e.score ?? 0) > 55);
    final ph = journal.countToday('photo');
    final wear = journal.wear[Journal.dayKey(DateTime.now())] ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_crash.isNotEmpty)
        PxCard(
          tint: const Color(0xFFFFE3E0),
          child: Material(type: MaterialType.transparency, child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(t('L’app a planté la dernière fois', 'The app crashed last time'), style: Px.title(15, color: const Color(0xFF9B2C2C))),
            children: [SelectableText(_crash, style: const TextStyle(fontSize: 11, fontFamily: 'monospace'))],
          )),
        ),
      _hero(),
      if (!menuCats) ...[
        SectionTitle(t('Modes', 'Modes'), trailing: '${menuModules.length}'),
        ...menuModules.map(_modeCard),
      ] else
        for (final c in cats.skip(1))
          if (modsOf(c).isNotEmpty) ...[
            SectionTitle(c.title, trailing: '${modsOf(c).length}'),
            ...modsOf(c).map(_modeCard),
          ],
      if (hidden.isNotEmpty)
        PxCard(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 10),
          onTap: () => setState(() => _tab = 2),
          child: Row(children: [
            const Icon(Icons.visibility_off_rounded, color: Px.sub),
            const SizedBox(width: 10),
            Expanded(
                child: Text(t('${hidden.length} mode${hidden.length > 1 ? 's' : ''} masqué${hidden.length > 1 ? 's' : ''} du menu', '${hidden.length} mode${hidden.length > 1 ? 's' : ''} hidden from the menu'),
                    style: Px.body(14, color: Px.sub))),
            Text(t('gérer', 'manage'), style: Px.body(13, bold: true, color: Px.sub)),
          ]),
        ),
      SectionTitle(t('Aujourd’hui', 'Today')),
      Row(children: [
        _stat('$tr', t('traductions', 'translations'), PxIcons.translate, const Color(0xFFE2F0FF)),
        const SizedBox(width: 8),
        _stat('$bs', t('démasqués', 'busted'), PxIcons.bullshit, const Color(0xFFFFE0EC)),
        const SizedBox(width: 8),
        _stat(wear >= 60 ? '${wear ~/ 60} h' : '$wear min', t('portées', 'worn'), PxIcons.clock, const Color(0xFFFFF1CF)),
      ]),
      const SizedBox(height: 10),
      PxCard(
        tint: const Color(0xFFFFF1CF),
        child: Row(children: [
          PixelArtView(PxIcons.star, scale: 3),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t('Défi du jour', 'Daily challenge'), style: Px.px(12, color: const Color(0xFF8A5A00))),
              const SizedBox(height: 2),
              Text(
                  ph >= 1 && bs >= 1
                      ? t('Bravo, défi réussi ! 🎉', 'Challenge done! 🎉')
                      : t('Démasque une idée reçue et prends une photo', 'Bust one myth and take one photo'),
                  style: Px.title(15)),
              const SizedBox(height: 8),
              PxProgress(((math.min(ph, 1) + math.min(bs, 1)) / 2).toDouble(), color: Px.gold, height: 8),
            ]),
          ),
        ]),
      ),
      SectionTitle(t('Son', 'Sound')),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _quick(glasses.soundOn ? t('Son activé', 'Sound on') : t('Son coupé', 'Muted'), glasses.soundOn, () {
          glasses.soundOn = !glasses.soundOn;
          _audioChanged();
        }),
        _quick(glasses.beeps ? t('Bips du menu', 'Menu beeps') : t('Bips coupés', 'Beeps off'), glasses.beeps, () {
          glasses.beeps = !glasses.beeps;
          _audioChanged();
        }),
        _quick(t('Volume ${glasses.volume}', 'Volume ${glasses.volume}'), true, () => setState(() => _tab = 2)),
      ]),
      const SizedBox(height: 20),
      _footer(),
    ]);
  }

  Widget _quick(String label, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: on ? Px.ink : Px.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? Px.ink : Px.line, width: 1.5),
          ),
          child: Text(label, style: Px.body(14, bold: true, color: on ? Px.onDark : Px.sub)),
        ),
      );

  Widget _footer() => Column(children: [
        Text(
          t('Tout est traité sur le téléphone : aucun compte, aucun token, aucune donnée envoyée.',
              'Everything runs on your phone: no account, no tokens, no data sent anywhere.'),
          style: Px.body(12, color: Px.faint),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: () => setState(() => _legal = true),
          child: Text(t('Mentions (pas si) légales · par ${About.developer}', 'Legal(ish) notice · by ${About.developer}'),
              style: Px.body(12, color: Px.sub).copyWith(decoration: TextDecoration.underline)),
        ),
      ]);

  // ---------------------------------------------------------------- journal

  Widget _journal() {
    final week = journal.week();
    final maxM = week.fold<int>(30, (a, e) => math.max(a, e.$2));
    final total = week.fold<int>(0, (a, e) => a + e.$2);
    final days = t('LMMJVSD', 'MTWTFSS');
    final byDay = <String, List<JournalEntry>>{};
    for (final e in journal.entries) {
      byDay.putIfAbsent(Journal.dayKey(e.time), () => []).add(e);
    }
    String dayTitle(String k) {
      final now = DateTime.now();
      if (k == Journal.dayKey(now)) return t('Aujourd’hui', 'Today');
      if (k == Journal.dayKey(now.subtract(const Duration(days: 1)))) return t('Hier', 'Yesterday');
      final p = k.split('-');
      return '${p[2]}/${p[1]}';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t('Journal', 'Journal'), style: Px.title(28)),
      Text(t('Ce que tes lunettes ont vécu.', 'What your glasses have been up to.'), style: Px.body(14, color: Px.sub)),
      const SizedBox(height: 14),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(t('Cette semaine', 'This week'), style: Px.title(16)),
            const Spacer(),
            Text(total >= 60 ? '${total ~/ 60} h ${total % 60} min' : '$total min', style: Px.px(12, color: Px.sub)),
          ]),
          const SizedBox(height: 14),
          SizedBox(
            height: 110,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final (d, m) in week)
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (m > 0) Text('$m', style: Px.px(10, color: Px.sub)),
                    const SizedBox(height: 3),
                    Container(
                      height: math.max(4, 76.0 * m / maxM),
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: Journal.dayKey(d) == Journal.dayKey(DateTime.now()) ? Px.gold : (m > 0 ? Px.ink : Px.line),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(days[d.weekday - 1], style: Px.px(11, color: Px.sub)),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: 4),
          Text(t('minutes avec les lunettes connectées', 'minutes with the glasses connected'), style: Px.body(12, color: Px.faint)),
        ]),
      ),
      if (journal.entries.isEmpty)
        PxCard(
          child: Row(children: [
            PixelArtView(Mascot.sleepingInk, scale: 3),
            const SizedBox(width: 14),
            Expanded(child: Text(t('Rien pour l’instant. Traduis, vérifie, photographie : tout arrivera ici.', 'Nothing yet. Translate, fact-check, take photos: it all lands here.'), style: Px.body(14, color: Px.sub))),
          ]),
        ),
      for (final k in byDay.keys.take(7)) ...[
        SectionTitle(dayTitle(k), trailing: '${byDay[k]!.length}'),
        for (final e in byDay[k]!.take(40)) _entry(e),
      ],
      const SizedBox(height: 10),
      PxCard(
        child: Material(type: MaterialType.transparency, child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(t('Journal technique', 'Technical log'), style: Px.title(15)),
          children: [for (final l in _log2.take(60)) Align(alignment: Alignment.centerLeft, child: Text(l, style: Px.body(12, color: Px.sub)))],
        )),
      ),
    ]);
  }

  Widget _entry(JournalEntry e) {
    final m = modules.firstWhere((m) => switch (e.kind) { 'tr' => m == translate, 'bs' => m == bullshit, 'photo' => m == photo, 'nav' => m == gps, 'topic' => m == topics, 'read' => m == reader, _ => m == notifs });
    String two(int n) => n.toString().padLeft(2, '0');
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 44,
          child: Column(children: [
            Text('${two(e.time.hour)}:${two(e.time.minute)}', style: Px.px(10, color: Px.sub)),
            const SizedBox(height: 4),
            Expanded(child: Container(width: 2, color: Px.line)),
          ]),
        ),
        Expanded(
          child: PxCard(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              IconBadge(m.icon, bg: Color(m.tint), size: 36, scale: 1.5),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.title, style: Px.body(14, bold: true), maxLines: 3, overflow: TextOverflow.ellipsis),
                  if (e.detail.isNotEmpty) Text(e.detail, style: Px.body(13, color: Px.sub), maxLines: 3, overflow: TextOverflow.ellipsis),
                ]),
              ),
              if (e.badge.isNotEmpty) ...[
                const SizedBox(width: 6),
                Pill(e.badge, bg: Color(m.tint), fg: Color(m.deep), pixel: true),
              ],
            ]),
          ),
        ),
      ]),
    );
  }

  // ---------------------------------------------------------------- réglages

  Widget _settings(BuildContext context) {
    final src = languageOf(translate.src);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t('Réglages', 'Settings'), style: Px.title(28)),
      const SizedBox(height: 10),
      PxCard(
        tint: const Color(0xFFDDF3E5),
        onTap: () {
          setState(() => _healthOpen = true);
          _runHealth();
        },
        child: Row(children: [
          const Icon(Icons.monitor_heart_rounded, color: Color(0xFF25603E), size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t('Santé de Hola', 'Hola health'), style: Px.title(16, color: const Color(0xFF25603E))),
              Text(t('Tous les composants des lunettes et du téléphone, avec un score', 'Every glasses and phone component, with a score'),
                  style: Px.body(13, color: const Color(0xFF25603E))),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: Color(0xFF25603E)),
        ]),
      ),
      SectionTitle(t('Langues', 'Languages')),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Langue de l’app', 'App language'), style: Px.body(15, bold: true)),
          Text(t('Et langue dans laquelle on te traduit.', 'Also the language translations are given in.'), style: Px.body(13, color: Px.sub)),
          const SizedBox(height: 8),
          PxChoice<String>(options: const [('fr', 'Français'), ('en', 'English')], value: I18n.lang, onChanged: _setLanguage),
          const SizedBox(height: 14),
          Text(t('Langue à traduire', 'Language to translate'), style: Px.body(15, bold: true)),
          Text(t('Ce que les gens parlent autour de toi.', 'What people around you speak.'), style: Px.body(13, color: Px.sub)),
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              await translate.pickLanguage(context);
              refresh();
            },
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(border: Border.all(color: Px.line, width: 1.5), borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                PixelFlag(src.code),
                const SizedBox(width: 12),
                Expanded(child: Text('${src.name} · ${src.native}', style: Px.body(15, bold: true))),
                Text(t('changer', 'change'), style: Px.body(13, color: Px.sub)),
                const Icon(Icons.chevron_right_rounded, color: Px.sub),
              ]),
            ),
          ),
        ]),
      ),
      SectionTitle(t('Ne pas déranger', 'Do not disturb')),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PxSwitch(
            label: t('Ne pas déranger', 'Do not disturb') + (quiet && !dndManual ? t(' (plage horaire en cours)', ' (schedule active)') : ''),
            help: t('Plus de bip ni de notification par-dessus. Les appels, rappels de rendez-vous et minuteurs passent quand même. Dans les lunettes : appui long sur l’écran d’accueil.',
                'No beeps or pop-up notifications. Calls, appointment reminders and timers still get through. On the glasses: long press on the home screen.'),
            value: dndManual,
            onChanged: _setDnd,
          ),
          PxSwitch(
            label: t('Chaque jour de ${dndFrom} h à ${dndTo} h', 'Every day from $dndFrom:00 to $dndTo:00'),
            value: dndSchedule,
            onChanged: (v) {
              setState(() => dndSchedule = v);
              _saveSettings();
            },
          ),
          if (dndSchedule)
            Row(children: [
              Expanded(
                child: PxSlider(
                  label: t('Début', 'Start'),
                  valueText: '$dndFrom h',
                  value: dndFrom.toDouble(),
                  min: 0,
                  max: 23,
                  divisions: 23,
                  onChanged: (v) {
                    setState(() => dndFrom = v.round());
                    _saveSettings();
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PxSlider(
                  label: t('Fin', 'End'),
                  valueText: '$dndTo h',
                  value: dndTo.toDouble(),
                  min: 0,
                  max: 23,
                  divisions: 23,
                  onChanged: (v) {
                    setState(() => dndTo = v.round());
                    _saveSettings();
                  },
                ),
              ),
            ]),
        ]),
      ),
      SectionTitle(t('Son', 'Sound')),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PxSwitch(
            label: t('Son activé', 'Sound on'),
            help: t('Coupe tout : la voix de la traduction et les bips.', 'Mutes everything: translation voice and beeps.'),
            value: glasses.soundOn,
            onChanged: (v) {
              glasses.soundOn = v;
              _audioChanged();
            },
          ),
          PxSwitch(
            label: t('Bips du menu', 'Menu beeps'),
            help: t('Petit son quand on change de mode ou qu’on valide.', 'Little sound when you change mode or confirm.'),
            value: glasses.beeps,
            onChanged: (v) {
              glasses.beeps = v;
              _audioChanged();
            },
          ),
          PxSlider(
            label: 'Volume',
            valueText: '${glasses.volume}',
            value: glasses.volume.toDouble(),
            min: 0,
            max: 100,
            divisions: 20,
            onChanged: (v) {
              glasses.volume = v.round();
              glasses.applyAudio();
              refresh();
            },
            onChangeEnd: (_) => _saveSettings(),
          ),
          Text(t('Écouteur', 'Earpiece'), style: Px.body(15, bold: true)),
          const SizedBox(height: 8),
          PxChoice<Ear>(
            options: [(Ear.both, t('Les deux', 'Both')), (Ear.left, t('Gauche', 'Left')), (Ear.right, t('Droite', 'Right'))],
            value: glasses.ear,
            onChanged: (e) {
              glasses.ear = e;
              _audioChanged();
            },
          ),
          const SizedBox(height: 8),
          PxSwitch(
            label: t('Anti-vibration', 'Anti-buzz'),
            help: t('Coupe les graves et adoucit les crêtes : la conduction osseuse vibre beaucoup moins.',
                'Cuts the lows and softens peaks: bone conduction buzzes much less.'),
            value: glasses.antiBuzz,
            onChanged: (v) {
              glasses.antiBuzz = v;
              _audioChanged();
            },
          ),
          PxButton(_testing ? t('Écoute…', 'Listen…') : t('Tester le son', 'Test the sound'),
              small: true, filled: false, onPressed: running && !_testing ? _testSound : null),
        ]),
      ),
      SectionTitle(t('Affichage des lunettes', 'Glasses display')),
      PxCard(
        child: Column(children: [
          PxSwitch(
            label: t('Police très lisible', 'Very readable font'),
            help: t('Sora et Inter, nettes et rondes. Sinon : polices pixel art.', 'Sora and Inter, crisp and round. Otherwise: pixel fonts.'),
            value: HaloFonts.readable,
            onChanged: (v) {
              HaloFonts.readable = v;
              refresh();
              _saveSettings();
              _redrawGlasses();
            },
          ),
          PxSwitch(
            label: t('Texte lissé', 'Smooth text'),
            help: t('Bords du texte adoucis (un peu plus de données à envoyer).', 'Softer text edges (a bit more data to send).'),
            value: HaloFonts.smooth,
            onChanged: (v) {
              HaloFonts.smooth = v;
              refresh();
              _saveSettings();
              _redrawGlasses();
            },
          ),
        ]),
      ),
      SectionTitle(t('Modes dans le menu des lunettes', 'Modes in the glasses menu'), trailing: '${menuModules.length}/${modules.length}'),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PxSwitch(
            label: t('Menu par catégories', 'Menu by category'),
            help: t('Favoris, Parler, Voir, Ma journée, Dehors : un clic ouvre la catégorie, 3 clics y reviennent.',
                'Favourites, Talk, See, My day, Outside: one click opens the category, 3 clicks go back.'),
            value: menuCats,
            onChanged: (v) {
              setState(() {
                menuCats = v;
                _cat = null;
                _menuIndex = 0;
              });
              prefs.setBool('menuCats', v);
              if (running && _active == null && !_onHome) unawaited(_showMenu());
            },
          ),
          const SizedBox(height: 6),
          Text(t('Masque ceux que tu n’utilises pas : le menu reste court. Les appels, notifications et rappels s’affichent quand même par-dessus.',
                  'Hide the ones you don’t use to keep the menu short. Calls, notifications and reminders still pop up on top.'),
              style: Px.body(13, color: Px.sub)),
          const SizedBox(height: 6),
          for (final m in modules)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                IconBadge(m.icon, bg: Color(m.tint), size: 34, scale: 1.5),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.title, style: Px.body(15, bold: true)),
                    Text(m.subtitle, style: Px.body(12, color: Px.sub), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ]),
                ),
                Switch(
                  value: !hidden.contains(m.id),
                  onChanged: (on) {
                    setState(() {
                      if (on) {
                        hidden.remove(m.id);
                      } else if (menuModules.length > 1) {
                        hidden.add(m.id);
                      }
                    });
                    prefs.setStringList('hiddenModes', hidden.toList());
                    if (running && _active == null) unawaited(_showMenu());
                  },
                ),
              ]),
            ),
        ]),
      ),
      SectionTitle(t('Micro', 'Microphone')),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              t('Des mots mal compris ? Ce test enregistre 5 secondes, vérifie que rien ne se perd en route et que le niveau est bon, puis te fait réécouter.',
                  'Misheard words? This test records 5 seconds, checks nothing gets lost on the way and the level is right, then plays it back.'),
              style: Px.body(13, color: Px.sub)),
          const SizedBox(height: 10),
          Text(t('Micro utilisé', 'Microphone used'), style: Px.body(15, bold: true)),
          const SizedBox(height: 8),
          PxChoice<bool>(
            options: [(false, t('Lunettes', 'Glasses')), (true, t('Téléphone', 'Phone'))],
            value: usePhoneMic,
            onChanged: _setPhoneMic,
          ),
          const SizedBox(height: 4),
          Text(
              usePhoneMic
                  ? t('Le micro du téléphone est souvent bien meilleur, et rien ne transite en Bluetooth. Garde le téléphone près de la conversation (poche de poitrine, table).',
                      'The phone mic is often much better, and nothing goes over Bluetooth. Keep the phone close to the conversation (shirt pocket, table).')
                  : t('Le micro des lunettes entend ce qui est face à toi, mais le son passe en Bluetooth.',
                      'The glasses mic hears what’s in front of you, but audio goes over Bluetooth.'),
              style: Px.body(12, color: Px.sub)),
          const SizedBox(height: 12),
          Text(t('Veille du micro', 'Mic sleep'), style: Px.body(15, bold: true)),
          Text(t('Après un long silence, le micro se coupe pour économiser la batterie ; un geste ou un mouvement de tête le rallume.',
                  'After a long silence the mic turns off to save battery; a gesture or head movement turns it back on.'),
              style: Px.body(12, color: Px.sub)),
          const SizedBox(height: 8),
          PxChoice<int>(
            options: [(0, t('Jamais', 'Never')), (2, '2 min'), (5, '5 min'), (10, '10 min')],
            value: micNapMin,
            onChanged: (v) {
              setState(() => micNapMin = v);
              prefs.setInt('micNap', v);
            },
          ),
          const SizedBox(height: 12),
          Text(t('Mots à bien reconnaître', 'Words to recognise'), style: Px.body(15, bold: true)),
          Text(t('Prénoms, noms de lieux, jargon… séparés par des virgules. Les prénoms de ta Mémoire sont ajoutés tout seuls.',
                  'Names, places, jargon… separated by commas. Names from your Memory are added automatically.'),
              style: Px.body(12, color: Px.sub)),
          TextFormField(
            initialValue: customWords,
            style: Px.body(14),
            decoration: InputDecoration(hintText: t('Ettelbruck, Arcelor, Kirchberg', 'Ettelbruck, Arcelor, Kirchberg')),
            onChanged: (v) {
              customWords = v;
              prefs.setString('customWords', v);
            },
          ),
          PxSlider(
            label: t('Gain pour le test', 'Gain for the test'),
            valueText: '$_micGainTest',
            value: _micGainTest.toDouble(),
            min: 0,
            max: 10,
            divisions: 10,
            onChanged: (v) => setState(() => _micGainTest = v.round()),
          ),
          PxButton(_micTest != null ? t('J’écoute…', 'Listening…') : t('Tester le micro', 'Test the microphone'),
              small: true, onPressed: running && _micTest == null ? _testMic : null),
          if (_micResult.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(_micResult, style: Px.body(13)),
          ],
        ]),
      ),
      SectionTitle(t('Gestes et connexion', 'Gestures and connection')),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PxSlider(
            label: t('Inclinaison de la tête pour défiler', 'Head tilt to scroll'),
            valueText: '$tiltThreshold°',
            help: t('Plus petit = plus sensible', 'Smaller = more sensitive'),
            value: tiltThreshold.toDouble(),
            min: 8,
            max: 40,
            divisions: 16,
            onChanged: (v) => setState(() => tiltThreshold = v.round()),
            onChangeEnd: (_) async {
              await _saveSettings();
              if (running && _active == null) await glasses.mode(tilt: !_onHome, threshold: tiltThreshold);
            },
          ),
          PxSwitch(
            label: t('Naviguer avec la tête', 'Navigate with head tilt'),
            help: t('Lever ou baisser la tête change de mode ou de page. Coupé automatiquement quand l’app de la montre est ouverte. Le réveil de l’écran par un mouvement reste actif.',
                'Looking up or down changes mode or page. Turned off automatically while the watch app is open. Waking the screen with a movement still works.'),
            value: tiltNav,
            onChanged: (v) {
              setState(() => tiltNav = v);
              _saveSettings();
              _applyTilt();
            },
          ),
          PxSwitch(
            label: t('Inverser haut et bas', 'Invert up and down'),
            help: t('Si lever la tête descend dans le menu.', 'If looking up moves down the menu.'),
            value: tiltInvert,
            onChanged: (v) {
              setState(() => tiltInvert = v);
              _saveSettings();
            },
          ),
          const SizedBox(height: 6),
          Text(t('Veille de l’écran', 'Screen sleep'), style: Px.body(15, bold: true)),
          Text(t('L’écran s’éteint sans activité et se rallume au moindre mouvement de tête.', 'The screen turns off when idle and wakes with the slightest head movement.'),
              style: Px.body(13, color: Px.sub)),
          const SizedBox(height: 8),
          PxChoice<int>(
            options: [(0, t('Jamais', 'Never')), (15, '15 s'), (30, '30 s'), (60, '1 min'), (120, '2 min')],
            value: sleepSecs,
            onChanged: (v) {
              setState(() => sleepSecs = v);
              _saveSettings();
              if (running) glasses.sleepAfter(sleepSecs, degrees: wakeDegrees);
            },
          ),
          if (sleepSecs > 0) ...[
            const SizedBox(height: 8),
            PxChoice<int>(
              options: [(2, t('Réveil très sensible', 'Very sensitive wake')), (4, t('Normal', 'Normal')), (8, t('Peu sensible', 'Less sensitive'))],
              value: wakeDegrees,
              onChanged: (v) {
                setState(() => wakeDegrees = v);
                _saveSettings();
                if (running) glasses.sleepAfter(sleepSecs, degrees: wakeDegrees);
              },
            ),
          ],
          const SizedBox(height: 8),
          PxSwitch(
            label: t('Trier le menu par usage', 'Sort menu by use'),
            help: t('Les modes que tu utilises le plus arrivent en premier.', 'The modes you use most come first.'),
            value: sortByUsage,
            onChanged: (v) {
              setState(() => sortByUsage = v);
              prefs.setBool('sortByUsage', v);
              if (running && _active == null && !_onHome) unawaited(_showMenu());
            },
          ),
          PxSwitch(
            label: t('Démarrer sur l’accueil', 'Start on the home screen'),
            help: t('L’heure, les batteries et ce qui tourne en fond. Trois clics passent du menu à l’accueil.',
                'Time, batteries and what runs in the background. Three clicks switch between menu and home.'),
            value: startOnHome,
            onChanged: (v) {
              setState(() => startOnHome = v);
              prefs.setBool('startHome', v);
            },
          ),
          PxSwitch(
            label: t('Reprendre le dernier mode', 'Resume last mode'),
            help: t('À la connexion, revenir directement au mode utilisé (sinon : menu).', 'On connect, go straight back to the last mode (otherwise: menu).'),
            value: resumeLast,
            onChanged: (v) {
              setState(() => resumeLast = v);
              _saveSettings();
            },
          ),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 8, children: [
            PxButton(t('Menu des lunettes', 'Glasses menu'), small: true, onPressed: running ? backToMenu : null),
            PxButton(t('Reconnecter', 'Reconnect'), small: true, filled: false, onPressed: () async {
              if (currentState != ApplicationState.disconnected) await _disconnect();
              await _autoConnect();
            }),
          ]),
        ]),
      ),
      SectionTitle(t('À propos', 'About')),
      _aboutCard(context),
      const SizedBox(height: 10),
      Center(child: Text('Hola v$appVersion', style: Px.px(11, color: Px.faint))),
    ]);
  }

  Widget _aboutCard(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: Px.dark, borderRadius: BorderRadius.circular(22)),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          painter: const DotsPainter(),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                PixelArtView(Mascot.happy, scale: 3),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t('Fait main par ${About.developer}', 'Handmade by ${About.developer}'), style: Px.title(17, color: Px.onDark)),
                    Text(t('Une app perso, sans pub, sans compte, sans pisteur.', 'A personal app: no ads, no account, no tracking.'),
                        style: Px.body(13, color: Px.onDarkSub)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              Text(t('Elle te plaît ? Tu peux me payer un café ☕ — ça fait tourner les lunettes (et le développeur).',
                      'Enjoying it? You can buy me a coffee ☕ — it keeps the glasses (and the developer) running.'),
                  style: Px.body(14, color: Px.onDark)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: PxButton(t('Payer un café', 'Buy me a coffee'), icon: Icons.coffee_rounded, small: true, color: Px.gold, onPressed: () => _coffee(context))),
                const SizedBox(width: 8),
                PxButton(t('Mentions', 'Legal'), small: true, color: Px.dark2, onPressed: () => setState(() => _legal = true)),
              ]),
            ]),
          ),
        ),
      );

  // ---------------------------------------------------------------- page d'un mode

  Widget _modePage(BuildContext context, HaloModule m) {
    final deep = Color(m.deep);
    final live = _active == m;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        decoration: BoxDecoration(color: Color(m.tint), borderRadius: BorderRadius.circular(26)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconButton(
              onPressed: () => setState(() => _page = null),
              icon: Icon(Icons.arrow_back_rounded, color: deep),
              padding: EdgeInsets.zero,
              alignment: Alignment.centerLeft,
            ),
            const Spacer(),
            if (live) Sticker(t('SUR LES LUNETTES', 'ON THE GLASSES'), bg: deep, fg: Color(m.tint), angle: 0.03),
          ]),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PixelArtView(m.icon, scale: 3),
                const SizedBox(height: 8),
                Text(m.title, style: Px.title(30, color: deep)),
                Text(m.subtitle, style: Px.body(14, color: deep)),
              ]),
            ),
            if (live)
              ValueListenableBuilder(
                valueListenable: glasses.mirror,
                builder: (_, im, __) => LensView(image: im, size: 110, ring: deep.withValues(alpha: 0.5)),
              ),
          ]),
          const SizedBox(height: 10),
          Text(m.gestures, style: Px.body(12, color: deep.withValues(alpha: 0.8))),
          if (running && !live) ...[
            const SizedBox(height: 12),
            PxButton(t('Lancer sur les lunettes', 'Start on the glasses'), color: deep, small: true, onPressed: () => openModule(m)),
          ],
        ]),
      ),
      m.buildPanel(context),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return MaterialApp(
      title: 'Hola',
      debugShowCheckedModeBanner: false,
      theme: pxTheme(),
      home: Builder(
        builder: (context) => PopScope(
          canPop: page == null && !_legal && !_healthOpen && _tab == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            setState(() {
              if (_healthOpen) {
                _healthOpen = false;
              } else if (_legal) {
                _legal = false;
              } else if (_page != null) {
                _page = null;
              } else {
                _tab = 0;
              }
            });
          },
          child: Scaffold(
            backgroundColor: Px.bg,
            body: SafeArea(
              child: !_ready
                  ? const Center(child: CircularProgressIndicator())
                  : _healthOpen
                      ? HealthPage(
                          items: _healthItems(),
                          busy: _healthBusy,
                          updated: _diagAt,
                          onBack: () => setState(() => _healthOpen = false),
                          onRefresh: _runHealth,
                          actions: [
                            (t('Tester la caméra', 'Test camera'), Icons.photo_camera_rounded, running && !_snap.busy ? _testCamera : null),
                            (t('Tester le micro', 'Test microphone'), Icons.mic_rounded, running && _micTest == null ? _testMic : null),
                            (t('Notification test', 'Test notification'), Icons.notifications_rounded, running ? notifs.test : null),
                          ],
                        )
                      : _legal
                      ? LegalPage(onBack: () => setState(() => _legal = false), onCoffee: () => _coffee(context), openUrl: _openUrl)
                      : ListView(
                          key: ValueKey('${_tab}_${page?.id}'),
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                          children: [
                            if (page == null && _tab == 0)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12, top: 4),
                                child: Row(children: [
                                  PixelArtView(PxIcons.glasses, scale: 2.5),
                                  const SizedBox(width: 10),
                                  Text('Hola', style: Px.title(24)),
                                  const Spacer(),
                                  GestureDetector(
                                    onTap: () => _setLanguage(I18n.en ? 'fr' : 'en'),
                                    child: Pill(I18n.en ? 'EN' : 'FR', bg: Px.card, fg: Px.ink, pixel: true),
                                  ),
                                ]),
                              ),
                            if (page != null)
                              _modePage(context, page)
                            else if (_tab == 0)
                              _home()
                            else if (_tab == 1)
                              _journal()
                            else
                              _settings(context),
                          ],
                        ),
            ),
            bottomNavigationBar: !_ready || _legal || _healthOpen
                ? null
                : NavigationBar(
                    selectedIndex: _tab,
                    backgroundColor: Px.card,
                    indicatorColor: const Color(0xFFFFE7B0),
                    height: 64,
                    onDestinationSelected: (i) => setState(() {
                      _tab = i;
                      _page = null;
                    }),
                    destinations: [
                      NavigationDestination(icon: const Icon(Icons.home_rounded), label: t('Accueil', 'Home')),
                      NavigationDestination(icon: const Icon(Icons.auto_stories_rounded), label: t('Journal', 'Journal')),
                      NavigationDestination(icon: const Icon(Icons.tune_rounded), label: t('Réglages', 'Settings')),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Une catégorie du menu des lunettes.
class MenuCat {
  MenuCat(this.id, this.fr, this.en, this.icon, this.color, this.mods);
  final String id, fr, en;
  final PixelArt icon;
  final int color;
  final List<HaloModule> mods;
  String get title => I18n.en ? en : fr;
}
