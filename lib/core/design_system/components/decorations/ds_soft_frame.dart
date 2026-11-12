import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/components/decorations/ds_frame_shape.dart';
import 'package:ohara/core/design_system/foundation/motion/animations/scale_animations.dart';
import 'package:ohara/core/design_system/foundation/theme/extensions/color_extension.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_colors.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_spacing.dart';

/// Ohara's soft frame: the brand's tile language, as one reusable surface.
///
/// Taken from the reference stat tiles and applied everywhere a surface has
/// to feel like Ohara rather than like a generic card:
///
/// * **Outline**: the continuous-cornered [dsFramePath].
/// * **Glass**: a near-white fill that warms to a blush of the tone toward the
///   far corner, with a pearl sheen lying across the top-start corner.
/// * **Rim**: a double edge. A pearl-to-tone hairline outside, and a fainter
///   white line just inside it that fades toward the foot, like the bevel on
///   a glass tile.
/// * **Glow**: a wide, soft shadow in the tone itself, never grey, dropped a
///   few points so the tile floats.
/// * **Flourish**: one quiet botanical or silk detail tucked into a corner
///   ([DsFrameFlourish]). It is what makes the tile feel feminine. It is
///   drawn, so it tints with the tone and scales cleanly.
///
/// Content inside follows the same reference: an icon in a [DsIconHalo], the
/// figure in the display serif, a [DsHeartDivider], and the label.
enum DsFrameTone {
  /// Rose: the shopper's and the brand's default.
  rose,

  /// Champagne gold: a boutique, a premium figure.
  champagne,

  /// Mauve: the seller's and the console's workspaces.
  mauve,
}

/// The decorative detail tucked into one corner of a [DsSoftFrame].
enum DsFrameFlourish {
  none,

  /// A leafy sprig reaching in from the top-start corner.
  sprig,

  /// A five-petal blossom with a leaf, at the bottom-end corner.
  blossom,

  /// A fold of satin sweeping across the bottom-start corner.
  silk,

  /// A soft rising swell of colour at the bottom-end corner.
  swell;

  /// A flourish for the [index]th tile of a row, so neighbours differ.
  static DsFrameFlourish cycle(int index) {
    const order = [sprig, blossom, silk, swell];
    return order[index % order.length];
  }
}

/// The resolved colours of a [DsSoftFrame] in one tone and brightness.
@immutable
class DsSoftFrameColors {
  const DsSoftFrameColors({
    required this.fillTop,
    required this.fillBottom,
    required this.rimTop,
    required this.rimBottom,
    required this.bevel,
    required this.glow,
    required this.flourish,
    required this.flourishDeep,
    required this.ink,
    required this.halo,
  });

  /// The glass at the top-start corner.
  final Color fillTop;

  /// The glass at the bottom-end corner, warmed with the tone.
  final Color fillBottom;

  /// The outer hairline, from the top...
  final Color rimTop;

  /// ...to the foot.
  final Color rimBottom;

  /// The inner bevel line.
  final Color bevel;

  /// The soft tinted shadow under the tile.
  final Color glow;

  /// The flourish's light colour.
  final Color flourish;

  /// The flourish's deep colour.
  final Color flourishDeep;

  /// Icons, figures and hearts drawn on the tile.
  final Color ink;

  /// The blush behind an icon.
  final Color halo;

  static DsSoftFrameColors of(BuildContext context, DsFrameTone tone) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.dsColors;
    final (light, mid, deep, ink) = switch (tone) {
      DsFrameTone.rose => (
        DsColors.primary100,
        DsColors.primary300,
        DsColors.primary500,
        isDark ? DsColors.primary300 : DsColors.primary600,
      ),
      DsFrameTone.champagne => (
        DsColors.gold100,
        DsColors.gold300,
        DsColors.gold500,
        isDark ? DsColors.gold300 : DsColors.gold600,
      ),
      DsFrameTone.mauve => (
        DsColors.secondary100,
        DsColors.secondary300,
        DsColors.secondary500,
        isDark ? DsColors.secondary300 : DsColors.secondary600,
      ),
    };

    if (isDark) {
      final ground = colors.surfaceElevated;
      return DsSoftFrameColors(
        fillTop: Color.lerp(ground, DsColors.white, 0.04)!,
        fillBottom: Color.lerp(ground, deep, 0.16)!,
        rimTop: mid.withValues(alpha: 0.5),
        rimBottom: deep.withValues(alpha: 0.28),
        bevel: DsColors.white.withValues(alpha: 0.08),
        glow: DsColors.black.withValues(alpha: 0.4),
        flourish: mid.withValues(alpha: 0.32),
        flourishDeep: deep.withValues(alpha: 0.42),
        ink: ink,
        halo: deep.withValues(alpha: 0.22),
      );
    }
    return DsSoftFrameColors(
      fillTop: DsColors.white.withValues(alpha: 0.94),
      fillBottom: Color.lerp(DsColors.white, light, 0.75)!,
      rimTop: DsColors.white,
      rimBottom: mid.withValues(alpha: 0.75),
      bevel: DsColors.white.withValues(alpha: 0.85),
      glow: mid.withValues(alpha: 0.38),
      flourish: mid.withValues(alpha: 0.55),
      flourishDeep: deep.withValues(alpha: 0.62),
      ink: ink,
      halo: light,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DsSoftFrameColors &&
      other.fillTop == fillTop &&
      other.fillBottom == fillBottom &&
      other.rimTop == rimTop &&
      other.rimBottom == rimBottom &&
      other.bevel == bevel &&
      other.glow == glow &&
      other.flourish == flourish &&
      other.flourishDeep == flourishDeep &&
      other.ink == ink &&
      other.halo == halo;

  @override
  int get hashCode => Object.hash(
    fillTop,
    fillBottom,
    rimTop,
    rimBottom,
    bevel,
    glow,
    flourish,
    flourishDeep,
    ink,
    halo,
  );
}

/// A surface in Ohara's soft frame. See the library comment above for the
/// language.
///
/// Use it for any tile, card, panel or figure that should carry the brand:
/// stats, category tiles, store cards, empty states, highlights. For a
/// photograph cut to the frame, clip with [DsFrameClipper] instead; for a
/// Material ink surface, use [DsFrameBorder].
class DsSoftFrame extends StatelessWidget {
  const DsSoftFrame({
    super.key,
    required this.child,
    this.tone = DsFrameTone.rose,
    this.flourish = DsFrameFlourish.none,
    this.radius,
    this.padding = const EdgeInsets.all(DsSpacing.md),
    this.elevated = true,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;
  final DsFrameTone tone;
  final DsFrameFlourish flourish;

  /// The corner radius; defaults to [DsFrame.radiusFor] of the tile's size.
  final double? radius;
  final EdgeInsetsGeometry padding;

  /// Whether the tile casts its tinted glow. Off for a tile inside a tile.
  final bool elevated;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tile = CustomPaint(
      painter: DsSoftFramePainter(
        colors: DsSoftFrameColors.of(context, tone),
        flourish: flourish,
        radius: radius,
        elevated: elevated,
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
      child: Padding(padding: padding, child: child),
    );
    final tap = onTap;
    if (tap == null) {
      return semanticLabel == null
          ? tile
          : Semantics(label: semanticLabel, child: tile);
    }
    return DsScaleAnimations.tapScale(
      onTap: tap,
      pressedScale: 0.97,
      semanticLabel: semanticLabel,
      excludeChildSemantics: semanticLabel != null,
      child: tile,
    );
  }
}

/// Paints a [DsSoftFrame] into the full size it is given. Public so bespoke
/// painters can lay the same tile under their own drawing.
class DsSoftFramePainter extends CustomPainter {
  const DsSoftFramePainter({
    required this.colors,
    this.flourish = DsFrameFlourish.none,
    this.radius,
    this.elevated = true,
    this.rtl = false,
  });

  final DsSoftFrameColors colors;
  final DsFrameFlourish flourish;
  final double? radius;
  final bool elevated;

  /// Mirrors the flourish so "start" follows the reading direction.
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = (Offset.zero & size).deflate(0.6);
    final r = radius ?? DsFrame.radiusFor(rect.size);
    final path = dsFramePath(rect, radius: r);

    // The glow: wide, tinted, dropped so the tile floats.
    if (elevated) {
      final spread = math.min(18.0, size.shortestSide * 0.12);
      canvas.drawPath(
        path.shift(Offset(0, spread * 0.45)),
        Paint()
          ..color = colors.glow
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, spread),
      );
    }

    // The glass.
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: rtl ? Alignment.topRight : Alignment.topLeft,
          end: rtl ? Alignment.bottomLeft : Alignment.bottomRight,
          colors: [colors.fillTop, colors.fillBottom],
        ).createShader(rect),
    );

    canvas.save();
    canvas.clipPath(path);
    // A pearl sheen lying across the top-start corner.
    final sheenCenter = rtl ? rect.topRight : rect.topLeft;
    final sheenRadius = rect.longestSide * 0.7;
    canvas.drawCircle(
      sheenCenter,
      sheenRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            DsColors.white.withValues(alpha: 0.42),
            DsColors.white.withValues(alpha: 0),
          ],
        ).createShader(
          Rect.fromCircle(center: sheenCenter, radius: sheenRadius),
        ),
    );
    if (flourish != DsFrameFlourish.none) {
      if (rtl) {
        canvas.translate(size.width, 0);
        canvas.scale(-1, 1);
      }
      _paintFlourish(canvas, size, flourish, colors);
    }
    canvas.restore();

    // The rim: pearl to tone, then the inner bevel fading to the foot.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colors.rimTop, colors.rimBottom],
        ).createShader(rect),
    );
    const bevelInset = 2.2;
    canvas.drawPath(
      dsFramePath(
        rect.deflate(bevelInset),
        radius: DsFrame.nested(r, bevelInset),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colors.bevel, colors.bevel.withValues(alpha: 0)],
          stops: const [0, 0.7],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(DsSoftFramePainter old) =>
      old.colors != colors ||
      old.flourish != flourish ||
      old.radius != radius ||
      old.elevated != elevated ||
      old.rtl != rtl;
}

// ---------------------------------------------------------------------------
// Flourishes. Each is drawn in left-to-right space; the painter mirrors the
// canvas for right-to-left.
// ---------------------------------------------------------------------------

void _paintFlourish(
  Canvas canvas,
  Size size,
  DsFrameFlourish flourish,
  DsSoftFrameColors colors,
) {
  // Scaled from the shorter side, so a flourish never crowds a small tile.
  final u = size.shortestSide;
  switch (flourish) {
    case DsFrameFlourish.none:
      return;
    case DsFrameFlourish.sprig:
      _paintSprig(canvas, Offset.zero, u * 0.42, colors);
    case DsFrameFlourish.blossom:
      _paintBlossom(
        canvas,
        Offset(size.width - u * 0.1, size.height - u * 0.1),
        u * 0.12,
        colors,
      );
    case DsFrameFlourish.silk:
      _paintSilk(canvas, size, colors);
    case DsFrameFlourish.swell:
      _paintSwell(canvas, size, colors);
  }
}

/// A leaf whose base is at [base], pointing along [angle], [length] long.
Path _leaf(Offset base, double angle, double length) {
  final w = length * 0.36;
  final path = Path()
    ..moveTo(0, 0)
    ..quadraticBezierTo(length * 0.45, -w, length, 0)
    ..quadraticBezierTo(length * 0.45, w, 0, 0)
    ..close();
  final m = Matrix4.identity()
    ..translateByDouble(base.dx, base.dy, 0, 1)
    ..rotateZ(angle);
  return path.transform(m.storage);
}

void _paintSprig(
  Canvas canvas,
  Offset corner,
  double reach,
  DsSoftFrameColors colors,
) {
  // A stem curving in from the corner, leaves alternating along it.
  final start = corner + Offset(-reach * 0.05, reach * 0.62);
  final end = corner + Offset(reach * 0.78, reach * 0.06);
  final control = corner + Offset(reach * 0.22, reach * 0.12);
  final stem = Path()
    ..moveTo(start.dx, start.dy)
    ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
  final leafPaint = Paint()
    ..shader = LinearGradient(
      colors: [colors.flourishDeep, colors.flourish],
    ).createShader(Rect.fromPoints(corner, corner + Offset(reach, reach)));
  canvas.drawPath(
    stem,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, reach * 0.025)
      ..strokeCap = StrokeCap.round
      ..color = colors.flourishDeep,
  );
  final metric = stem.computeMetrics().first;
  const stops = [0.18, 0.34, 0.5, 0.66, 0.82];
  for (var i = 0; i < stops.length; i++) {
    final tangent = metric.getTangentForOffset(metric.length * stops[i]);
    if (tangent == null) continue;
    final side = i.isEven ? -1 : 1;
    final angle = -tangent.angle + side * 0.75;
    canvas.drawPath(
      _leaf(tangent.position, angle, reach * (0.3 - i * 0.025)),
      leafPaint,
    );
  }
  // The tip leaf.
  canvas.drawPath(
    _leaf(end, -metric.getTangentForOffset(metric.length)!.angle, reach * 0.2),
    leafPaint,
  );
}

void _paintBlossom(
  Canvas canvas,
  Offset center,
  double radius,
  DsSoftFrameColors colors,
) {
  // A leaf behind, reaching toward the start side.
  canvas.drawPath(
    _leaf(center, math.pi * 1.08, radius * 2.1),
    Paint()..color = colors.flourishDeep.withValues(alpha: 0.75),
  );
  // Five round petals.
  final petal = Paint()
    ..shader = RadialGradient(
      colors: [
        DsColors.white.withValues(alpha: 0.9),
        colors.flourish,
        colors.flourishDeep,
      ],
      stops: const [0, 0.55, 1],
    ).createShader(Rect.fromCircle(center: center, radius: radius * 1.5));
  for (var i = 0; i < 5; i++) {
    final a = -math.pi / 2 + i * math.pi * 2 / 5;
    final c = center + Offset(math.cos(a), math.sin(a)) * radius * 0.62;
    final m = Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..rotateZ(a + math.pi / 2);
    final oval = Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: radius * 0.95,
          height: radius * 1.2,
        ),
      );
    canvas.drawPath(oval.transform(m.storage), petal);
  }
  // The heart: a few gold stamens.
  final stamen = Paint()..color = DsColors.gold400.withValues(alpha: 0.9);
  for (var i = 0; i < 6; i++) {
    final a = i * math.pi / 3 + 0.3;
    canvas.drawCircle(
      center + Offset(math.cos(a), math.sin(a)) * radius * 0.22,
      math.max(0.8, radius * 0.06),
      stamen,
    );
  }
  canvas.drawCircle(
    center,
    radius * 0.12,
    Paint()..color = colors.flourishDeep,
  );
}

void _paintSilk(Canvas canvas, Size size, DsSoftFrameColors colors) {
  final w = size.width;
  final h = size.height;
  // Kept to the corner, so it never runs under a label.
  final u = size.shortestSide * 0.68;
  // The fold: a band whose two edges ripple out of the bottom-start corner.
  final band = Path()
    ..moveTo(0, h - u * 0.42)
    ..cubicTo(u * 0.22, h - u * 0.5, u * 0.28, h - u * 0.12, u * 0.72, h)
    ..lineTo(u * 0.32, h)
    ..cubicTo(u * 0.2, h - u * 0.1, u * 0.1, h - u * 0.2, 0, h - u * 0.16)
    ..close();
  final bounds = Rect.fromLTWH(0, h - u * 0.5, math.min(w, u * 0.75), u * 0.5);
  canvas.drawPath(
    band,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [colors.flourishDeep, colors.flourish, colors.flourishDeep],
        stops: const [0, 0.5, 1],
      ).createShader(bounds),
  );
  // The light along the crest of the satin.
  final crest = Path()
    ..moveTo(0, h - u * 0.33)
    ..cubicTo(u * 0.2, h - u * 0.4, u * 0.27, h - u * 0.1, u * 0.56, h);
  canvas.drawPath(
    crest,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, u * 0.025)
      ..strokeCap = StrokeCap.round
      ..color = DsColors.white.withValues(alpha: 0.55),
  );
}

void _paintSwell(Canvas canvas, Size size, DsSoftFrameColors colors) {
  final w = size.width;
  final h = size.height;
  // Kept to the corner, so it never runs under a label.
  final u = size.shortestSide * 0.72;
  for (var layer = 0; layer < 2; layer++) {
    final lift = u * (0.42 - layer * 0.14);
    final swell = Path()
      ..moveTo(w - u * (0.95 - layer * 0.2), h)
      ..cubicTo(w - u * 0.5, h - lift * 0.2, w - u * 0.2, h - lift * 0.6, w,
          h - lift)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      swell,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            (layer == 0 ? colors.flourish : colors.flourishDeep)
                .withValues(alpha: 0.55),
            colors.flourish.withValues(alpha: 0.12),
          ],
        ).createShader(Rect.fromLTWH(w - u, h - lift, u, lift)),
    );
  }
}

// ---------------------------------------------------------------------------
// Icon halo
// ---------------------------------------------------------------------------

/// The small detail beside a [DsIconHalo]'s icon.
enum DsHaloAccent {
  none,

  /// A small filled heart.
  heart,

  /// A cluster of three couture sparkles.
  sparkles,

  /// Three short strokes radiating, like a ping.
  glint,
}

/// An icon resting on a soft blush halo, with an optional [accent] at its
/// top-end. The leading mark of a [DsSoftFrame] tile.
class DsIconHalo extends StatelessWidget {
  const DsIconHalo({
    super.key,
    required this.icon,
    this.tone = DsFrameTone.rose,
    this.size = 44,
    this.accent = DsHaloAccent.none,
  });

  final IconData icon;
  final DsFrameTone tone;

  /// The halo's height; it is a little wider than tall.
  final double size;
  final DsHaloAccent accent;

  @override
  Widget build(BuildContext context) {
    final colors = DsSoftFrameColors.of(context, tone);
    return ExcludeSemantics(
      child: SizedBox(
        width: size * 1.5,
        height: size * 1.1,
        child: CustomPaint(
          painter: _HaloPainter(
            colors: colors,
            accent: accent,
            rtl: Directionality.of(context) == TextDirection.rtl,
          ),
          child: Center(
            child: Icon(icon, size: size * 0.56, color: colors.ink),
          ),
        ),
      ),
    );
  }
}

class _HaloPainter extends CustomPainter {
  const _HaloPainter({
    required this.colors,
    required this.accent,
    required this.rtl,
  });

  final DsSoftFrameColors colors;
  final DsHaloAccent accent;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final h = size.height / 1.1;
    final blob = Rect.fromCenter(center: center, width: h * 1.3, height: h);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rtl ? 0.14 : -0.14);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawOval(
      blob,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.2, -0.3),
          colors: [
            colors.halo.withValues(alpha: 0.95),
            colors.halo.withValues(alpha: 0.45),
          ],
        ).createShader(blob),
    );
    canvas.restore();

    if (accent == DsHaloAccent.none) return;
    final s = h * 0.24;
    final anchor = Offset(
      rtl ? center.dx - h * 0.62 : center.dx + h * 0.62,
      center.dy - h * 0.42,
    );
    final ink = Paint()..color = colors.ink;
    switch (accent) {
      case DsHaloAccent.none:
        break;
      case DsHaloAccent.heart:
        canvas.drawPath(
          dsHeartPath(Rect.fromCenter(center: anchor, width: s, height: s)),
          ink,
        );
      case DsHaloAccent.sparkles:
        final dir = rtl ? -1.0 : 1.0;
        drawDsSparkle(canvas, anchor, s * 0.55, ink);
        drawDsSparkle(
          canvas,
          anchor + Offset(dir * s * 0.55, s * 0.75),
          s * 0.32,
          ink,
        );
        drawDsSparkle(
          canvas,
          anchor + Offset(-dir * s * 0.35, s * 0.95),
          s * 0.24,
          ink,
        );
      case DsHaloAccent.glint:
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, s * 0.14)
          ..strokeCap = StrokeCap.round
          ..color = colors.ink;
        for (final a in const [-0.9, -0.2, 0.5]) {
          final angle = rtl ? math.pi - a : a;
          final d = Offset(math.cos(angle), math.sin(angle));
          canvas.drawLine(
            anchor + d * s * 0.2,
            anchor + d * s * 0.75,
            stroke,
          );
        }
    }
  }

  @override
  bool shouldRepaint(_HaloPainter old) =>
      old.colors != colors || old.accent != accent || old.rtl != rtl;
}

/// A four-point sparkle centred on [c], [r] from centre to tip.
void drawDsSparkle(Canvas canvas, Offset c, double r, Paint paint) {
  final k = r * 0.16;
  canvas.drawPath(
    Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + k, c.dy - k, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + k, c.dy + k, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - k, c.dy + k, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - k, c.dy - k, c.dx, c.dy - r)
      ..close(),
    paint,
  );
}

// ---------------------------------------------------------------------------
// Hearts
// ---------------------------------------------------------------------------

/// A soft, full heart filling [r].
Path dsHeartPath(Rect r) {
  final w = r.width;
  final h = r.height;
  final x = r.left;
  final y = r.top;
  return Path()
    ..moveTo(x + w / 2, y + h)
    ..cubicTo(x + w * 0.1, y + h * 0.68, x - w * 0.05, y + h * 0.32,
        x + w * 0.22, y + h * 0.12)
    ..cubicTo(x + w * 0.36, y + h * 0.02, x + w * 0.48, y + h * 0.1,
        x + w / 2, y + h * 0.24)
    ..cubicTo(x + w * 0.52, y + h * 0.1, x + w * 0.64, y + h * 0.02,
        x + w * 0.78, y + h * 0.12)
    ..cubicTo(x + w * 1.05, y + h * 0.32, x + w * 0.9, y + h * 0.68,
        x + w / 2, y + h)
    ..close();
}

/// A small drawn heart.
class DsHeart extends StatelessWidget {
  const DsHeart({super.key, this.size = 10, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _HeartPainter(color ?? context.dsColors.primary),
  );
}

class _HeartPainter extends CustomPainter {
  const _HeartPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    dsHeartPath(Offset.zero & size),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_HeartPainter old) => old.color != color;
}

/// Two fading hairlines meeting at a small heart: the reference tiles'
/// divider between a figure and what it counts.
class DsHeartDivider extends StatelessWidget {
  const DsHeartDivider({
    super.key,
    this.color,
    this.heartSize = 9,
    this.width,
  });

  final Color? color;
  final double heartSize;

  /// The divider's width; fills the line when null.
  final double? width;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.dsColors.primary;
    Widget line(bool fadeStart) {
      final stops = [tint.withValues(alpha: 0), tint.withValues(alpha: 0.4)];
      return Expanded(
        child: Container(
          height: 1,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: fadeStart ? stops : stops.reversed.toList(),
            ),
          ),
        ),
      );
    }

    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        child: Row(
          children: [
            line(true),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: DsSpacing.xxs),
              child: DsHeart(size: heartSize, color: tint),
            ),
            line(false),
          ],
        ),
      ),
    );
  }
}
