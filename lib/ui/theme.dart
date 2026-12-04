import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../render/pixel.dart';

/// Couleurs et polices de l'app (piste « C+ » : clair, rond, avec des touches
/// pixel art). Chaque mode a une teinte claire (fond) et une teinte foncée (texte).
class Px {
  static const bg = Color(0xFFF4F1EC);
  static const ink = Color(0xFF17161C);
  static const sub = Color(0xFF6B6874);
  static const faint = Color(0xFF8A8794);
  static const line = Color(0xFFE3DED5);
  static const card = Color(0xFFFFFFFF);
  static const dark = Color(0xFF17161C);
  static const dark2 = Color(0xFF2E2C35);
  static const onDark = Color(0xFFF4F1EC);
  static const onDarkSub = Color(0xFFA6A2AE);
  static const gold = Color(0xFFF2B544);
  static const mint = Color(0xFF8EE3B5);
  static const red = Color(0xFFE0484D);

  static const display = 'Sora';
  static const text = 'Inter';
  static const pixel = 'Pixel';

  static TextStyle title(double size, {Color color = ink, FontWeight weight = FontWeight.w700}) =>
      TextStyle(fontFamily: display, fontSize: size, color: color, fontWeight: weight, height: 1.15, letterSpacing: -0.3);

  static TextStyle body(double size, {Color color = ink, bool bold = false}) => TextStyle(
        fontFamily: text,
        fontSize: size,
        color: color,
        height: 1.3,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      );

  static TextStyle px(double size, {Color color = ink}) =>
      TextStyle(fontFamily: pixel, fontSize: size, color: color, height: 1.2, fontVariations: const [FontVariation('wght', 600)]);
}

ThemeData pxTheme() {
  final base = ThemeData.light(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: Px.bg,
    colorScheme: base.colorScheme.copyWith(primary: Px.ink, onPrimary: Px.onDark, secondary: Px.gold, surface: Px.bg, onSurface: Px.ink),
    textTheme: base.textTheme.apply(fontFamily: Px.text, bodyColor: Px.ink, displayColor: Px.ink),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Px.ink,
      inactiveTrackColor: Px.line,
      thumbColor: Px.ink,
      trackHeight: 5,
      overlayShape: RoundSliderOverlayShape(overlayRadius: 16),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Px.onDark : Px.sub),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Px.ink : Px.line),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Px.ink : Colors.transparent),
      checkColor: WidgetStateProperty.all(Px.onDark),
      side: const BorderSide(color: Px.sub, width: 1.5),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Px.bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Px.card,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: const BorderSide(color: Px.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: const BorderSide(color: Px.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: const BorderSide(color: Px.ink, width: 1.5)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
    snackBarTheme: const SnackBarThemeData(backgroundColor: Px.dark, behavior: SnackBarBehavior.floating),
    dividerColor: Px.line,
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Px.ink, linearTrackColor: Px.line),
  );
}

/// Carte arrondie. [tint] : fond coloré ; [bold] : contour noir et ombre décalée (élément « vedette »).
class PxCard extends StatelessWidget {
  const PxCard({
    super.key,
    required this.child,
    this.tint,
    this.bold = false,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.only(bottom: 12),
    this.radius = 22,
    this.onTap,
    this.shadow,
  });
  final Widget child;
  final Color? tint;
  final bool bold;
  final EdgeInsets padding, margin;
  final double radius;
  final VoidCallback? onTap;
  final Color? shadow;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tint ?? Px.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: bold ? Px.ink : (tint == null ? Px.line : Color.lerp(tint, Px.ink, 0.08)!), width: bold ? 2 : 1),
        boxShadow: bold ? [BoxShadow(color: shadow ?? Px.ink, offset: const Offset(4, 4))] : null,
      ),
      child: child,
    );
    return Padding(
      padding: margin,
      child: onTap == null
          ? box
          : Material(
              color: Colors.transparent,
              child: InkWell(borderRadius: BorderRadius.circular(radius), onTap: onTap, child: box),
            ),
    );
  }
}

/// Bouton pilule : plein (noir ou couleur) ou contour (blanc).
class PxButton extends StatelessWidget {
  const PxButton(this.label,
      {super.key, this.onPressed, this.filled = true, this.color, this.icon, this.small = false, this.expand = false});
  final String label;
  final VoidCallback? onPressed;
  final bool filled, small, expand;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final bg = filled ? (color ?? Px.ink) : Px.card;
    final fg = filled ? (ThemeData.estimateBrightnessForColor(bg) == Brightness.dark ? Px.onDark : Px.ink) : Px.ink;
    final b = Material(
      color: enabled ? bg : Px.line,
      shape: StadiumBorder(side: filled ? BorderSide.none : const BorderSide(color: Color(0xFFDDD7CD))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Container(
          height: small ? 40 : 50,
          padding: EdgeInsets.symmetric(horizontal: small ? 14 : 20),
          alignment: Alignment.center,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: small ? 16 : 19, color: enabled ? fg : Px.sub), const SizedBox(width: 8)],
            Flexible(
              child: Text(label,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: Px.body(small ? 13 : 15, color: enabled ? fg : Px.sub, bold: true)),
            ),
          ]),
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: b) : b;
  }
}

/// Petite étiquette pixel penchée, façon autocollant.
class Sticker extends StatelessWidget {
  const Sticker(this.text, {super.key, this.bg = Px.dark, this.fg = Px.gold, this.angle = 0.06});
  final String text;
  final Color bg, fg;
  final double angle;

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: angle,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
          child: Text(text.toUpperCase(), style: Px.px(12, color: fg)),
        ),
      );
}

/// Pastille d'état arrondie (« ● Connectées »).
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.bg = Px.dark2, this.fg = Px.onDark, this.dot, this.pixel = false});
  final String text;
  final Color bg, fg;
  final Color? dot;
  final bool pixel;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dot != null) ...[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 6),
          ],
          Text(text, style: pixel ? Px.px(12, color: fg) : Px.body(12, color: fg, bold: true)),
        ]),
      );
}

/// Titre de section.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 10, 2, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Text(text, style: Px.title(17))),
          if (trailing != null) Text(trailing!, style: Px.body(12, color: Px.sub)),
        ]),
      );
}

/// Ligne de réglage avec interrupteur.
class PxSwitch extends StatelessWidget {
  const PxSwitch({super.key, required this.label, this.help, required this.value, required this.onChanged});
  final String label;
  final String? help;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: Px.body(15, bold: true)),
              if (help != null) Text(help!, style: Px.body(13, color: Px.sub)),
            ]),
          ),
          const SizedBox(width: 10),
          Switch(value: value, onChanged: onChanged),
        ]),
      );
}

/// Ligne de réglage avec curseur.
class PxSlider extends StatelessWidget {
  const PxSlider({
    super.key,
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.onChangeEnd,
    this.help,
  });
  final String label, valueText;
  final String? help;
  final double value, min, max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label, style: Px.body(15, bold: true))),
            Text(valueText, style: Px.px(15, color: Px.ink)),
          ]),
          if (help != null) Text(help!, style: Px.body(13, color: Px.sub)),
          Slider(value: value.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: onChanged, onChangeEnd: onChangeEnd),
        ]),
      );
}

/// Choix parmi quelques options (pilules).
class PxChoice<T> extends StatelessWidget {
  const PxChoice({super.key, required this.options, required this.value, required this.onChanged});
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (v, label) in options) PxButton(label, small: true, filled: v == value, onPressed: () => onChanged(v)),
      ]);
}

/// Barre de progression arrondie.
class PxProgress extends StatelessWidget {
  const PxProgress(this.value, {super.key, this.color = Px.ink, this.height = 10});
  final double? value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: LinearProgressIndicator(value: value, minHeight: height, color: color, backgroundColor: const Color(0xFFEFEBE4)),
      );
}

/// Fond sombre à pois (texture du bandeau d'accueil).
class DotsPainter extends CustomPainter {
  const DotsPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFF2E2A3D);
    for (var y = 7.0; y < size.height; y += 14) {
      for (var x = 7.0; x < size.width; x += 14) {
        canvas.drawCircle(Offset(x, y), 1.2, p);
      }
    }
  }

  @override
  bool shouldRepaint(DotsPainter old) => false;
}

/// Le rond des lunettes, avec ce qui y est affiché (image exacte), ou un contenu de remplacement.
class LensView extends StatelessWidget {
  const LensView({super.key, this.image, this.size = 236, this.ring = const Color(0xFF2A2832), this.placeholder});
  final ui.Image? image;
  final double size;
  final Color ring;
  final Widget? placeholder;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: Colors.black, shape: BoxShape.circle, border: Border.all(color: ring, width: size > 100 ? 3 : 2)),
        child: ClipOval(
          child: image != null
              ? RawImage(image: image, width: size, height: size, fit: BoxFit.cover, filterQuality: FilterQuality.none)
              : Center(child: placeholder ?? const SizedBox()),
        ),
      );
}

/// Convertit l'image RGBA 256x256 d'un écran en image affichable.
Future<ui.Image> rgbaToImage(Uint8List rgba, {int width = 256, int height = 256}) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, width, height, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

/// Icône pixel art dans un rond coloré.
class IconBadge extends StatelessWidget {
  const IconBadge(this.art, {super.key, this.bg = Px.card, this.size = 44, this.scale = 2});
  final PixelArt art;
  final Color bg;
  final double size, scale;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: PixelArtView(art, scale: scale),
      );
}
