import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/foundation/theme/extensions/color_extension.dart';
import 'package:ohara/core/design_system/foundation/theme/extensions/gradient_extension.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_icons.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_spacing.dart';

/// A hairline **gradient ring** drawn around [child].
///
/// The couture detail the flat 1px border never gave us: a rose-to-champagne
/// thread that catches the eye at the edge of a card without shouting. Used by
/// the feed post card, the mosaic tiles and any surface that wants to read as
/// "the featured one" without a heavy fill.
class DsGradientBorder extends StatelessWidget {
  const DsGradientBorder({
    super.key,
    required this.child,
    required this.radius,
    this.gradient,
    this.width = 1.2,
    this.boxShadow,
    this.backgroundColor,
    this.clip = true,
  });

  final Widget child;
  final double radius;

  /// Defaults to the theme story-ring blend (rose → orchid → champagne).
  final Gradient? gradient;
  final double width;
  final List<BoxShadow>? boxShadow;

  /// The ground painted under [child] — the ring is only a thread, the inside
  /// still needs an opaque card colour so the page mesh does not bleed through.
  final Color? backgroundColor;

  /// Set false when the child paints its own clip (avoids a redundant layer).
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final innerRadius = math.max(0.0, radius - width);
    final inner = ColoredBox(
      color: backgroundColor ?? context.dsColors.card,
      child: child,
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: gradient ?? context.storyRingGradient,
        boxShadow: boxShadow,
      ),
      padding: EdgeInsets.all(width),
      child: clip
          ? ClipRRect(
              borderRadius: BorderRadius.circular(innerRadius),
              child: inner,
            )
          : inner,
    );
  }
}

/// A small ribbon bow — the feminine flourish that says *premium* without a
/// single word of copy. A glyph from the app's own icon font, so it scales
/// cleanly and tints from the theme.
class DsBow extends StatelessWidget {
  const DsBow({super.key, this.size = 12, this.color, this.opacity = 1});

  final double size;
  final Color? color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Icon(
      DsIcons.bow,
      size: size,
      color: (color ?? context.dsColors.accent).withValues(alpha: opacity),
    );
  }
}

/// Paints the [DsBow] mark straight onto a canvas, [size] logical pixels
/// across and centred on [centre] — for painters that scatter the flourish
/// over a scene (the auth aurora, the profile frame, the decorative cards).
///
/// The same outline as the `DsIcons.bow` glyph, on the same 24-unit grid.
void paintDsBow(Canvas canvas, Offset centre, double size, Color colour) {
  final scale = size / 24;
  final matrix = Matrix4.identity()
    ..translateByDouble(centre.dx - 12 * scale, centre.dy - 12 * scale, 0, 1)
    ..scaleByDouble(scale, scale, 1, 1);
  canvas.drawPath(
    _bowOutline.transform(matrix.storage),
    Paint()..color = colour,
  );
}

/// The bow on a 24 × 24 grid: two loops, two tails and a knot, unioned once
/// so a translucent tint does not darken where the parts overlap.
final Path _bowOutline = () {
  final loopStart = Path()
    ..moveTo(12, 12)
    ..cubicTo(9, 8.5, 4.5, 7, 3.2, 9.2)
    ..cubicTo(2, 11.3, 3.6, 15, 12, 12)
    ..close();
  final loopEnd = Path()
    ..moveTo(12, 12)
    ..cubicTo(15, 8.5, 19.5, 7, 20.8, 9.2)
    ..cubicTo(22, 11.3, 20.4, 15, 12, 12)
    ..close();
  final tails = Path()
    ..moveTo(11, 12.4)
    ..lineTo(8.6, 18.6)
    ..lineTo(10.6, 18)
    ..lineTo(11.5, 19.6)
    ..lineTo(12, 12.4)
    ..close()
    ..moveTo(13, 12.4)
    ..lineTo(15.4, 18.6)
    ..lineTo(13.4, 18)
    ..lineTo(12.5, 19.6)
    ..lineTo(12, 12.4)
    ..close();
  final knot = Path()
    ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 1.7));
  return [loopEnd, tails, knot].fold(
    loopStart,
    (union, part) => Path.combine(PathOperation.union, union, part),
  );
}();

/// An editorial divider: two fading hairlines meeting at a bow.
///
/// Where a plain `Divider` cuts the page, this closes a chapter — the visual
/// full stop between two sections of a magazine spread.
class DsOrnamentDivider extends StatelessWidget {
  const DsOrnamentDivider({
    super.key,
    this.padding = const EdgeInsets.symmetric(
      horizontal: DsSpacing.xxxl,
      vertical: DsSpacing.md,
    ),
    this.color,
  });

  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.dsColors.primary;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(child: _Hairline(color: tint, fadeStart: true)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: DsSpacing.sm),
            child: DsBow(size: 11, color: tint, opacity: 0.75),
          ),
          Expanded(child: _Hairline(color: tint, fadeStart: false)),
        ],
      ),
    );
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline({required this.color, required this.fadeStart});

  final Color color;
  final bool fadeStart;

  @override
  Widget build(BuildContext context) {
    final stops = [color.withValues(alpha: 0), color.withValues(alpha: 0.34)];
    return Container(
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: fadeStart ? stops : stops.reversed.toList(),
        ),
      ),
    );
  }
}
