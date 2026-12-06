import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'package:brilliant_ble/brilliant_device.dart';
import 'package:brilliant_msg/brilliant_msg.dart';
import 'package:logging/logging.dart';

import '../engines/speech.dart';
import '../render/screen.dart';
import '../ui/theme.dart' show rgbaToImage;

final _log = Logger('Glasses');

// Codes de message (identiques à assets/frame_app.lua)
const msgListen = 0x30, msgSpeaker = 0x31, msgScreen = 0x40, msgStatus = 0x41, msgClear = 0x42;
const msgMode = 0x43, msgPhoto = 0x44, msgSound = 0x45, msgTimer = 0x46, msgSleep = 0x47, msgDiag = 0x48;
const msgAudio = 0x05, msgAudioEnd = 0x06, msgPhotoChunk = 0x07, msgPhotoEnd = 0x08;
const msgInput = 0x50, msgMic = 0x52, msgBattery = 0x53, msgDiagOut = 0x55;

const stNone = 0, stListen = 1, stThink = 2, stPause = 3, stError = 4, stSpeak = 5;

/// Gestes remontés par les lunettes.
const inClick = 1, inDouble = 2, inLong = 3, inTap = 4, inDoubleTap = 5, inUp = 6, inDown = 7, inTriple = 8, inWake = 9;

/// Sons courts joués par les lunettes.
const sndBlip = 1, sndPickup = 2, sndPowerup = 3, sndHit = 4, sndJump = 5;

const micRate = 16000; // PCM 16 bits 16 kHz : 32 Ko/s en Bluetooth

/// Tout ce qu'on peut demander aux lunettes. Les écrans partent l'un après
/// l'autre ; un écran devenu obsolète (un plus récent a été demandé) est sauté.
class Glasses {
  BrilliantDevice? device;

  /// Pour les captures d'écran : reçoit les messages au lieu des lunettes.
  void Function(int code, Uint8List data)? debugSink;
  bool get connected => device != null || debugSink != null;

  Future<void> _chain = Future.value();
  int _gen = 0;
  GlassesSpeaker? speaker;

  // son (réglages généraux)
  bool soundOn = true; // coupe tout : voix et bips
  bool beeps = true; // petits bips du menu et des actions
  int volume = 60; // 0..100
  Ear ear = Ear.both;
  bool antiBuzz = true; // anti-vibration

  /// Batterie des lunettes (-1 = inconnue).
  int battery = -1;
  bool charging = false;

  /// Petits dessins gardés dans les lunettes (envoyés une seule fois).
  final cache = SpriteCache();
  final stats = ScreenStats();
  int _shownSig = -1;

  /// Après un effacement, un affichage par-dessus ou un redémarrage des lunettes.
  void forgetShown() => _shownSig = -1;

  static int _signature(List<Uint8List> msgs) {
    var h = 0x811c9dc5;
    for (final m in msgs) {
      for (var i = 0; i < m.length; i += 3) {
        h = ((h ^ m[i]) * 0x01000193) & 0xFFFFFFFF;
      }
      h = ((h ^ m.length) * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  /// Dernier écran envoyé (pour le renvoyer au réveil de la veille).
  final List<Uint8List> _lastScreen = [];

  /// Applique les réglages de son au haut-parleur.
  void applyAudio() {
    final s = speaker;
    if (s == null) return;
    s
      ..volume = volume
      ..ear = ear
      ..antiBuzz = antiBuzz
      ..gainDb = 0
      ..muted = !soundOn;
    if (!soundOn) s.cancel();
  }

  void attach(BrilliantDevice d) {
    device = d;
    cache.clear(); // l'app des lunettes vient de (re)démarrer : cache vide
    forgetShown();
    speaker = GlassesSpeaker(
      sendAudio: (b) => d.sendAudio(b),
      sendControl: (b) => d.sendMessage(msgSpeaker, b),
      mtuPayload: () => math.min(d.device.mtuNow - 3, 240),
    );
    applyAudio();
  }

  void detach() {
    speaker?.cancel();
    speaker = null;
    device = null;
  }

  /// Image exacte de ce qui est affiché dans les lunettes (miroir du téléphone).
  final mirror = ValueNotifier<ui.Image?>(null);

  /// Dernier écran de chaque mode (clé = [tag] au moment de l'affichage).
  final Map<String, ui.Image> lastByTag = {};

  /// Mode qui dessine en ce moment (« menu », « traduction »…).
  String tag = 'menu';

  /// Se termine quand tous les écrans en file sont partis.
  Future<void> get idle => _chain;

  /// Nouvelle « génération » d'écran : les écrans plus anciens encore en file sont abandonnés.
  int newGen() => ++_gen;
  int get gen => _gen;

  Future<void> show(
    List<Block> blocks, {
    List<Shape> shapes = const [],
    List<Arc> arcs = const [],
    List<Art> arts = const [],
    List<Mono> monos = const [],
    List<Picture> pictures = const [],
    List<Label> labels = const [],
    double top = 24,
    double bottom = 242,
    bool overlay = false,
    int? gen,
  }) {
    final g = gen ?? newGen();
    final next = _chain.then((_) async {
      final d = device;
      final sink = debugSink;
      if ((d == null && sink == null) || g != _gen) return;
      final screen = await renderScreen(blocks,
          shapes: shapes, arcs: arcs, arts: arts, monos: monos, pictures: pictures, labels: labels,
          top: top, bottom: bottom, overlay: overlay);
      final drawnBy = tag;
      unawaited(rgbaToImage(screen.preview).then((im) {
        mirror.value = im;
        lastByTag[drawnBy] = im;
      }));
      if (g != _gen && !overlay) return;
      // écran identique à celui affiché : rien à renvoyer (économise la batterie)
      final sig = _signature(screen.messages);
      if (!overlay && sink == null && sig == _shownSig) {
        stats.skipped++;
        return;
      }
      if (!overlay) _lastScreen.clear();
      _lastScreen.addAll(screen.messages);
      if (_lastScreen.length > 40) _lastScreen.removeRange(0, _lastScreen.length - 40);
      final msgs = sink == null ? cache.apply(screen) : screen.messages;
      for (final m in msgs) {
        stats.bytes += m.length;
        if (sink != null) {
          sink(msgScreen, m);
        } else {
          await d!.sendMessage(msgScreen, m);
        }
      }
      cache.commit();
      stats.screens++;
      _shownSig = overlay ? -1 : sig;
    }).catchError((Object e) => _log.warning('écran : $e'));
    _chain = next;
    return next;
  }

  Future<void> _send(int code, Uint8List data) async {
    final sink = debugSink;
    if (sink != null) {
      sink(code, data);
      return;
    }
    final d = device;
    if (d == null) return;
    try {
      await d.sendMessage(code, data);
    } catch (e) {
      _log.warning('message 0x${code.toRadixString(16)} : $e');
    }
  }

  Future<void> clear() {
    newGen();
    forgetShown();
    mirror.value = null;
    final next = _chain.then((_) => _send(msgClear, TxCode(value: 0).pack()));
    _chain = next;
    return next;
  }

  Future<void> status(int st) => _send(msgStatus, TxCode(value: st).pack());

  /// [on] : micro des lunettes ; [gain] 0..10.
  Future<void> listen(bool on, {int gain = 8}) {
    micOn = on;
    napping = false;
    lastGain = gain;
    return _listen(on, gain);
  }

  bool micOn = false;
  bool napping = false;
  int lastGain = 8;

  /// Micro en veille (long silence) : coupé sans oublier qu'il devait écouter.
  Future<void> nap() async {
    if (!micOn || napping) return;
    napping = true;
    await _listen(false, lastGain);
  }

  /// Rallume le micro après une veille.
  Future<bool> wakeMic() async {
    if (!napping) return false;
    napping = false;
    await _listen(true, lastGain);
    return true;
  }

  Future<void> _listen(bool on, int gain) {
    final o = micOverride;
    if (o != null) return o(on);
    return _send(msgListen, Uint8List.fromList(on ? [1, micRate ~/ 1000, 16, gain + 10, 1] : [0]));
  }

  /// Si défini : le micro du téléphone remplace celui des lunettes.
  Future<void> Function(bool on)? micOverride;

  /// Mouvements de tête autorisés pour naviguer (faux : réglage coupé, ou montre en main).
  /// Le réveil de l'écran par un mouvement de tête n'est pas concerné.
  bool tiltAllowed = true;
  bool _wantTilt = false, _wantCamera = false;
  int _wantThreshold = 18;

  /// Mode des lunettes : navigation par la tête (menu) et caméra allumée.
  Future<void> mode({required bool tilt, int threshold = 18, bool camera = false}) {
    _wantTilt = tilt;
    _wantThreshold = threshold;
    _wantCamera = camera;
    return _send(msgMode, Uint8List.fromList([tilt && tiltAllowed ? 1 : 0, threshold.clamp(5, 60), camera ? 1 : 0]));
  }

  /// Autorise ou coupe la navigation par la tête, sans changer le reste du mode.
  Future<void> setTiltAllowed(bool v) async {
    if (v == tiltAllowed) return;
    tiltAllowed = v;
    if (connected) await mode(tilt: _wantTilt, threshold: _wantThreshold, camera: _wantCamera);
  }

  /// Prend une photo ; [quality] 0 (très basse) .. 4 (très haute).
  Future<void> photo({int quality = 3}) => _send(msgPhoto, Uint8List.fromList([quality.clamp(0, 4)]));

  /// Demande l'état des composants (réponse msgDiagOut).
  Future<void> requestDiag() => _send(msgDiag, Uint8List.fromList([0]));

  /// Petit son des lunettes (bips), selon les réglages de son.
  /// [always] : joué même si les bips du menu sont coupés (notification, minuteur).
  Future<void> sound(int n, {double level = 1, int ms = 150, bool always = false}) async {
    if (!soundOn || (!beeps && !always) || volume == 0) return;
    await _send(msgSound, Uint8List.fromList([n, (volume * 0.4 * level).round().clamp(1, 100), (ms ~/ 10).clamp(1, 255)]));
  }

  /// Petit compte à rebours dessiné par les lunettes en bas de l'écran (null = aucun).
  Future<void> timerBadge(int? secondsLeft, {bool paused = false}) {
    final s = (secondsLeft ?? 0).clamp(0, 65535);
    return _send(msgTimer, Uint8List.fromList([secondsLeft == null ? 0 : 1, s >> 8, s & 255, paused ? 1 : 0]));
  }

  /// Veille de l'écran après [seconds] sans activité (0 = jamais) ; réveil dès [degrees] de mouvement.
  Future<void> sleepAfter(int seconds, {int degrees = 4}) =>
      _send(msgSleep, Uint8List.fromList([(seconds / 5).round().clamp(0, 255), degrees.clamp(1, 60)]));

  /// Renvoie le dernier écran (au réveil, si l'écran a été vidé pendant la veille).
  Future<void> resend() {
    forgetShown();
    final msgs = List<Uint8List>.of(_lastScreen);
    final next = _chain.then((_) async {
      for (final m in msgs) {
        await _send(msgScreen, m);
      }
    });
    _chain = next;
    return next;
  }
}


class ScreenStats {
  int screens = 0, skipped = 0, bytes = 0, cacheHits = 0;
}

/// Cache des petits dessins dans les lunettes : un dessin déjà envoyé est
/// rappelé par son numéro de case au lieu d'être renvoyé.
class SpriteCache {
  static const slots = 24;
  static const maxBytes = 700;
  final Map<int, int> _slotOf = {}; // empreinte -> case
  final List<int?> _keyIn = List.filled(slots, null); // case -> empreinte
  final List<int> _used = List.filled(slots, 0);
  int _tick = 0;
  final Map<int, int> _pending = {};
  int hits = 0;

  void clear() {
    _slotOf.clear();
    _keyIn.fillRange(0, slots, null);
    _pending.clear();
  }

  int get size => _slotOf.length;

  static int _hash(Uint8List b) {
    var h = 0x811c9dc5;
    for (final x in b) {
      h = ((h ^ x) * 0x01000193) & 0xFFFFFFFF;
    }
    return h ^ b.length;
  }

  /// Transforme l'écran : dessins connus rappelés, nouveaux petits dessins rangés.
  List<Uint8List> apply(Screen screen) {
    _pending.clear();
    final header = Uint8List.fromList(screen.header);
    final out = <Uint8List>[header];
    final n = header[1];
    var k = 0;
    for (var i = 0; i < n; i++) {
      final b = 2 + i * 10;
      final opt = header[b + 9];
      if (opt & 0x60 != 0) continue; // rectangle ou arc : pas de dessin envoyé
      if (k >= screen.sprites.length) break;
      final sp = screen.sprites[k++];
      if (sp.length > maxBytes) {
        out.add(sp);
        continue;
      }
      final key = _hash(sp);
      final slot = _slotOf[key];
      _tick++;
      if (slot != null) {
        _used[slot] = _tick;
        header[b + 4] = slot >> 8;
        header[b + 5] = slot & 255;
        header[b + 9] = opt | 0x80;
        hits++;
        continue;
      }
      // nouvelle case : la moins récemment utilisée (pas une déjà prise par cet écran)
      var best = -1;
      for (var s = 0; s < slots; s++) {
        if (_pending.containsValue(s)) continue;
        if (best < 0 || _used[s] < _used[best]) best = s;
      }
      if (best < 0) {
        out.add(sp);
        continue;
      }
      _used[best] = _tick;
      _pending[key] = best;
      header[b + 6] = 0x80 | (best >> 8);
      header[b + 7] = best & 255;
      out.add(sp);
    }
    return out;
  }

  /// L'écran est parti : les nouvelles cases sont valides.
  void commit() {
    _pending.forEach((key, slot) {
      final old = _keyIn[slot];
      if (old != null) _slotOf.remove(old);
      _keyIn[slot] = key;
      _slotOf[key] = slot;
    });
    _pending.clear();
  }
}
