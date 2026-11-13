import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/components/decorations/ds_botanicals.dart';
import 'package:ohara/core/design_system/components/decorations/ds_card_style.dart';
import 'package:ohara/core/design_system/components/decorations/ds_frame_shape.dart';
import 'package:ohara/core/design_system/foundation/motion/animations/scale_animations.dart';
import 'package:ohara/core/design_system/foundation/theme/extensions/color_extension.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_colors.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_spacing.dart';

/// A surface in Ohara's soft frame, dressed in one of the [DsCardStyle]s.
///
/// Layers, back to front: the tinted glow, the glass, a pearl sheen, the
/// style's ornaments (clipped to the frame), the double pearl rim, then
/// [child]. Ornaments sit under the content and take no part in layout or
/// hit-testing, so a decorated card behaves exactly like a plain one.
///
/// For a photograph cut to the frame, clip with [DsFrameClipper]; for
/// ornaments on a surface that is not a frame, use [DsOrnamentLayer].
class DsSoftFrame extends StatelessWidget {
  const DsSoftFrame({
    super.key,
    required this.child,
    this.style = DsCardStyle.blossom,
    this.density = DsOrnamentDensity.quiet,
    this.ornaments,
    this.radius,
    this.padding = const EdgeInsets.all(DsSpacing.md),
    this.elevated = true,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;
  final DsCardStyle style;
  final DsOrnamentDensity density;

  /// Replaces the style's own ornaments, for a card whose subject suggests
  /// one (a category of fabrics wants silk).
  final List<DsOrnamentSpec>? ornaments;

  /// The corner radius; defaults to [DsFrame.radiusFor] of the card's size.
  final double? radius;
  final EdgeInsetsGeometry padding;

  /// Whether the card casts its glow. Off for a card inside a card.
  final bool elevated;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final recipe = DsCardRecipe.of(context, style);
    final tile = CustomPaint(
      painter: DsSoftFramePainter(
        recipe: recipe,
        ornaments: ornaments ?? recipe.ornaments(density),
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

/// Paints a [DsSoftFrame]. Public so bespoke painters can lay the same card
/// under their own drawing.
class DsSoftFramePainter extends CustomPainter {
  const DsSoftFramePainter({
    required this.recipe,
    this.ornaments = const [],
    this.radius,
    this.elevated = true,
    this.rtl = false,
  });

  final DsCardRecipe recipe;
  final List<DsOrnamentSpec> ornaments;
  final double? radius;
  final bool elevated;

  /// Mirrors the ornaments so "start" follows the reading direction.
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = (Offset.zero & size).deflate(0.6);
    final r = radius ?? DsFrame.radiusFor(rect.size);
    final path = dsFramePath(rect, radius: r);

    // The glow: wide, tinted, dropped so the card floats.
    if (elevated) {
      final spread = math.min(18.0, size.shortestSide * 0.12);
      canvas.drawPath(
        path.shift(Offset(0, spread * 0.45)),
        Paint()
          ..color = recipe.glow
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
          colors: recipe.fill,
        ).createShader(rect),
    );

    canvas.save();
    canvas.clipPath(path);
    // A pearl sheen across the top-start corner; on deep glass, a softer one.
    paintDsLightBloom(
      canvas,
      rtl ? rect.topRight : rect.topLeft,
      rect.longestSide * 0.7,
      DsColors.white.withValues(alpha: recipe.onDark ? 0.14 : 0.4),
    );
    paintDsOrnaments(
      canvas,
      size,
      ornaments,
      recipe.inks,
      rtl: rtl,
      radius: r,
    );
    canvas.restore();

    // The rim: pearl to tone, then the inner bevel fading toward the foot.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [recipe.rimTop, recipe.rimBottom],
        ).createShader(rect),
    );
    if (recipe.bevel.a > 0) {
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
            colors: [recipe.bevel, recipe.bevel.withValues(alpha: 0)],
            stops: const [0, 0.7],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(DsSoftFramePainter old) =>
      old.recipe != recipe ||
      !_sameSpecs(old.ornaments, ornaments) ||
      old.radius != radius ||
      old.elevated != elevated ||
      old.rtl != rtl;
}

bool _sameSpecs(List<DsOrnamentSpec> a, List<DsOrnamentSpec> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Draws [ornaments] across a box of [size]. The canvas should already be
/// clipped to the surface. [radius] is the surface's corner radius, used by
/// [DsOrnamentKind.layers].
void paintDsOrnaments(
  Canvas canvas,
  Size size,
  List<DsOrnamentSpec> ornaments,
  DsOrnamentInks inks, {
  bool rtl = false,
  double? radius,
}) {
  if (ornaments.isEmpty || size.isEmpty) return;
  canvas.save();
  if (rtl) {
    canvas.translate(size.width, 0);
    canvas.scale(-1, 1);
  }
  final u = size.shortestSide;
  for (var i = 0; i < ornaments.length; i++) {
    final spec = ornaments[i];
    final ink = spec.opacity >= 1 ? inks : inks.fade(spec.opacity);
    final reach = u * spec.scale;
    switch (spec.kind) {
      case DsOrnamentKind.blobs:
        paintDsOrganicBlobs(canvas, size, ink, seed: i);
      case DsOrnamentKind.layers:
        _paintLayers(canvas, size, ink, radius ?? DsFrame.radiusFor(size));
      case DsOrnamentKind.silk:
        final h = size.height * spec.scale;
        paintDsSilk(
          canvas,
          Rect.fromLTWH(0, size.height - h, size.width, h),
          ink,
        );
      case DsOrnamentKind.ribbon:
        _inCorner(canvas, size, spec.corner, flipVertical: false, () {
          paintDsRibbonCurl(canvas, size, reach, ink);
        });
      case DsOrnamentKind.blossomBranch:
        _inCorner(canvas, size, spec.corner, () {
          paintDsBlossomBranch(canvas, reach, ink);
        });
      case DsOrnamentKind.leafSprig:
        _inCorner(canvas, size, spec.corner, () {
          paintDsLeafSprig(canvas, reach, ink);
        });
      case DsOrnamentKind.blossom:
        _inCorner(canvas, size, spec.corner, () {
          paintDsBlossom(
            canvas,
            Offset(reach * 0.72, reach * 0.72),
            reach,
            ink,
            turn: 0.3 + i,
          );
        });
      case DsOrnamentKind.petals:
        _inCorner(canvas, size, spec.corner, () {
          paintDsPetalDrift(
            canvas,
            Rect.fromLTWH(reach * 0.05, reach * 0.05, reach, reach),
            reach * 0.16,
            ink,
            count: 5,
            seed: i,
          );
        });
      case DsOrnamentKind.sparkles:
        _inCorner(canvas, size, spec.corner, () {
          paintDsSparkleField(
            canvas,
            Rect.fromLTWH(reach * 0.12, reach * 0.12, reach, reach),
            math.max(3, reach * 0.16),
            ink,
            seed: i,
          );
        });
      case DsOrnamentKind.bloom:
        final corner = _cornerPoint(size, spec.corner);
        paintDsLightBloom(canvas, corner, reach, ink.glow);
    }
  }
  canvas.restore();
}

Offset _cornerPoint(Size size, DsCorner corner) => switch (corner) {
  DsCorner.topStart => Offset.zero,
  DsCorner.topEnd => Offset(size.width, 0),
  DsCorner.bottomStart => Offset(0, size.height),
  DsCorner.bottomEnd => Offset(size.width, size.height),
};

/// Runs [draw] with the canvas turned so the ornament's own top-start corner
/// sits on [corner].
void _inCorner(
  Canvas canvas,
  Size size,
  DsCorner corner,
  void Function() draw, {
  bool flipVertical = true,
}) {
  final end = corner == DsCorner.topEnd || corner == DsCorner.bottomEnd;
  final bottom =
      corner == DsCorner.bottomStart || corner == DsCorner.bottomEnd;
  final flipY = flipVertical && bottom;
  canvas.save();
  canvas.translate(end ? size.width : 0, flipY ? size.height : 0);
  canvas.scale(end ? -1 : 1, flipY ? -1 : 1);
  draw();
  canvas.restore();
}

/// Translucent sheets inside a glass card: two offset frames, a little
/// rotated, like panes of frosted glass laid on each other.
void _paintLayers(Canvas canvas, Size size, DsOrnamentInks inks, double r) {
  final sheet = Paint()..color = inks.glow.withValues(alpha: inks.glow.a * 0.3);
  final edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = DsColors.white.withValues(alpha: 0.55 * inks.glow.a);
  for (final (dx, dy, turn) in const [(0.52, 0.42, -0.12), (0.62, 0.6, 0.1)]) {
    canvas.save();
    canvas.translate(size.width * dx, size.height * dy);
    canvas.rotate(turn);
    final pane = Rect.fromCenter(
      center: Offset.zero,
      width: size.width * 0.9,
      height: size.height * 0.75,
    );
    final path = dsFramePath(pane, radius: r);
    canvas.drawPath(path, sheet);
    canvas.drawPath(path, edge);
    canvas.restore();
  }
}

/// Ornaments on any surface: a card that is not a soft frame, a section, a
/// banner, a cover photograph.
///
/// The ornaments paint behind [child] (or in front with [foreground]) and are
/// clipped to the layer's own box (rounded by [borderRadius] when given).
class DsOrnamentLayer extends StatelessWidget {
  const DsOrnamentLayer({
    super.key,
    required this.ornaments,
    this.style = DsCardStyle.blossom,
    this.inks,
    this.foreground = false,
    this.borderRadius,
    this.child,
  });

  final List<DsOrnamentSpec> ornaments;

  /// The style whose inks colour the ornaments, unless [inks] is given.
  final DsCardStyle style;
  final DsOrnamentInks? inks;
  final bool foreground;
  final BorderRadius? borderRadius;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final painter = _OrnamentPainter(
      ornaments: ornaments,
      inks: inks ?? DsCardRecipe.of(context, style).inks,
      rtl: Directionality.of(context) == TextDirection.rtl,
      borderRadius: borderRadius,
    );
    return CustomPaint(
      painter: foreground ? null : painter,
      foregroundPainter: foreground ? painter : null,
      child: child,
    );
  }
}

class _OrnamentPainter extends CustomPainter {
  const _OrnamentPainter({
    required this.ornaments,
    required this.inks,
    required this.rtl,
    this.borderRadius,
  });

  final List<DsOrnamentSpec> ornaments;
  final DsOrnamentInks inks;
  final bool rtl;
  final BorderRadius? borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    final rect = Offset.zero & size;
    final br = borderRadius;
    if (br == null) {
      canvas.clipRect(rect);
    } else {
      canvas.clipRRect(br.toRRect(rect));
    }
    paintDsOrnaments(canvas, size, ornaments, inks, rtl: rtl);
    canvas.restore();
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_OrnamentPainter old) =>
      old.inks != inks ||
      old.rtl != rtl ||
      old.borderRadius != borderRadius ||
      !_sameSpecs(old.ornaments, ornaments);
}

// ---------------------------------------------------------------------------
// Figures
// ---------------------------------------------------------------------------

/// A hero number set in the style's figure gradient, like ink catching light.
class DsFigure extends StatelessWidget {
  const DsFigure(
    this.value, {
    super.key,
    required this.textStyle,
    this.style = DsCardStyle.blossom,
  });

  final String value;
  final TextStyle textStyle;
  final DsCardStyle style;

  @override
  Widget build(BuildContext context) {
    final colors = DsCardRecipe.of(context, style).figure;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      ).createShader(bounds),
      child: Text(value, style: textStyle.copyWith(color: DsColors.white)),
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

/// An icon resting on a soft halo in the style's blush, with an optional
/// [accent] at its top-end. The leading mark of a [DsSoftFrame] card.
class DsIconHalo extends StatelessWidget {
  const DsIconHalo({
    super.key,
    required this.icon,
    this.style = DsCardStyle.blossom,
    this.size = 44,
    this.accent = DsHaloAccent.none,
  });

  final IconData icon;
  final DsCardStyle style;

  /// The halo's height; it is a little wider than tall.
  final double size;
  final DsHaloAccent accent;

  @override
  Widget build(BuildContext context) {
    final recipe = DsCardRecipe.of(context, style);
    return ExcludeSemantics(
      child: SizedBox(
        width: size * 1.5,
        height: size * 1.1,
        child: CustomPaint(
          painter: _HaloPainter(
            halo: recipe.halo,
            ink: recipe.ink,
            sheen: recipe.onDark ? 0.14 : 0.5,
            accent: accent,
            rtl: Directionality.of(context) == TextDirection.rtl,
          ),
          child: Center(
            child: Icon(icon, size: size * 0.56, color: recipe.ink),
          ),
        ),
      ),
    );
  }
}

class _HaloPainter extends CustomPainter {
  const _HaloPainter({
    required this.halo,
    required this.ink,
    required this.sheen,
    required this.accent,
    required this.rtl,
  });

  final Color halo;
  final Color ink;
  final double sheen;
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
          colors: [halo, halo.withValues(alpha: halo.a * 0.45)],
        ).createShader(blob),
    );
    // A pearl highlight on the halo's shoulder.
    paintDsLightBloom(
      canvas,
      blob.topLeft + Offset(blob.width * 0.32, blob.height * 0.3),
      h * 0.32,
      DsColors.white.withValues(alpha: sheen),
    );
    canvas.restore();

    if (accent == DsHaloAccent.none) return;
    final s = h * 0.24;
    final anchor = Offset(
      rtl ? center.dx - h * 0.62 : center.dx + h * 0.62,
      center.dy - h * 0.42,
    );
    switch (accent) {
      case DsHaloAccent.none:
        break;
      case DsHaloAccent.heart:
        canvas.drawPath(
          dsHeartPath(Rect.fromCenter(center: anchor, width: s, height: s)),
          Paint()..color = ink,
        );
      case DsHaloAccent.sparkles:
        final dir = rtl ? -1.0 : 1.0;
        paintDsSparkle(canvas, anchor, s * 0.55, ink);
        paintDsSparkle(
          canvas,
          anchor + Offset(dir * s * 0.55, s * 0.75),
          s * 0.32,
          ink,
        );
        paintDsSparkle(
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
          ..color = ink;
        // Three short rays fanning up and out, like a ping.
        final origin = anchor + Offset(rtl ? s * 0.5 : -s * 0.5, s * 0.6);
        for (final a in const [-1.35, -0.8, -0.25]) {
          final angle = rtl ? math.pi - a : a;
          final d = Offset(math.cos(angle), math.sin(angle));
          canvas.drawLine(origin + d * s * 0.7, origin + d * s * 1.25, stroke);
        }
    }
  }

  @override
  bool shouldRepaint(_HaloPainter old) =>
      old.halo != halo ||
      old.ink != ink ||
      old.sheen != sheen ||
      old.accent != accent ||
      old.rtl != rtl;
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

/// Two fading hairlines meeting at a small heart: the divider between a
/// figure and what it counts.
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
