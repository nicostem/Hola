import 'dart:math' as math;
import 'dart:typed_data';

import 'package:brilliant_msg/brilliant_msg.dart';
import 'package:flutter/widgets.dart';

/// Palette par défaut des lunettes Halo (16 couleurs). L'indice 0 est
/// transparent (noir = invisible sur l'écran additif des lunettes).
const haloPalette = <int>[
  0x000000, // 0 .  vide
  0xFFFFFF, // 1 W  blanc
  0x808080, // 2 g  gris
  0xFF0000, // 3 R  rouge
  0xFFC0CB, // 4 P  rose
  0x654321, // 5 b  brun foncé
  0x964B00, // 6 B  brun
  0xFFA500, // 7 O  orange
  0xFFFF00, // 8 Y  jaune
  0x006400, // 9 d  vert foncé
  0x00FF00, // 10 G vert
  0x90EE90, // 11 L vert clair
  0x191970, // 12 n bleu nuit
  0x0000CD, // 13 s bleu
  0x87CEEB, // 14 S bleu ciel
  0xF0F8FF, // 15 C bleu nuage
];

const _codes = '.WgRPbBOYdGLnsSC';

/// Dessin pixel art décrit par des lignes de caractères (voir [_codes]).
class PixelArt {
  PixelArt(this.rows)
      : width = rows.first.length,
        height = rows.length {
    for (final r in rows) {
      assert(r.length == width, 'ligne de longueur ${r.length} au lieu de $width : $r');
    }
  }

  final List<String> rows;
  final int width, height;

  int at(int x, int y) {
    final i = _codes.indexOf(rows[y][x]);
    return i < 0 ? 0 : i;
  }

  late final Uint8List indices = Uint8List.fromList([
    for (var y = 0; y < height; y++)
      for (var x = 0; x < width; x++) at(x, y),
  ]);

  /// Sprite 16 couleurs pour les lunettes (avec la palette Halo).
  late final TxSprite sprite = TxSprite(
    width: width,
    height: height,
    numColors: 16,
    paletteData: Uint8List.fromList([
      for (final c in haloPalette) ...[(c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF],
    ]),
    pixelData: indices,
  );

  /// Même dessin, une seule couleur à la place de toutes les autres.
  PixelArt tinted(String code) =>
      PixelArt(rows.map((r) => r.replaceAll(RegExp(r'[^.]'), code)).toList());
}

/// Affichage d'un [PixelArt] sur le téléphone, net (sans lissage).
class PixelArtView extends StatelessWidget {
  const PixelArtView(this.art, {super.key, this.scale = 4, this.color});
  final PixelArt art;
  final double scale;
  final Color? color; // force une couleur unique (ex. icône désactivée)

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(art.width * scale, art.height * scale),
        painter: _ArtPainter(art, scale, color),
      );
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.art, this.scale, this.color);
  final PixelArt art;
  final double scale;
  final Color? color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = false;
    for (var y = 0; y < art.height; y++) {
      for (var x = 0; x < art.width; x++) {
        final i = art.at(x, y);
        if (i == 0) continue;
        paint.color = color ?? Color(0xFF000000 | haloPalette[i]);
        canvas.drawRect(Rect.fromLTWH(x * scale, y * scale, scale + 0.3, scale + 0.3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.art != art || old.scale != scale || old.color != color;
}

// ------------------------------------------------------------ icônes (16x16)

class PxIcons {
  static final bell = PixelArt(const [
    '................',
    '.......OO.......',
    '......YYYY......',
    '.....YWYYYY.....',
    '....YWYYYYYY....',
    '....YWYYYYYY....',
    '....YYYYYYYY....',
    '....YYYYYYYY....',
    '...YYYYYYYYYY...',
    '...YYYYYYYYYY...',
    '..YYYYYYYYYYYY..',
    '.OOOOOOOOOOOOOO.',
    '................',
    '......OOOO......',
    '.......OO.......',
    '................',
  ]);

  static final translate = PixelArt(const [
    '................',
    '.SSSSSSSSS......',
    'SSSSSSSSSSS.....',
    'SSWWSSWWWSS.....',
    'SSSSSSSSSSS.....',
    'SSWWWSWWSSS.....',
    '.SSSSSSSSS......',
    '..SS..YYYYYYYYY.',
    '..S..YYYYYYYYYYY',
    '.....YYOOYYOOOYY',
    '.....YYYYYYYYYYY',
    '.....YYOOOYOOYYY',
    '......YYYYYYYYY.',
    '...........YY...',
    '............Y...',
    '................',
  ]);

  static final bullshit = PixelArt(const [
    '................',
    '................',
    '......YYYY......',
    '....LLYYYYOO....',
    '...LL......OO...',
    '..GL........RR..',
    '..G.....W....R..',
    '.GG....W.....RR.',
    '.G....W.......R.',
    '.G...WW.......R.',
    '.G...WW.......R.',
    '................',
    '..gggggggggggg..',
    '..gPPPPPPPPPPg..',
    '..gggggggggggg..',
    '................',
  ]);

  static final camera = PixelArt(const [
    '................',
    '................',
    '....gggg........',
    '...gCCCCg...RR..',
    '.gggggggggggggg.',
    '.gCCCCCCCCCCCCg.',
    '.gCCCCgggggCCCg.',
    '.gCCCgSSSSSgCCg.',
    '.gCCCgSWSSSgCCg.',
    '.gCCCgSSSSSgCCg.',
    '.gCCCgSSSSSgCCg.',
    '.gCCCCgggggCCCg.',
    '.gCCCCCCCCCCCCg.',
    '.gggggggggggggg.',
    '................',
    '................',
  ]);

  static final bulb = PixelArt(const [
    '.W............W.',
    '.....YYYYYY.....',
    '....YYYYYYYY....',
    '...YYYWWYYYYY...',
    '...YYWYYYYYYY...',
    '...YYYYYYYYYY...',
    '...YYYYYYYYYY...',
    '....YYYYYYYY....',
    '.....YYYYYY.....',
    '......OOOO......',
    '......gggg......',
    '......CCCC......',
    '......gggg......',
    '.......gg.......',
    '................',
    '................',
  ]);

  static final brain = PixelArt(const [
    '................',
    '....RRRR.RRR....',
    '..RRPPPRRPPPRR..',
    '.RPPRPPPRPPPPPR.',
    '.RPRRRPPRPPRRPR.',
    'RPPPPPRPRPRPPPPR',
    'RPRPPPPPRPPPRPPR',
    'RPPRRPPPRPPPPPPR',
    'RPPPPPRPRPRRPPPR',
    '.RPPPPPPRPPPPPR.',
    '.RRPPRPPRPPRPPR.',
    '..RRRRPPRPPRRR..',
    '......RRRR......',
    '.......gg.......',
    '................',
    '................',
  ]);

  static final rocket = PixelArt(const [
    '.......WW.......',
    '......WCCW......',
    '......WCCW......',
    '.....WCSSCW.....',
    '.....WCSSCW.....',
    '.....WCCCCW.....',
    '.....WCCCCW.....',
    '.....WCCCCW.....',
    '....RWCCCCWR....',
    '...RRWCCCCWRR...',
    '...RR.WCCW.RR...',
    '...R..WWWW..R...',
    '......OYYO......',
    '.......OO.......',
    '.......O........',
    '................',
  ]);

  static final flame = PixelArt(const [
    '......OYYO......',
    '.....OYWWYO.....',
    '.....OYWWYO.....',
    '....ROYYYYOR....',
    '.....OOYYOO.....',
    '......ROOR......',
    '.......RR.......',
    '................',
  ]);

  static final phone = PixelArt(const [
    '................',
    '..GGG...........',
    '.GLLGG..........',
    '.GLGGG..........',
    '.GGGG.......G...',
    '.GGG.....G...G..',
    '.GGG......G..G..',
    '.GGGG......G.G..',
    '..GGGG.....G.G..',
    '...GGGG.........',
    '....GGGGG..GGG..',
    '.....GGGGGGGLGG.',
    '.......GGGGGLLG.',
    '.........GGGGGG.',
    '................',
    '................',
  ]);

  static final prompter = PixelArt(const [
    '................',
    '...WWWWWWWWWW...',
    '..WWggggggggWW..',
    '..WgSSSSSSSSgW..',
    '..Wg........gW..',
    '..WgSSSSSSg.gW..',
    '..Wg........gW..',
    '..WgSSSSSSSSgW..',
    '..Wg........gW..',
    '..WgSSSSS...gW..',
    '..Wg........gW..',
    '..WgSSSSSSS.gW..',
    '..WWggggggggWW..',
    '...WWWWWWWWWW...',
    '................',
    '................',
  ]);

  static final calendar = PixelArt(const [
    '................',
    '...W.....W......',
    '.RRWRRRRRWRR....',
    '.RRRRRRRRRRR....',
    '.WWWWWWWWWWW....',
    '.WgWgWgWgWgW....',
    '.WWWWWWWWWWW....',
    '.WgWgWgWOOOW....',
    '.WWWWWWWOOOW....',
    '.WgWgWgWOOOW....',
    '.WWWWWWWWWWW....',
    '...........SS...',
    '..........SWWS..',
    '..........SWgS..',
    '...........SS...',
    '................',
  ]);

  static final cart = PixelArt(const [
    '................',
    'YY..............',
    '.Y..............',
    '.YWWWWWWWWWWWW..',
    '.YWgGgGgYgYgW...',
    '..WgGgGgYgYgW...',
    '..WWWWWWWWWWW...',
    '..WgPgPgOgOW....',
    '...WWWWWWWWW....',
    '...W............',
    '...WWWWWWWWWW...',
    '................',
    '....gg.....gg...',
    '...gWWg...gWWg..',
    '....gg.....gg...',
    '................',
  ]);

  static final music = PixelArt(const [
    '................',
    '.........PPPPPP.',
    '......PPPPPPPPP.',
    '......PPPPP...P.',
    '......P.......P.',
    '......P.......P.',
    '......P.......P.',
    '......P.......P.',
    '......P....PPPP.',
    '......P...PPPPP.',
    '...PPPP...PPPPP.',
    '..PPPPP....PPP..',
    '..PPPPP.........',
    '...PPP..........',
    '................',
    '................',
  ]);

  static final read = PixelArt(const [
    '................',
    '....SSSSS.......',
    '...SS...SS......',
    '..SS.WWW.SS.....',
    '..S.W...W.S.....',
    '..S.WWWWW.S.....',
    '..S.W...W.S.....',
    '..SS.....SS.....',
    '...SS...SS......',
    '....SSSSSOO.....',
    '.........OOO....',
    '..........OOO...',
    '...........OOO..',
    '............OO..',
    '................',
    '................',
  ]);

  static final subtitles = PixelArt(const [
    '................',
    '................',
    '.WWWWWWWWWWWWWW.',
    '.W............W.',
    '.W............W.',
    '.W............W.',
    '.W............W.',
    '.W............W.',
    '.WWWWWWWWWWWWWW.',
    '................',
    '..YYYYYY.YYYY...',
    '................',
    '..WWWW.WWWWWWW..',
    '................',
    '................',
    '................',
  ]);

  static final cards = PixelArt(const [
    '................',
    '.....GGGGGGGGG..',
    '.....GLLLLLLLG..',
    '..WWWWWWWWWLLG..',
    '..WgggggggWLLG..',
    '..Wg.....gWLLG..',
    '..Wg.SSS.gWLLG..',
    '..Wg.S.S.gWLLG..',
    '..Wg.SSS.gWLLG..',
    '..Wg.S.S.gWLLG..',
    '..Wg.....gWGGG..',
    '..Wg.....gW.....',
    '..WgggggggW.....',
    '..WWWWWWWWW.....',
    '................',
    '................',
  ]);

  static final weather = PixelArt(const [
    '................',
    '...Y....Y.......',
    '....Y..Y........',
    '.Y...YYY...Y....',
    '..Y.YYYYY.Y.....',
    '....YYYYYW......',
    '...YYYYWWWWW....',
    'YY.YYYWWWWWWW...',
    '....WWWWWWWWWWW.',
    '...WWWWWWWWWWWW.',
    '..WWWWWWWWWWWWWW',
    '..WWWWWWWWWWWWWW',
    '...WWWWWWWWWWWW.',
    '.....S...S...S..',
    '....S...S...S...',
    '................',
  ]);

  static final compass = PixelArt(const [
    '.....WWWWWW.....',
    '...WW......WW...',
    '..W....RR....W..',
    '.W.....RR.....W.',
    '.W....RRRR....W.',
    'W.....RRRR.....W',
    'W.....RRRR.....W',
    'W......WW......W',
    'W......WW......W',
    'W.....gggg.....W',
    'W.....gggg.....W',
    '.W....gggg....W.',
    '.W.....gg.....W.',
    '..W....gg....W..',
    '...WW......WW...',
    '.....WWWWWW.....',
  ]);

  static final home = PixelArt(const [
    '................',
    '.......WW.......',
    '......WWWW......',
    '.....WWWWWW.....',
    '....WWWWWWWW....',
    '...WWWWWWWWWW...',
    '..WWWWWWWWWWWW..',
    '...WggggggggW...',
    '...WggggggggW...',
    '...WggYYgggOW...',
    '...WggYYgggOW...',
    '...WgggggggOW...',
    '...WgggggggggW..',
    '...WWWWWWWWWWW..',
    '................',
    '................',
  ]);

  static final arrow = PixelArt(const [
    '.......WW.......',
    '......WWWW......',
    '.....WWWWWW.....',
    '....WWWWWWWW....',
    '...WWWWWWWWWW...',
    '..WWWWWWWWWWWW..',
    '.WWWW.WWWW.WWWW.',
    '.WWW..WWWW..WWW.',
    '......WWWW......',
    '......WWWW......',
    '......WWWW......',
    '......WWWW......',
    '......WWWW......',
    '......WWWW......',
    '......WWWW......',
    '................',
  ]);

  static final meeting = PixelArt(const [
    '................',
    '...SS......OO...',
    '..SSSS....OOOO..',
    '..SSSS....OOOO..',
    '...SS......OO...',
    '..SSSS....OOOO..',
    '.SSSSSS..OOOOOO.',
    '................',
    '.WWWWWWWWWWWWWW.',
    '.WggggggggggggW.',
    '.WgYYYYg.YYYYgW.',
    '.WggggggggggggW.',
    '.WWWWWWWWWWWWWW.',
    '..W..........W..',
    '..W..........W..',
    '................',
  ]);

  static final eye = PixelArt(const [
    '................',
    '................',
    '................',
    '.....WWWWWW.....',
    '...WW......WW...',
    '..W...SSSS...W..',
    '.W...SSnnSS...W.',
    'W...SSnnnnSS...W',
    'W...SSnnWnSS...W',
    '.W...SSnnSS...W.',
    '..W...SSSS...W..',
    '...WW......WW...',
    '.....WWWWWW.....',
    '................',
    '................',
    '................',
  ]);

  static final qr = PixelArt(const [
    'WWWWWWW.W.WWWWWW',
    'W.....W...W....W',
    'W.WWW.W.W.W.WW.W',
    'W.WWW.W...W.WW.W',
    'W.WWW.W.W.W....W',
    'W.....W...WWWWWW',
    'WWWWWWW.W.......',
    '........W.W.W.W.',
    'W.W.WWW..W.WW.W.',
    '.W.W...W.W...W.W',
    'WWWWWWW..W.W.W..',
    'W.....W.W..WW.W.',
    'W.WWW.W..W....WW',
    'W.WWW.W.WW.W.W..',
    'W.....W...W.WW.W',
    'WWWWWWW.W.W.W.WW',
  ]);

  static final find = PixelArt(const [
    '................',
    '.....YYYY.......',
    '....YY..YY......',
    '....Y....Y......',
    '....YY..YY......',
    '.....YYYY.......',
    '......YY........',
    '......YY........',
    '......YYYY......',
    '......YY........',
    '......YYY.......',
    '......YY.....R..',
    '............RRR.',
    '...........RRRRR',
    '............RRR.',
    '.............R..',
  ]);

  static final moon = PixelArt(const [
    '................',
    '.....CCCC.......',
    '...CCCC.........',
    '..CCCC..........',
    '.CCCC...........',
    '.CCCC.......W...',
    '.CCCC......WWW..',
    '.CCCC.......W...',
    '.CCCCC..........',
    '..CCCCC.........',
    '..CCCCCCC.......',
    '...CCCCCCCCCC...',
    '....CCCCCCCC....',
    '......CCCC......',
    '................',
    '................',
  ]);

  static final gps = PixelArt(const [
    '................',
    '.....RRRRRR.....',
    '....RRRRRRRR....',
    '...RRRWWWWRRR...',
    '...RRWWWWWWRR...',
    '...RRWWWWWWRR...',
    '...RRRWWWWRRR...',
    '....RRRRRRRR....',
    '.....RRRRRR.....',
    '......RRRR......',
    '.......RR.......',
    '.......RR.......',
    '....gggggggg....',
    '..gg........gg..',
    '....gggggggg....',
    '................',
  ]);

  static final glasses = PixelArt(const [
    '................',
    '.....YYYYYY.....',
    '...YY......YY...',
    '.....YYYYYY.....',
    '................',
    '.SSSSS....SSSSS.',
    'SCCCCCS..SCCCCCS',
    'SCWCCCSSSSCWCCCS',
    'SCCCCCS..SCCCCCS',
    'SCCCCCS..SCCCCCS',
    '.SSSSS....SSSSS.',
    '................',
  ]);

  static final cursor = PixelArt(const [
    'Y.......',
    'YYY.....',
    'YYYYY...',
    'YYYYYYY.',
    'YYYYY...',
    'YYY.....',
    'Y.......',
  ]);

  static final up = PixelArt(const [
    '...W...',
    '..WWW..',
    '.WWWWW.',
    'WWWWWWW',
  ]);

  static final down = PixelArt(const [
    'WWWWWWW',
    '.WWWWW.',
    '..WWW..',
    '...W...',
  ]);

  /// « Vous êtes ici » (pointe vers le haut = direction de marche).
  static final me = PixelArt(const [
    '...Y...',
    '..YYY..',
    '.YYYYY.',
    'YYYYYYY',
    '..YYY..',
    '..YYY..',
  ]);

  static final card = PixelArt(const [
    '..OOOOOOOOOOO...',
    '..OYYYYYYYYYO...',
    '..OYssssssSYO...',
    '..OYsSSSSSsYO...',
    '..OYsSSWSSsYO...',
    '..OYsSWWWSsYO.Y.',
    '..OYsSSWSSsYO.YY',
    '..OYsSSSSSsYOYYY',
    '..OYssssssSYO.YY',
    '..OYYYYYYYYYO.Y.',
    '..OYggggggYYO...',
    '..OYYYYYYYYYO...',
    '..OYgggYYYYYO...',
    '..OYYYYYYgYYO...',
    '..OOOOOOOOOOO...',
    '................',
  ]);

  static final bigStar = PixelArt(const [
    '.......OO.......',
    '.......YO.......',
    '......YYYO......',
    '......YYYO......',
    '.....YWYYYO.....',
    'OOOOOYWYYYOOOOOO',
    '.OYYYWYYYYYYYYO.',
    '..OYYYYYYYYYYO..',
    '...OYYYYYYYYO...',
    '....OYYYYYYO....',
    '....OYYYYYYO....',
    '...OYYYOOYYYO...',
    '...OYYO..OYYO...',
    '..OYO......OYO..',
    '..OO........OO..',
    '................',
  ]);

  static final star = PixelArt(const [
    '..W..',
    '..W..',
    'WWYWW',
    '..W..',
    '..W..',
  ]);

  static final check = PixelArt(const [
    '.......G',
    '......GG',
    'G....GG.',
    'GG..GG..',
    '.GGGG...',
    '..GG....',
  ]);

  static final clock = PixelArt(const [
    '..SSSS..',
    '.S.WW.S.',
    'S..WW..S',
    'S..WWW.S',
    'S......S',
    '.S....S.',
    '..SSSS..',
  ]);

  // petits drapeaux (le noir allemand en gris foncé, visible sur fond sombre)
  static final flagDe = PixelArt(const ['bbbbbbbbbb', 'bbbbbbbbbb', 'RRRRRRRRRR', 'RRRRRRRRRR', 'YYYYYYYYYY', 'YYYYYYYYYY']);
  static final flagFr = PixelArt(const ['sssWWWRRRR', 'sssWWWRRRR', 'sssWWWRRRR', 'sssWWWRRRR', 'sssWWWRRRR', 'sssWWWRRRR']);
  static final flagLu = PixelArt(const ['RRRRRRRRRR', 'RRRRRRRRRR', 'WWWWWWWWWW', 'WWWWWWWWWW', 'SSSSSSSSSS', 'SSSSSSSSSS']);

  static final right = PixelArt(const ['W...', 'WW..', 'WWW.', 'WW..', 'W...']);
  static final downSmall = PixelArt(const ['WWWWW', '.WWW.', '..W..']);

  static final flag = PixelArt(const [
    'WWWWWWWW',
    'WgWgWgWW',
    'WWgWgWgW',
    'WgWgWgWW',
    'W.......',
    'W.......',
    'W.......',
  ]);
}

/// Flèches de guidage dessinées (si Google Maps ne fournit pas d'image), 24x24.
class NavArrows {
  static final straight = PixelArt(const [
    '...........G............',
    '..........GGG...........',
    '.........GGGGG..........',
    '........GGGGGGG.........',
    '.......GGGGGGGGG........',
    '......GGGGGGGGGGG.......',
    '.....GGGGGGGGGGGGG......',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '.........GGGGG..........',
    '........................',
  ]);

  static final right = PixelArt(const [
    '........................',
    '................G.......',
    '................GG......',
    '................GGG.....',
    '................GGGG....',
    '.....GGGGGGGGGGGGGGGG...',
    '.....GGGGGGGGGGGGGGGGG..',
    '.....GGGGGGGGGGGGGGGGGG.',
    '.....GGGGGGGGGGGGGGGGG..',
    '.....GGGGGGGGGGGGGGGG...',
    '.....GGGGG......GGGG....',
    '.....GGGGG......GGG.....',
    '.....GGGGG......GG......',
    '.....GGGGG......G.......',
    '.....GGGGG..............',
    '.....GGGGG..............',
    '.....GGGGG..............',
    '.....GGGGG..............',
    '.....GGGGG..............',
    '.....GGGGG..............',
    '.....GGGGG..............',
    '.....GGGGG..............',
    '.....GGGGG..............',
    '........................',
  ]);

  static final left = PixelArt([for (final r in right.rows) r.split('').reversed.join()]);

  static final uturn = PixelArt(const [
    '........................',
    '......GGGGGGGGGG........',
    '....GGGGGGGGGGGGGG......',
    '...GGGGGGGGGGGGGGGG.....',
    '..GGGGG........GGGGG....',
    '..GGGG..........GGGG....',
    '..GGGG..........GGGG....',
    '..GGGG..........GGGG....',
    '..GGGG..........GGGG....',
    '..GGGG..........GGGG....',
    '..GGGG.......GGGGGGGGGG.',
    '..GGGG........GGGGGGGG..',
    '..GGGG.........GGGGGG...',
    '..GGGG..........GGGG....',
    '..GGGG...........GG.....',
    '..GGGG..................',
    '..GGGG..................',
    '..GGGG..................',
    '..GGGG..................',
    '..GGGG..................',
    '..GGGG..................',
    '..GGGG..................',
    '..GGGG..................',
    '........................',
  ]);

  static final finish = PixelArt(const [
    '........................',
    '..WWWWWWWWWWWWWWWWWW....',
    '..WW..WW..WW..WW..WW....',
    '..WW..WW..WW..WW..WW....',
    '..WWWW..WW..WW..WW......',
    '..WWWW..WW..WW..WW......',
    '..WW..WW..WW..WW..WW....',
    '..WW..WW..WW..WW..WW....',
    '..WWWWWWWWWWWWWWWWWW....',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '..WW....................',
    '........................',
  ]);
}

/// La mascotte : les lunettes de l'icône, avec leur auréole (16x14).
class Mascot {
  static const _halo = ['.....YYYYYY.....', '...YY......YY...', '.....YYYYYY.....', '................'];
  static const _eyes = [
    '..SSSS....SSSS..',
    '.SWCCCSSSSWCCCS.',
    '.SCCCCS..SCCCCS.',
    '.SCCCCS..SCCCCS.',
    '..SSSS....SSSS..',
  ];

  static PixelArt _make(List<String> brows, List<String> eyes, List<String> mouth, String m) =>
      PixelArt([..._halo, ...brows, ...eyes, '................', ...mouth.map((r) => r.replaceAll('M', m))]);

  static const _smile = ['.PP..........PP.', '.....M....M.....', '......MMMM......'];
  static const _flat = ['.PP..........PP.', '................', '.....MMMMMM.....'];
  static const _oh = ['.PP..........PP.', '.......MM.......', '.......MM.......'];

  /// Contente (sur fond sombre : bouche blanche).
  static final happy = _make(['................'], _eyes, _smile, 'W');

  /// Contente, pour fond clair (bouche foncée).
  static final happyInk = _make(['................'], _eyes, _smile, 'n');

  /// Sourcils froncés : « mmh, c'est du pipeau ».
  static final frown = _make(['..PPP......PPP..'], _eyes, _flat, 'W');

  /// Bouche ronde : « j'écoute ».
  static final listening = _make(['................'], _eyes, _oh, 'W');

  /// Yeux fermés : en pause / endormie.
  static final sleeping = _make(['................'], [
    '................',
    '................',
    '.SSSSSS..SSSSSS.',
    '................',
    '................',
  ], _flat, 'W');

  static final sleepingInk = _make(['................'], [
    '................',
    '................',
    '.SSSSSS..SSSSSS.',
    '................',
    '................',
  ], _flat, 'n');
}


/// Tourne un dessin pixel art de [degrees] (sens horaire), au plus proche voisin.
PixelArt rotateArt(PixelArt a, double degrees) {
  final r = degrees * math.pi / 180;
  final c = math.cos(r), s = math.sin(r);
  final cx = (a.width - 1) / 2, cy = (a.height - 1) / 2;
  return PixelArt([
    for (var y = 0; y < a.height; y++)
      [
        for (var x = 0; x < a.width; x++)
          () {
            final dx = x - cx, dy = y - cy;
            final sx = (c * dx + s * dy + cx).round(), sy = (-s * dx + c * dy + cy).round();
            return sx < 0 || sy < 0 || sx >= a.width || sy >= a.height ? '.' : a.rows[sy][sx];
          }(),
      ].join(),
  ]);
}

/// Flèche pixel art nette pointant vers [degrees] (0 = haut, sens horaire), en [n]x[n].
PixelArt arrowArt(double degrees, {int n = 24, String c = 'W'}) {
  final r = degrees * math.pi / 180;
  final cs = math.cos(r), sn = math.sin(r);
  final half = n / 2;
  bool inside(double x, double y) {
    // repère de la flèche pointant vers le haut, centré, unité = demi-taille
    final u = cs * x + sn * y, v = -sn * x + cs * y; // rotation inverse
    if (v >= -1.0 && v <= -0.1) return u.abs() <= (v + 1.0) * 0.75; // pointe
    if (v > -0.1 && v <= 0.95) return u.abs() <= 0.22; // tige
    return false;
  }

  return PixelArt([
    for (var y = 0; y < n; y++)
      [
        for (var x = 0; x < n; x++) inside((x + 0.5 - half) / half, (y + 0.5 - half) / half) ? c : '.',
      ].join(),
  ]);
}
