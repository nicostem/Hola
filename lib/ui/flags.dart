import 'package:flutter/widgets.dart';

import '../engines/languages.dart';
import '../render/screen.dart' show HaloColor;

/// Petit drapeau simplifié d'une langue (mêmes formes que dans les lunettes).
class PixelFlag extends StatelessWidget {
  const PixelFlag(this.lang, {super.key, this.width = 30, this.height = 20});
  final String lang;
  final double width, height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: CustomPaint(size: Size(width, height), painter: _FlagPainter(languageOf(lang).flag)),
      );
}

class _FlagPainter extends CustomPainter {
  _FlagPainter(this.f);
  final FlagSpec f;

  Color _c(int halo) {
    // le gris des lunettes représente le noir (invisible là-bas) : ici on le remet en noir
    if (halo == HaloColor.grey) return const Color(0xFF17161C);
    return Color(0xFF000000 | HaloColor.rgb(halo));
  }

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..isAntiAlias = false;
    if (f.cross != null) {
      canvas.drawRect(Offset.zero & s, p..color = _c(f.crossBg!));
      final t = s.height / 5;
      canvas.drawRect(Rect.fromLTWH(0, s.height / 2 - t / 2, s.width, t), p..color = _c(f.cross!));
      canvas.drawRect(Rect.fromLTWH(s.width * 3 / 8 - t / 2, 0, t, s.height), p);
      return;
    }
    final n = f.colors.length;
    for (var i = 0; i < n; i++) {
      p.color = _c(f.colors[i]);
      if (f.vertical) {
        canvas.drawRect(Rect.fromLTWH(s.width * i / n, 0, s.width / n + 0.5, s.height), p);
      } else {
        canvas.drawRect(Rect.fromLTWH(0, s.height * i / n, s.width, s.height / n + 0.5), p);
      }
    }
    // contour discret pour les drapeaux clairs
    canvas.drawRect(
        (Offset.zero & s).deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x22000000));
  }

  @override
  bool shouldRepaint(_FlagPainter o) => o.f != f;
}
