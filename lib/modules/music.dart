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
import 'notifications.dart' show native;

class Track {
  Track(this.title, this.artist, this.app, this.playing, this.position, this.duration, this.art);
  final String title, artist, app;
  final bool playing;
  final int position, duration; // ms
  final Uint8List? art; // 64x64 RGBA
  String get key => '$app|$title|$artist';
}

/// Musique en cours (Spotify, YouTube Music, Deezer…) : titre, pochette, commandes.
class MusicModule extends HaloModule {
  @override
  String get id => 'music';
  @override
  String get title => t('Musique', 'Music');
  @override
  String get subtitle => t('Ce qui joue, et pause / suivant d’un clic', 'What’s playing, with pause / next in a click');
  @override
  String get tagline => t('Monte le son !', 'Turn it up!');
  @override
  PixelArt get icon => PxIcons.music;
  @override
  int get tint => 0xFFFFE0EC;
  @override
  int get deep => 0xFF8A2E55;
  @override
  int get haloColor => HaloColor.pink;
  @override
  String get status => track == null ? t('rien ne joue', 'nothing playing') : '${track!.playing ? '▶' : '❚❚'} ${track!.title}';
  @override
  String get gestures => t('Clic : lecture / pause · Double clic : titre suivant · Appui long : titre précédent',
      'Click: play / pause · Double click: next track · Long press: previous track');

  Track? track;
  String error = '';
  Timer? _poll;
  String _drawnKey = '';
  DateTime _drawnAt = DateTime(2000);
  TxSprite? _artSprite;
  DateTime _panelPoll = DateTime(2000);
  String _artKey = '';

  Future<void> poll() async {
    try {
      final m = await native.invokeMapMethod<String, dynamic>('mediaNow');
      error = '';
      track = m == null
          ? null
          : Track(m['title'] as String? ?? '', m['artist'] as String? ?? '', m['app'] as String? ?? '', m['playing'] == true,
              (m['position'] as int?) ?? 0, (m['duration'] as int?) ?? 0, m['art'] as Uint8List?);
    } on PlatformException catch (e) {
      error = e.code == 'perm' ? t('Autorise l’accès aux notifications (mode Notifs).', 'Allow notification access (Notifs mode).') : (e.message ?? e.code);
      track = null;
    } catch (e) {
      error = '$e';
    }
    hub.refresh();
    if (isActive && hub.running) {
      final tr = track;
      final key = tr == null ? '' : '${tr.key}|${tr.playing}';
      // redessin si le titre change, sinon la barre de progression toutes les 10 s
      if (key != _drawnKey || (tr?.playing == true && DateTime.now().difference(_drawnAt).inSeconds >= 10)) unawaited(redraw());
    }
  }

  Future<void> control(String action) async {
    try {
      await native.invokeMethod('mediaControl', {'action': action});
    } catch (e) {
      hub.note('⚠️ $e');
    }
    await Future.delayed(const Duration(milliseconds: 500));
    await poll();
  }

  @override
  Future<void> enter() async {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => poll());
    await poll();
    await redraw();
  }

  @override
  Future<void> exit() async {
    _poll?.cancel();
    _poll = null;
    _drawnKey = '';
  }

  @override
  Future<void> redraw() {
    final tr = track;
    _drawnAt = DateTime.now();
    if (tr == null) {
      _drawnKey = '';
      return glasses.show(
        [Block(t('Lance une musique sur le téléphone', 'Play some music on the phone'), HaloColor.grey, 17, maxLines: 3)],
        arcs: haloRing(HaloColor.pink),
        arts: [Art(PxIcons.music, 96, 40, scale: 4)],
        top: 120,
        bottom: 210,
      );
    }
    _drawnKey = '${tr.key}|${tr.playing}';
    if (tr.art != null && _artKey != tr.key) {
      _artKey = tr.key;
      _artSprite = rgbaToSprite(tr.art!, 64, 64);
    } else if (tr.art == null) {
      _artSprite = null;
      _artKey = '';
    }
    final p = tr.duration > 0 ? (tr.position / tr.duration).clamp(0.0, 1.0) : 0.0;
    return glasses.show(
      [
        Block(tr.title, HaloColor.white, 18, bold: true, maxLines: 2),
        if (tr.artist.isNotEmpty) Block(tr.artist, HaloColor.pink, 14, maxLines: 1),
        if (!tr.playing) Block(t('en pause', 'paused'), HaloColor.grey, 12),
      ],
      arcs: [
        Arc(0, 358, HaloColor.darkbrown, r: 122, thickness: 2),
        if (p > 0.01) Arc(0, (358 * p).round(), HaloColor.pink, r: 122, thickness: 4),
      ],
      pictures: [if (_artSprite != null) Picture(_artSprite!, 80, 22, scale: 1)],
      arts: [if (_artSprite == null) Art(PxIcons.music, 96, 24, scale: 4)],
      shapes: _artSprite == null
          ? const []
          : const [
              Shape(78, 20, 68, 2, HaloColor.grey),
              Shape(78, 86, 68, 2, HaloColor.grey),
              Shape(78, 20, 2, 68, HaloColor.grey),
              Shape(144, 20, 2, 68, HaloColor.grey),
            ],
      top: 104,
      bottom: 224,
    );
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        await control('toggle');
      case inDouble:
        await control('next');
      case inLong:
        await control('previous');
      case inTap:
      case inDoubleTap:
        await redraw();
    }
  }

  String _mmss(int ms) => '${ms ~/ 60000}:${((ms ~/ 1000) % 60).toString().padLeft(2, '0')}';

  @override
  Widget buildPanel(BuildContext context) {
    final tr = track;
    if (!isActive && DateTime.now().difference(_panelPoll).inSeconds >= 3) {
      _panelPoll = DateTime.now();
      Future.delayed(const Duration(milliseconds: 300), poll);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PxCard(
        tint: Color(tint),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: tr?.art != null
                  ? RgbaView(tr!.art!, 64, 64, scale: 1.25)
                  : Container(width: 80, height: 80, color: Px.card, alignment: Alignment.center, child: PixelArtView(PxIcons.music, scale: 3)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr?.title ?? t('Rien ne joue', 'Nothing playing'), style: Px.title(17, color: Color(deep))),
                if (tr != null && tr.artist.isNotEmpty) Text(tr.artist, style: Px.body(14, color: Color(deep))),
                if (tr != null) Text('${tr.app}${tr.duration > 0 ? ' · ${_mmss(tr.position)} / ${_mmss(tr.duration)}' : ''}', style: Px.body(12, color: Px.sub)),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton.filledTonal(onPressed: () => control('previous'), icon: const Icon(Icons.skip_previous_rounded)),
            const SizedBox(width: 12),
            IconButton.filled(
                iconSize: 32,
                onPressed: () => control('toggle'),
                icon: Icon(tr?.playing == true ? Icons.pause_rounded : Icons.play_arrow_rounded)),
            const SizedBox(width: 12),
            IconButton.filledTonal(onPressed: () => control('next'), icon: const Icon(Icons.skip_next_rounded)),
          ]),
        ]),
      ),
      if (error.isNotEmpty) Text(error, style: Px.body(13, color: Px.sub)),
      Text(t('Marche avec les apps qui affichent leurs commandes dans les notifications (Spotify, Deezer, YouTube Music, podcasts…).',
              'Works with apps that show their controls in notifications (Spotify, Deezer, YouTube Music, podcasts…).'),
          style: Px.body(12, color: Px.faint)),
    ]);
  }
}
