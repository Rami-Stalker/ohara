import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

/// Ohara's frame: the soft, continuous-cornered tile.
///
/// It replaced the pointed arch that used to frame portraits, products and
/// stat tiles. The geometry comes from the brand's reference tiles:
///
/// * **Corners**: generous and continuous. The radius is about 17% of the
///   shortest side, and each curve starts 1.6 radii from the corner, so it
///   flows out of the straight edge instead of meeting it at a seam (the
///   squircle look, not a plain rounded rectangle).
/// * **Proportion**: the shape keeps the same optical roundness at every size.
///   A 40-pt avatar and a 360-pt card read as one family.
///
/// The surface treatment (pearl rim, blush glass, rose glow, corner flourish)
/// lives in [DsSoftFrame]. This file only holds the geometry, so painters,
/// clippers and Material shapes all cut the same outline.
abstract final class DsFrame {
  /// Corner radius as a share of the shortest side.
  static const double radiusRatio = 0.17;

  /// How far the corner curve reaches along each edge, in radii. 1 draws a
  /// circular corner; more gives the smoother continuous corner.
  static const double reach = 1.6;

  /// The largest radius any frame takes, so wide cards stay tailored.
  static const double maxRadius = 40;

  /// The corner of a product photograph plate, the same in every grid, rail
  /// and mosaic so a piece looks the same wherever she meets it.
  static const double imageRadius = 18;

  /// The corner of a hero image: a banner, a mosaic's lead tile.
  static const double heroRadius = 26;

  /// The default corner radius for a frame of [size].
  static double radiusFor(Size size) =>
      math.min(size.shortestSide * radiusRatio, maxRadius);

  /// The radius of a frame set [inset] inside one of radius [outer], so
  /// nested lines stay concentric.
  static double nested(double outer, double inset) =>
      math.max(0, outer - inset);
}

/// The outline of Ohara's frame in [r].
///
/// [radius] defaults to [DsFrame.radiusFor]. The path starts at the foot of
/// the start side and runs up, across the top, down the far side and back
/// along the base; painters that walk its metrics rely on that order.
Path dsFramePath(Rect r, {double? radius}) {
  final half = r.shortestSide / 2;
  final rad = math.max(0.0, radius ?? DsFrame.radiusFor(r.size));
  if (rad == 0) return Path()..addRect(r);

  // How far along each edge the corner curve runs, capped at half the side.
  final p = math.min(rad * DsFrame.reach, half);
  // The radius the curve actually honours once the reach is capped.
  final eff = math.min(rad, p);
  // Control-point share chosen so the curve passes where a circular corner of
  // radius [eff] would at 45°: 3/8·c·p + p/8 = (1 − √½)·eff.
  final c = ((1 - math.sqrt1_2) * eff - p / 8) * 8 / (3 * p);
  final k = p * c.clamp(0.0, 0.552);

  final l = r.left, t = r.top, rt = r.right, b = r.bottom;
  return Path()
    ..moveTo(l, b - p)
    ..lineTo(l, t + p)
    ..cubicTo(l, t + k, l + k, t, l + p, t)
    ..lineTo(rt - p, t)
    ..cubicTo(rt - k, t, rt, t + k, rt, t + p)
    ..lineTo(rt, b - p)
    ..cubicTo(rt, b - k, rt - k, b, rt - p, b)
    ..lineTo(l + p, b)
    ..cubicTo(l + k, b, l, b - k, l, b - p)
    ..close();
}

/// Clips a child to [dsFramePath], inset by [inset] on every side.
class DsFrameClipper extends CustomClipper<Path> {
  const DsFrameClipper({this.inset = 0, this.radius});

  final double inset;

  /// The corner radius; defaults to [DsFrame.radiusFor] of the clipped size.
  final double? radius;

  @override
  Path getClip(Size size) =>
      dsFramePath((Offset.zero & size).deflate(inset), radius: radius);

  @override
  bool shouldReclip(DsFrameClipper oldClipper) =>
      oldClipper.inset != inset || oldClipper.radius != radius;
}

/// [dsFramePath] as a Material [ShapeBorder], for [Material], [InkWell],
/// [Card], [PhysicalShape] and anything else that takes a shape.
class DsFrameBorder extends OutlinedBorder {
  const DsFrameBorder({super.side, this.radius});

  /// The corner radius; defaults to [DsFrame.radiusFor] of the painted rect.
  final double? radius;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.strokeInset);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) {
    final inset = side.strokeInset;
    final r = radius ?? DsFrame.radiusFor(rect.size);
    return dsFramePath(
      rect.deflate(inset),
      radius: DsFrame.nested(r, inset),
    );
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      dsFramePath(rect, radius: radius);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    final inset = side.strokeInset - side.width / 2;
    final r = radius ?? DsFrame.radiusFor(rect.size);
    canvas.drawPath(
      dsFramePath(rect.deflate(inset), radius: DsFrame.nested(r, inset)),
      side.toPaint(),
    );
  }

  @override
  DsFrameBorder copyWith({BorderSide? side, double? radius}) =>
      DsFrameBorder(side: side ?? this.side, radius: radius ?? this.radius);

  @override
  ShapeBorder scale(double t) => DsFrameBorder(
    side: side.scale(t),
    radius: radius == null ? null : radius! * t,
  );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is DsFrameBorder) {
      return DsFrameBorder(
        side: BorderSide.lerp(a.side, side, t),
        radius: a.radius == null || radius == null
            ? radius
            : lerpDouble(a.radius, radius, t),
      );
    }
    return super.lerpFrom(a, t);
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is DsFrameBorder) {
      return DsFrameBorder(
        side: BorderSide.lerp(side, b.side, t),
        radius: radius == null || b.radius == null
            ? b.radius
            : lerpDouble(radius, b.radius, t),
      );
    }
    return super.lerpTo(b, t);
  }

  @override
  bool operator ==(Object other) =>
      other is DsFrameBorder && other.side == side && other.radius == radius;

  @override
  int get hashCode => Object.hash(side, radius);
}
