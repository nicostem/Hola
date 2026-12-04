import 'dart:typed_data';

import 'package:brilliant_msg/brilliant_msg.dart';
import 'package:flutter/widgets.dart';

/// Réduit une image RGBA à [colors] couleurs (les plus fréquentes) + 1
/// transparente, en sprite 16 couleurs avec sa propre palette.
/// Le noir étant invisible sur les lunettes, les couleurs très sombres sont éclaircies.
TxSprite rgbaToSprite(Uint8List rgba, int w, int h, {int colors = 15}) {
  final counts = <int, int>{};
  int key(int r, int g, int b) => ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
  for (var i = 0; i < w * h; i++) {
    if (rgba[i * 4 + 3] < 128) continue;
    final k = key(rgba[i * 4], rgba[i * 4 + 1], rgba[i * 4 + 2]);
    counts.update(k, (v) => v + 1, ifAbsent: () => 1);
  }
  final top = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(colors).map((e) => e.key);
  final cols = <List<int>>[];
  final palette = <int>[0, 0, 0];
  for (final k in top) {
    final c = [((k >> 8) & 15) * 17, ((k >> 4) & 15) * 17, (k & 15) * 17];
    if (c[0] + c[1] + c[2] < 40) {
      c[0] += 24;
      c[1] += 24;
      c[2] += 24;
    }
    cols.add(c);
    palette.addAll(c);
  }
  while (palette.length < 48) {
    palette.addAll([0, 0, 0]);
  }
  final pixels = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    if (rgba[i * 4 + 3] < 128) continue;
    final r = rgba[i * 4], g = rgba[i * 4 + 1], b = rgba[i * 4 + 2];
    var best = 0, bestD = 1 << 30;
    for (var j = 0; j < cols.length; j++) {
      final dr = r - cols[j][0], dg = g - cols[j][1], db = b - cols[j][2];
      final d = dr * dr * 3 + dg * dg * 4 + db * db * 2;
      if (d < bestD) {
        bestD = d;
        best = j + 1;
      }
    }
    pixels[i] = best;
  }
  return TxSprite(width: w, height: h, numColors: 16, paletteData: Uint8List.fromList(palette), pixelData: pixels);
}

/// Petite image RGBA affichée en gros pixels sur le téléphone.
class RgbaView extends StatelessWidget {
  const RgbaView(this.rgba, this.width, this.height, {super.key, this.scale = 2});
  final Uint8List rgba;
  final int width, height;
  final double scale;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(width * scale, height * scale), painter: _RgbaPainter(rgba, width, height, scale));
}

class _RgbaPainter extends CustomPainter {
  _RgbaPainter(this.rgba, this.w, this.h, this.s);
  final Uint8List rgba;
  final int w, h;
  final double s;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = false;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        if (rgba[i + 3] < 128) continue;
        p.color = Color.fromARGB(255, rgba[i], rgba[i + 1], rgba[i + 2]);
        canvas.drawRect(Rect.fromLTWH(x * s, y * s, s + 0.3, s + 0.3), p);
      }
    }
  }

  @override
  bool shouldRepaint(_RgbaPainter o) => o.rgba != rgba;
}
