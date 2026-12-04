import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:brilliant_msg/brilliant_msg.dart';
import 'package:flutter/painting.dart';

import '../engines/languages.dart';
import 'pixel.dart';

/// Couleurs des lunettes = indices de la palette Halo par défaut, moins 1
/// (un pixel allumé d'un bitmap 1 bit prend l'indice 1 + décalage).
/// L'écran est additif : le noir est invisible (transparent).
class HaloColor {
  static const white = 0, grey = 1, red = 2, pink = 3, darkbrown = 4, brown = 5, orange = 6, yellow = 7;
  static const darkgreen = 8, green = 9, lightgreen = 10, nightblue = 11, seablue = 12, skyblue = 13;
  static const cloudblue = 14;

  /// Couleur RGB d'un indice (pour le miroir du téléphone).
  static int rgb(int c) => haloPalette[(c + 1).clamp(1, 15)];
}

/// Polices des lunettes : « body » (texte) et « title » (titres).
/// Style net (Sora + Inter, par défaut) ou pixel art (Pixelify + Press Start).
enum HaloFont { pixel, arcade }

class HaloFonts {
  /// Vrai : polices nettes et rondes ; faux : polices pixel art.
  static bool readable = true;

  /// Texte lissé (4 niveaux d'intensité) plutôt qu'en 1 bit.
  static bool smooth = true;
}

TextStyle haloStyle(double size, {bool bold = false, HaloFont font = HaloFont.pixel}) {
  if (HaloFonts.readable) {
    final title = font == HaloFont.arcade;
    return TextStyle(
      fontFamily: title ? 'Sora' : 'Inter',
      fontSize: title ? size * 1.25 : size,
      fontWeight: title ? FontWeight.w700 : (bold ? FontWeight.w700 : FontWeight.w500),
      letterSpacing: title ? 0.2 : 0.1,
      color: const Color(0xFFFFFFFF),
      height: 1.12,
    );
  }
  return TextStyle(
    fontFamily: font == HaloFont.arcade ? 'Arcade' : 'Pixel',
    fontSize: size,
    fontVariations: font == HaloFont.pixel ? [FontVariation('wght', bold ? 700 : 450)] : null,
    letterSpacing: font == HaloFont.arcade ? 0 : 0.4,
    color: const Color(0xFFFFFFFF),
    height: font == HaloFont.arcade ? 1.35 : 1.12,
  );
}

/// Rectangle plein (dessiné par les lunettes : rien à envoyer).
class Shape {
  const Shape(this.x, this.y, this.w, this.h, this.color);
  final int x, y, w, h, color;
}

/// Arc de cercle (dessiné par les lunettes). Angles en degrés, 0 = haut,
/// sens horaire ; [to] < [from] passe par le haut (ex. 330 → 30).
class Arc {
  const Arc(this.from, this.to, this.color, {this.r = 120, this.cx = 128, this.cy = 128, this.thickness = 3});
  final int from, to, color, r, cx, cy, thickness;
}

/// Dessin pixel art (16 couleurs, palette Halo) à la position donnée, zoomé.
class Art {
  const Art(this.art, this.x, this.y, {this.scale = 1});
  final PixelArt art;
  final int x, y, scale;
  int get w => art.width * scale;
  int get h => art.height * scale;
}

/// Image en 1 bit (ex. flèche de Google Maps) : [pixels] 0/1, ligne par ligne.
class Mono {
  const Mono(this.pixels, this.width, this.height, this.x, this.y, this.color, {this.scale = 1});
  final Uint8List pixels;
  final int width, height, x, y, color, scale;
}

/// Image avec sa propre palette (ex. aperçu d'une photo, icône d'app, carte).
class Picture {
  const Picture(this.sprite, this.x, this.y, {this.scale = 1});
  final TxSprite sprite;
  final int x, y, scale;
}

/// Texte placé librement. [x] = centre si [centered], sinon bord gauche.
class Label {
  const Label(this.text, this.x, this.y, this.color, this.size,
      {this.font = HaloFont.pixel, this.bold = false, this.centered = true, this.maxWidth});
  final String text;
  final int x, y, color;
  final double size;
  final HaloFont font;
  final bool bold, centered;
  final int? maxWidth;
}

/// Bloc de texte mis en page automatiquement dans l'écran rond.
class Block {
  const Block(this.text, this.color, this.size, {this.bold = false, this.maxLines, this.font = HaloFont.pixel});
  final String text;
  final int color;
  final double size;
  final bool bold;
  final int? maxLines;
  final HaloFont font;
}

// ------------------------------------------------------------ décors

/// L'anneau de Halo : un cercle fin et sombre sur le bord, et un arc de
/// couleur (centré sur [at] degrés, large de [span]) qui porte l'info.
List<Arc> haloRing(int accent, {int at = 0, int span = 56, int r = 120, int thickness = 5}) {
  int norm(int a) => ((a % 360) + 360) % 360;
  return [
    Arc(0, 358, HaloColor.darkbrown, r: r + 4, thickness: 2),
    Arc(norm(at - span ~/ 2), norm(at + span ~/ 2), accent, r: r, thickness: thickness),
  ];
}

/// Petites étincelles pixel autour d'un point de l'anneau.
List<Shape> sparkles(int at, {int r = 120, int color = HaloColor.yellow}) {
  final out = <Shape>[];
  for (final (da, dr, s, c) in [(-34, 9, 4, HaloColor.white), (31, 7, 3, color), (40, -9, 4, HaloColor.skyblue)]) {
    final a = (at + da) * math.pi / 180;
    out.add(Shape((128 + (r + dr) * math.sin(a)).round(), (128 - (r + dr) * math.cos(a)).round(), s, s, c));
  }
  return out;
}

/// Confettis pixel sur l'anneau (fête !).
List<Shape> confetti({int seed = 4, int count = 44}) {
  final rnd = math.Random(seed);
  const colors = [HaloColor.yellow, HaloColor.skyblue, HaloColor.pink, HaloColor.lightgreen, HaloColor.white, HaloColor.orange];
  return [
    for (var i = 0; i < count; i++)
      () {
        final a = rnd.nextDouble() * 2 * math.pi, r = 100 + rnd.nextDouble() * 26;
        final s = [3, 4, 5, 6][rnd.nextInt(4)];
        return Shape((128 + r * math.cos(a)).round(), (128 + r * math.sin(a)).round(), s, s, colors[rnd.nextInt(colors.length)]);
      }(),
  ];
}

/// Ligne pointillée horizontale centrée (séparateur rétro).
List<Shape> dottedLine(int y, int color, {int width = 120, int dot = 3, int gap = 3}) {
  final out = <Shape>[];
  final x0 = 128 - width ~/ 2;
  for (var x = x0; x < x0 + width; x += dot + gap) {
    out.add(Shape(x, y, dot, dot, color));
  }
  return out;
}

/// Drapeau simplifié d'une langue (bandes ou croix nordique).
List<Shape> flag(String lang, int x, int y, {int w = 42, int h = 27}) {
  final f = languageOf(lang).flag;
  if (f.cross != null) {
    final t = math.max(3, h ~/ 5);
    final vx = x + w * 3 ~/ 8 - t ~/ 2;
    return [Shape(x, y, w, h, f.crossBg!), Shape(x, y + h ~/ 2 - t ~/ 2, w, t, f.cross!), Shape(vx, y, t, h, f.cross!)];
  }
  final n = f.colors.length;
  final out = <Shape>[];
  for (var i = 0; i < n; i++) {
    if (f.vertical) {
      final x0 = x + w * i ~/ n, x1 = x + w * (i + 1) ~/ n;
      out.add(Shape(x0, y, x1 - x0, h, f.colors[i]));
    } else {
      final y0 = y + h * i ~/ n, y1 = y + h * (i + 1) ~/ n;
      out.add(Shape(x, y0, w, y1 - y0, f.colors[i]));
    }
  }
  return out;
}

/// Flèche en escalier (→) dont la pointe est en x+w.
List<Shape> arrowRight(int x, int y, {int w = 22, int h = 14, int color = HaloColor.white}) {
  final cy = y + h ~/ 2;
  final out = <Shape>[Shape(x, cy - 2, w - 7, 4, color)];
  for (var i = 0; i < 7; i++) {
    final half = (h ~/ 2) - i;
    if (half <= 0) break;
    out.add(Shape(x + w - 8 + i, cy - half, 1, half * 2, color));
  }
  return out;
}

/// En-tête « drapeau entendu → drapeau de l'utilisateur », centré en haut.
List<Shape> flagsHeader(String heard, String mine, {int y = 30}) {
  const fw = 36, fh = 23, gap = 8, aw = 20;
  const total = fw * 2 + gap * 2 + aw;
  final x0 = (256 - total) ~/ 2;
  return [
    ...flag(heard, x0, y, w: fw, h: fh),
    ...arrowRight(x0 + fw + gap, y + 4, w: aw, h: 14),
    ...flag(mine, x0 + fw + gap + aw + gap, y, w: fw, h: fh),
  ];
}

const flagsBottom = 62.0;

/// Jauge du Bullshit-o-mètre sur l'anneau : 5 arcs du vert au rose sur le
/// haut du cercle, et un curseur blanc au [score] (0..100).
List<Arc> gaugeRing(int? score) {
  const colors = [HaloColor.green, HaloColor.lightgreen, HaloColor.yellow, HaloColor.orange, HaloColor.pink];
  final out = <Arc>[];
  for (var i = 0; i < 5; i++) {
    final a0 = -90 + i * 36 + 2, a1 = -90 + (i + 1) * 36 - 2;
    out.add(Arc((a0 + 360) % 360, (a1 + 360) % 360, colors[i], r: 118, thickness: 7));
  }
  if (score != null) {
    final a = ((-90 + score.clamp(0, 100) * 1.8).round() + 360) % 360;
    out.add(Arc((a - 3 + 360) % 360, (a + 3) % 360, HaloColor.white, r: 118, thickness: 13));
  }
  return out;
}

class _Line {
  _Line(this.text, this.x, this.y, this.w, this.h, this.color, this.style);
  final String text;
  final int x, y, w, h, color;
  final TextStyle style;
}

class Screen {
  Screen(this.header, this.sprites, this.preview);
  final Uint8List header;
  final List<Uint8List> sprites;

  /// Image exacte de l'écran (256x256 RGBA), pour le miroir sur le téléphone.
  final Uint8List preview;

  /// Messages à envoyer, dans l'ordre, sur le code 0x40.
  List<Uint8List> get messages => [header, ...sprites];
}

const _size = 256.0;
const _center = _size / 2;
const _radius = _size / 2 - 12;
const _top = 24.0;
const _bottom = _size - 14;
const _gap = 7.0;

TextStyle _style(Block b, double scale) => haloStyle(
      math.max(9, (b.size * scale).roundToDouble()),
      bold: b.bold,
      font: b.font,
    );

TextPainter _painter(String text, TextStyle style) =>
    TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr, maxLines: 1)..layout();

(int, int)? _chord(double y, double h) {
  final worst = math.max((y - _center).abs(), (y + h - _center).abs());
  if (worst >= _radius) return null;
  final half = math.sqrt(_radius * _radius - worst * worst);
  return ((half * 2).floor(), (_center - half).floor());
}

int _breakIndex(String text, TextStyle style, int width) {
  if (_painter(text, style).width <= width) return text.length;
  final words = text.split(' ');
  var cut = 0;
  var line = '';
  for (final w in words) {
    final cand = line.isEmpty ? w : '$line $w';
    if (_painter(cand, style).width > width) break;
    line = cand;
    cut = line.length;
  }
  if (cut > 0) return cut;
  var i = 1;
  while (i < text.length && _painter(text.substring(0, i + 1), style).width <= width) {
    i++;
  }
  return i;
}

(List<_Line>, double, bool) _layout(List<Block> blocks, double scale, double startY, double bottom, bool force) {
  final out = <_Line>[];
  var y = startY;
  for (final b in blocks) {
    var text = b.text.trim().split(RegExp(r'\s+')).join(' ');
    if (text.isEmpty) continue;
    final style = _style(b, scale);
    final lh = _painter('Hg', style).height;
    var n = 0;
    while (text.isNotEmpty) {
      final chord = _chord(y, lh);
      if (y + lh > bottom || chord == null || chord.$1 < lh * 2) {
        return (out, y, false);
      }
      final (width, x) = chord;
      final lastAllowed = b.maxLines != null && n + 1 >= b.maxLines!;
      final cut = _breakIndex(text, style, width);
      var lineText = text.substring(0, cut).trim();
      var rest = text.substring(cut).trim();
      final next = _chord(y + lh, lh);
      if (rest.isNotEmpty && (lastAllowed || (force && (next == null || y + 2 * lh > bottom)))) {
        if (!force && !lastAllowed) return (out, y, false);
        while (lineText.isNotEmpty && _painter('$lineText…', style).width > width) {
          lineText = lineText.substring(0, lineText.length - 1);
        }
        lineText = '${lineText.replaceAll(RegExp(r'[ ,.;:]+$'), '')}…';
        rest = '';
      }
      final tw = _painter(lineText, style).width.ceil();
      out.add(_Line(lineText, x + (width - tw) ~/ 2, y.floor(), tw, lh.ceil(), b.color, style));
      y += lh;
      n++;
      text = rest;
    }
    y += _gap * scale;
  }
  return (out, y - _gap * scale, true);
}

/// Vrai si [blocks] tient dans l'écran sans descendre sous [minScale].
bool fits(List<Block> blocks, {double top = _top, double bottom = _bottom, double minScale = 1.0}) {
  for (final s in const [1.0, 0.9, 0.8, 0.7]) {
    if (s < minScale - 1e-6) break;
    if (_layout(blocks, s, top, bottom, false).$3) return true;
  }
  return false;
}

/// Découpe un long texte en pages qui tiennent chacune en grand.
List<String> paginate(String text, Block Function(String) make,
    {double top = _top, double bottom = _bottom, double minScale = 0.9}) {
  final words = text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final pages = <String>[];
  var cur = <String>[];
  for (final w in words) {
    final cand = [...cur, w].join(' ');
    if (cur.isEmpty || fits([make(cand)], top: top, bottom: bottom, minScale: minScale)) {
      cur.add(w);
    } else {
      pages.add(cur.join(' '));
      cur = [w];
    }
  }
  if (cur.isNotEmpty) pages.add(cur.join(' '));
  return pages;
}

/// Compose un écran : décors ([arcs], [shapes], [pictures], [arts], [monos]),
/// textes placés ([labels]) et blocs de texte mis en page entre [top] et [bottom].
/// [overlay] : dessine par-dessus l'écran actuel au lieu de l'effacer.
Future<Screen> renderScreen(
  List<Block> blocks, {
  List<Shape> shapes = const [],
  List<Arc> arcs = const [],
  List<Art> arts = const [],
  List<Mono> monos = const [],
  List<Picture> pictures = const [],
  List<Label> labels = const [],
  double top = _top,
  double bottom = _bottom,
  bool overlay = false,
}) async {
  const scales = [1.0, 0.9, 0.8, 0.7];
  List<_Line> lines = [];
  if (blocks.isNotEmpty) {
    List<_Line>? found;
    for (final s in scales) {
      final (l, end, ok) = _layout(blocks, s, top, bottom, false);
      if (ok) {
        found = l;
        final start = math.max(top, top + (bottom - end) / 2);
        if (start > top + 1) {
          final (centered, _, ok2) = _layout(blocks, s, start, bottom, false);
          if (ok2) found = centered;
        }
        break;
      }
    }
    lines = found ?? _layout(blocks, scales.last, top, bottom, true).$1;
  }

  // textes placés librement
  for (final lb in labels) {
    final style = haloStyle(lb.size, bold: lb.bold, font: lb.font);
    var text = lb.text;
    if (lb.maxWidth != null) {
      while (text.length > 1 && _painter(text, style).width > lb.maxWidth!) {
        text = '${text.substring(0, text.length - 2)}…';
      }
    }
    final p = _painter(text, style);
    final w = p.width.ceil(), h = p.height.ceil();
    final x = lb.centered ? lb.x - w ~/ 2 : lb.x;
    lines.add(_Line(text, x, lb.y, w, h, lb.color, style));
  }

  final mirror = _Mirror();
  final items = <List<int>>[];
  final sprites = <Uint8List>[];
  List<int> u16(int v) => [(v >> 8) & 0xFF, v & 0xFF];
  void add(int x, int y, int color, int scale, bool own, TxSprite sprite) {
    items.add([...u16(x.clamp(0, 255)), ...u16(y.clamp(0, 255)), 0, 0, 0, 0, color,
      ((scale.clamp(1, 16)) - 1) | (own ? 0x10 : 0)]);
    sprites.add(sprite.pack());
    mirror.sprite(sprite, x, y, scale, own ? null : color);
  }

  // arcs et rectangles : dessinés directement par les lunettes, rien d'autre à envoyer
  for (final a in arcs) {
    final h = ((a.from ~/ 2) << 8) | (a.to ~/ 2);
    items.add([...u16(a.cx), ...u16(a.cy), ...u16(a.r), ...u16(h), a.color, 0x40 | (a.thickness.clamp(1, 16) - 1)]);
    mirror.arc(a);
  }
  for (final sh in shapes) {
    if (sh.w <= 0 || sh.h <= 0) continue;
    items.add([...u16(sh.x.clamp(0, 255)), ...u16(sh.y.clamp(0, 255)), ...u16(sh.w), ...u16(sh.h), sh.color, 0x20]);
    mirror.rect(sh.x, sh.y, sh.w, sh.h, HaloColor.rgb(sh.color));
  }
  for (final p in pictures) {
    add(p.x, p.y, 0, p.scale, true, p.sprite);
  }
  for (final a in arts) {
    add(a.x, a.y, 0, a.scale, true, a.art.sprite);
  }
  for (final m in monos) {
    add(m.x, m.y, m.color, m.scale, false, TxSprite(
      width: m.width,
      height: m.height,
      numColors: 2,
      paletteData: Uint8List.fromList([0, 0, 0, 255, 255, 255]),
      pixelData: m.pixels,
    ));
  }
  for (final ln in lines) {
    add(ln.x, ln.y, ln.color, 1, HaloFonts.smooth, await _rasterize(ln));
  }
  if (items.length > 255) throw Exception('écran trop chargé (${items.length} éléments)');

  final header = BytesBuilder()..add([overlay ? 0xFE : 0xFF, items.length]);
  for (final it in items) {
    header.add(it);
  }
  return Screen(header.toBytes(), sprites, mirror.rgba);
}

/// Reproduit, pixel pour pixel, ce que les lunettes dessinent.
class _Mirror {
  final rgba = Uint8List(256 * 256 * 4);

  void _px(int x, int y, int c) {
    if (x < 0 || y < 0 || x > 255 || y > 255) return;
    final i = (y * 256 + x) * 4;
    rgba[i] = (c >> 16) & 0xFF;
    rgba[i + 1] = (c >> 8) & 0xFF;
    rgba[i + 2] = c & 0xFF;
    rgba[i + 3] = 255;
  }

  void rect(int x, int y, int w, int h, int c) {
    for (var j = 0; j < h; j++) {
      for (var i = 0; i < w; i++) {
        _px(x + i, y + j, c);
      }
    }
  }

  void arc(Arc a) {
    var a1 = a.to.toDouble();
    if (a1 <= a.from) a1 += 360;
    final th = a.thickness, half = th ~/ 2;
    final step = math.max(0.4, (th * 0.8) / (a.r * math.pi / 180));
    final c = HaloColor.rgb(a.color);
    for (var d = a.from.toDouble(); d <= a1; d += step) {
      final rad = d * math.pi / 180;
      rect((a.cx + a.r * math.sin(rad)).round() - half, (a.cy - a.r * math.cos(rad)).round() - half, th, th, c);
    }
  }

  /// [offset] : couleur d'un sprite sans palette propre (1 bit ou lissé) ; null = sa palette.
  void sprite(TxSprite s, int x, int y, int scale, int? offset) {
    final pal = s.paletteData;
    for (var j = 0; j < s.height; j++) {
      for (var i = 0; i < s.width; i++) {
        final v = s.pixelData[j * s.width + i];
        if (v == 0) continue;
        final int c;
        if (offset != null) {
          c = haloPalette[(v + offset).clamp(1, 15)];
        } else {
          c = (pal[v * 3] << 16) | (pal[v * 3 + 1] << 8) | pal[v * 3 + 2];
        }
        rect(x + i * scale, y + j * scale, scale, scale, c);
      }
    }
  }
}

Future<TxSprite> _rasterize(_Line ln) async {
  final w = math.max(1, ln.w), h = math.max(1, ln.h);
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const Color(0xFF000000));
  _painter(ln.text, ln.style).paint(canvas, Offset.zero);
  final img = await rec.endRecording().toImage(w, h);
  final rgba = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  img.dispose();
  final pixels = Uint8List(w * h);
  if (!HaloFonts.smooth) {
    for (var i = 0; i < w * h; i++) {
      pixels[i] = rgba.getUint8(i * 4) >= 128 ? 1 : 0;
    }
    return TxSprite(
      width: w,
      height: h,
      numColors: 2,
      paletteData: Uint8List.fromList([0, 0, 0, 255, 255, 255]),
      pixelData: pixels,
    );
  }
  // texte lissé : 3 intensités de la couleur du texte + transparent
  for (var i = 0; i < w * h; i++) {
    final v = rgba.getUint8(i * 4);
    pixels[i] = v < 45 ? 0 : (v < 120 ? 1 : (v < 195 ? 2 : 3));
  }
  final c = HaloColor.rgb(ln.color);
  final r = (c >> 16) & 0xFF, g = (c >> 8) & 0xFF, b = c & 0xFF;
  List<int> shade(double k) => [(r * k).round(), (g * k).round(), (b * k).round()];
  return TxSprite(
    width: w,
    height: h,
    numColors: 4,
    paletteData: Uint8List.fromList([0, 0, 0, ...shade(0.35), ...shade(0.68), r, g, b]),
    pixelData: pixels,
  );
}

/// Largeur d'un texte avec un style des lunettes (pour placer des éléments).
double textWidth(String text, double size, {bool bold = false, HaloFont font = HaloFont.pixel}) =>
    _painter(text, haloStyle(size, bold: bold, font: font)).width;
