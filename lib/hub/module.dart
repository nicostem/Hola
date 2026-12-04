import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engines/voice.dart';
import '../render/pixel.dart';
import 'glasses.dart';
import 'journal.dart';

/// Ce que l'app centrale offre à chaque fonction (« module »).
abstract class Hub {
  bool get running; // lunettes connectées et app Lua lancée
  Glasses get glasses;
  VoiceEngine get voice;
  SharedPreferences get prefs;
  Journal get journal;
  HaloModule? get active;
  void note(String s);
  void refresh();
  Future<void> openModule(HaloModule m);
  Future<void> backToMenu();

  /// Redessine ce qui est à l'écran (mode actif ou menu), après un affichage par-dessus.
  Future<void> redrawCurrent();

  /// « Ne pas déranger » : pas de bip ni de notification par-dessus (appels, rappels et minuteurs passent).
  bool get quiet;
}

/// Une fonction de Hola (notifications, traduction, Bullshit-o-mètre…).
abstract class HaloModule {
  late Hub hub;

  String get id;
  String get title; // nom court (menu des lunettes, cartes)
  String get subtitle; // une ligne d'explication (téléphone)
  String get tagline; // phrase d'accroche, sous le nom dans le menu des lunettes
  PixelArt get icon;
  int get tint; // fond clair de la carte du mode (ARGB)
  int get deep; // couleur foncée assortie, pour le texte (ARGB)
  int get haloColor; // couleur de l'anneau dans les lunettes (HaloColor)

  /// État en quelques mots, sur la carte du mode (« 27 phrases », « prêt »…).
  String get status;

  bool get isActive => hub.active == this;
  Glasses get glasses => hub.glasses;

  /// Appelé une fois au démarrage de l'app.
  Future<void> init() async {}

  /// Le module devient actif sur les lunettes.
  Future<void> enter();

  /// Le module est quitté (retour au menu ou déconnexion).
  Future<void> exit() async {}

  /// Redessine l'écran courant (ex. après une notification affichée par-dessus).
  Future<void> redraw();

  /// Gestes (clic, double clic, appui long, tap, double tap) quand le module est actif.
  Future<void> onInput(int kind) async {}

  /// Phrase entendue par le micro des lunettes (modules qui écoutent).
  void onUtterance(Float32List audio) {}

  /// État du micro des lunettes : 0 arrêté, 1 en écoute, 2 pris par le téléphone.
  void onMicState(int st) {}

  /// Données brutes des lunettes (ex. photo).
  void onData(List<int> data) {}

  /// Le mode utilise la caméra des lunettes (prête à prendre une photo).
  bool get usesCamera => false;

  /// Le mode utilise les mouvements de tête (haut / bas) pour défiler.
  bool get usesTilt => false;

  /// Aide des gestes, affichée sur le téléphone.
  String get gestures;

  /// Contenu de la page du mode sur le téléphone.
  Widget buildPanel(BuildContext context);
}


/// Prend une photo avec les lunettes et rassemble les morceaux reçus.
class PhotoSnap {
  final _chunks = BytesBuilder(copy: false);
  Completer<Uint8List?>? _wait;

  bool get busy => _wait != null;

  Future<Uint8List?> take(Glasses g, {int quality = 3, Duration timeout = const Duration(seconds: 25)}) async {
    if (_wait != null) return null;
    _chunks.clear();
    final c = _wait = Completer<Uint8List?>();
    await g.photo(quality: quality);
    try {
      return await c.future.timeout(timeout, onTimeout: () => null);
    } finally {
      _wait = null;
    }
  }

  /// À appeler depuis HaloModule.onData.
  void onData(List<int> data) {
    final c = _wait;
    if (c == null || data.isEmpty) return;
    if (data[0] == msgPhotoChunk) {
      _chunks.add(data.sublist(1));
    } else if (data[0] == msgPhotoEnd) {
      _chunks.add(data.sublist(1));
      if (!c.isCompleted) c.complete(_chunks.takeBytes());
    }
  }
}
