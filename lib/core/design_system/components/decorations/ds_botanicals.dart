import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:ohara/core/design_system/foundation/tokens/ds_colors.dart';

/// Ohara's drawn ornaments: cherry blossom, petals, leaves, silk, sparkle,
/// organic blobs and light.
///
/// Every ornament is vector code, not a bitmap. It scales to any tile, takes
/// the colours of the card it sits on, follows dark mode and costs a few
/// path fills. The painters here know nothing about cards; [DsOrnamentLayer]
/// places them, and the card recipes (`ds_card_style.dart`) choose which.
///
/// All functions draw in left-to-right space. Callers mirror the canvas for
/// right-to-left.

/// The colours one ornament is drawn in.
@immutable
class DsOrnamentInks {
  const DsOrnamentInks({
    required this.petal,
    required this.petalDeep,
    required this.leaf,
    required this.stem,
    required this.silk,
    required this.silkDeep,
    required this.sparkle,
    required this.glow,
  });

  /// The light, inner colour of a petal.
  final Color petal;

  /// A petal's edge.
  final Color petalDeep;
  final Color leaf;
  final Color stem;

  /// Satin's light and shade.
  final Color silk;
  final Color silkDeep;
  final Color sparkle;

  /// Blobs and blooms.
  final Color glow;

  /// The same inks at [factor] of their opacity.
  DsOrnamentInks fade(double factor) {
    Color f(Color c) => c.withValues(alpha: c.a * factor);
    return DsOrnamentInks(
      petal: f(petal),
      petalDeep: f(petalDeep),
      leaf: f(leaf),
      stem: f(stem),
      silk: f(silk),
      silkDeep: f(silkDeep),
      sparkle: f(sparkle),
      glow: f(glow),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DsOrnamentInks &&
      other.petal == petal &&
      other.petalDeep == petalDeep &&
      other.leaf == leaf &&
      other.stem == stem &&
      other.silk == silk &&
      other.silkDeep == silkDeep &&
      other.sparkle == sparkle &&
      other.glow == glow;

  @override
  int get hashCode =>
      Object.hash(petal, petalDeep, leaf, stem, silk, silkDeep, sparkle, glow);
}

Matrix4 _place(Offset at, double angle) => Matrix4.identity()
  ..translateByDouble(at.dx, at.dy, 0, 1)
  ..rotateZ(angle);

// ---------------------------------------------------------------------------
// Cherry blossom
// ---------------------------------------------------------------------------

/// One sakura petal pointing up from the origin, [length] long: a rounded
/// teardrop with the small notch at its tip that makes it a cherry petal.
Path _sakuraPetal(double length) {
  final w = length * 0.62;
  final notch = length * 0.14;
  return Path()
    ..moveTo(0, 0)
    ..cubicTo(-w * 0.55, -length * 0.25, -w * 0.62, -length * 0.82,
        -w * 0.2, -length)
    ..quadraticBezierTo(-w * 0.06, -length * 1.01, 0, -length + notch)
    ..quadraticBezierTo(w * 0.06, -length * 1.01, w * 0.2, -length)
    ..cubicTo(w * 0.62, -length * 0.82, w * 0.55, -length * 0.25, 0, 0)
    ..close();
}

/// A full cherry blossom: five notched petals, a blush heart, and stamens.
void paintDsBlossom(
  Canvas canvas,
  Offset center,
  double radius,
  DsOrnamentInks inks, {
  double turn = 0,
}) {
  final petalShader = RadialGradient(
    colors: [inks.petal, inks.petal, inks.petalDeep],
    stops: const [0, 0.35, 1],
  ).createShader(Rect.fromCircle(center: center, radius: radius));
  final petalPaint = Paint()..shader = petalShader;
  final vein = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(0.5, radius * 0.02)
    ..color = inks.petalDeep.withValues(alpha: inks.petalDeep.a * 0.45);
  for (var i = 0; i < 5; i++) {
    final a = turn + i * math.pi * 2 / 5;
    final m = _place(center, a);
    canvas.drawPath(_sakuraPetal(radius).transform(m.storage), petalPaint);
    // A faint vein down each petal.
    canvas.drawPath(
      (Path()
            ..moveTo(0, -radius * 0.18)
            ..lineTo(0, -radius * 0.7))
          .transform(m.storage),
      vein,
    );
  }
  // The blush at the heart.
  canvas.drawCircle(
    center,
    radius * 0.34,
    Paint()
      ..shader = RadialGradient(
        colors: [inks.petalDeep, inks.petalDeep.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 0.34)),
  );
  // Stamens: fine threads tipped with champagne.
  final thread = Paint()
    ..strokeWidth = math.max(0.5, radius * 0.025)
    ..strokeCap = StrokeCap.round
    ..color = inks.petalDeep;
  final tip = Paint()..color = inks.sparkle;
  for (var i = 0; i < 9; i++) {
    final a = turn + 0.35 + i * math.pi * 2 / 9;
    final len = radius * (i.isEven ? 0.36 : 0.28);
    final end = center + Offset(math.cos(a), math.sin(a)) * len;
    canvas.drawLine(center, end, thread);
    canvas.drawCircle(end, math.max(0.7, radius * 0.045), tip);
  }
}

/// A closed bud on a short stalk.
void paintDsBud(
  Canvas canvas,
  Offset at,
  double size,
  double angle,
  DsOrnamentInks inks,
) {
  final m = _place(at, angle);
  final bud = Path()
    ..moveTo(0, 0)
    ..cubicTo(-size * 0.5, -size * 0.3, -size * 0.38, -size, 0, -size * 1.1)
    ..cubicTo(size * 0.38, -size, size * 0.5, -size * 0.3, 0, 0)
    ..close();
  canvas.drawPath(
    bud.transform(m.storage),
    Paint()
      ..shader = LinearGradient(
        colors: [inks.petalDeep, inks.petal],
      ).createShader(Rect.fromCircle(center: at, radius: size)),
  );
  // The calyx.
  final calyx = Path()
    ..moveTo(-size * 0.28, -size * 0.12)
    ..quadraticBezierTo(0, size * 0.18, size * 0.28, -size * 0.12)
    ..quadraticBezierTo(0, -size * 0.02, -size * 0.28, -size * 0.12)
    ..close();
  canvas.drawPath(calyx.transform(m.storage), Paint()..color = inks.leaf);
}

/// A leaf whose base is at [base], pointing along [angle], [length] long, with
/// a midrib.
void paintDsLeaf(
  Canvas canvas,
  Offset base,
  double angle,
  double length,
  DsOrnamentInks inks,
) {
  final w = length * 0.34;
  final leaf = Path()
    ..moveTo(0, 0)
    ..cubicTo(length * 0.25, -w, length * 0.7, -w * 0.9, length, 0)
    ..cubicTo(length * 0.7, w * 0.7, length * 0.25, w * 0.8, 0, 0)
    ..close();
  final m = _place(base, angle);
  final shape = leaf.transform(m.storage);
  canvas.drawPath(
    shape,
    Paint()
      ..shader = LinearGradient(
        colors: [inks.leaf, inks.leaf.withValues(alpha: inks.leaf.a * 0.55)],
      ).createShader(shape.getBounds()),
  );
  canvas.drawPath(
    (Path()
          ..moveTo(length * 0.06, 0)
          ..quadraticBezierTo(length * 0.5, -w * 0.12, length * 0.92, 0))
        .transform(m.storage),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, length * 0.022)
      ..color = DsColors.white.withValues(alpha: 0.45 * inks.leaf.a),
  );
}

/// A flowering cherry branch reaching in from a corner.
///
/// Drawn as if from the top-start corner of a box [reach] square: a tapering
/// bough, two open blossoms, a bud and a few leaves.
void paintDsBlossomBranch(Canvas canvas, double reach, DsOrnamentInks inks) {
  final r = reach;
  final bough = Path()
    ..moveTo(-r * 0.04, r * 0.08)
    ..cubicTo(r * 0.25, r * 0.12, r * 0.42, r * 0.3, r * 0.62, r * 0.36)
    ..cubicTo(r * 0.75, r * 0.4, r * 0.86, r * 0.38, r * 0.98, r * 0.3);
  final twig = Path()
    ..moveTo(r * 0.38, r * 0.24)
    ..quadraticBezierTo(r * 0.42, r * 0.5, r * 0.32, r * 0.72);

  // Tapering: draw the bough twice, a thick root and a thinner tip.
  canvas.drawPath(
    bough,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.2, r * 0.045)
      ..color = inks.stem,
  );
  canvas.drawPath(
    twig,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(0.8, r * 0.02)
      ..color = inks.stem,
  );

  paintDsLeaf(canvas, Offset(r * 0.55, r * 0.34), -0.9, r * 0.24, inks);
  paintDsLeaf(canvas, Offset(r * 0.8, r * 0.38), 0.9, r * 0.2, inks);
  paintDsLeaf(canvas, Offset(r * 0.36, r * 0.6), 2.3, r * 0.18, inks);

  paintDsBlossom(canvas, Offset(r * 0.26, r * 0.16), r * 0.21, inks,
      turn: 0.2);
  paintDsBlossom(canvas, Offset(r * 0.66, r * 0.42), r * 0.16, inks,
      turn: -0.3);
  paintDsBlossom(canvas, Offset(r * 0.5, r * 0.06), r * 0.1, inks,
      turn: 0.9);
  paintDsBud(canvas, Offset(r * 0.98, r * 0.3), r * 0.07, 1.2, inks);
  paintDsBud(canvas, Offset(r * 0.32, r * 0.72), r * 0.065, 2.8, inks);
}

/// Loose petals drifting across [area], laid out from a fixed pattern so the
/// same tile always looks the same.
void paintDsPetalDrift(
  Canvas canvas,
  Rect area,
  double size,
  DsOrnamentInks inks, {
  int count = 6,
  int seed = 0,
}) {
  const pattern = [
    (0.12, 0.2, 0.4),
    (0.78, 0.14, 2.1),
    (0.42, 0.62, 1.2),
    (0.88, 0.7, -0.6),
    (0.2, 0.86, 2.7),
    (0.62, 0.32, -1.4),
    (0.32, 0.4, 0.9),
    (0.7, 0.9, 1.9),
  ];
  for (var i = 0; i < count; i++) {
    final (fx, fy, turn) = pattern[(i + seed) % pattern.length];
    final at = Offset(area.left + area.width * fx, area.top + area.height * fy);
    final s = size * (0.7 + 0.3 * ((i * 37 + seed) % 5) / 4);
    final m = _place(at, turn + seed * 0.4);
    final petal = _sakuraPetal(s).transform(m.storage);
    canvas.drawPath(
      petal,
      Paint()
        ..shader = LinearGradient(
          colors: [inks.petal, inks.petalDeep],
        ).createShader(petal.getBounds()),
    );
  }
}

/// A leafy sprig reaching in from the top-start corner of a [reach] box.
void paintDsLeafSprig(Canvas canvas, double reach, DsOrnamentInks inks) {
  final start = Offset(-reach * 0.05, reach * 0.62);
  final end = Offset(reach * 0.8, reach * 0.06);
  final stem = Path()
    ..moveTo(start.dx, start.dy)
    ..quadraticBezierTo(reach * 0.22, reach * 0.12, end.dx, end.dy);
  canvas.drawPath(
    stem,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, reach * 0.022)
      ..strokeCap = StrokeCap.round
      ..color = inks.stem,
  );
  final metric = stem.computeMetrics().first;
  const stops = [0.16, 0.3, 0.44, 0.58, 0.72, 0.86];
  for (var i = 0; i < stops.length; i++) {
    final tangent = metric.getTangentForOffset(metric.length * stops[i]);
    if (tangent == null) continue;
    final side = i.isEven ? -1 : 1;
    paintDsLeaf(
      canvas,
      tangent.position,
      -tangent.angle + side * 0.8,
      reach * (0.3 - i * 0.025),
      inks,
    );
  }
  final last = metric.getTangentForOffset(metric.length)!;
  paintDsLeaf(canvas, end, -last.angle, reach * 0.2, inks);
}

// ---------------------------------------------------------------------------
// Silk
// ---------------------------------------------------------------------------

/// A length of satin flowing along the foot of [area]: two folds that cross,
/// each lit along its crest.
void paintDsSilk(Canvas canvas, Rect area, DsOrnamentInks inks) {
  final w = area.width;
  final h = area.height;
  final l = area.left;
  final b = area.bottom;
  Path fold(double rise, double phase) => Path()
    ..moveTo(l, b - h * rise)
    ..cubicTo(l + w * (0.25 + phase), b - h * (rise + 0.38),
        l + w * (0.55 - phase), b + h * 0.05, l + w, b - h * (rise * 0.6))
    ..lineTo(l + w, b)
    ..lineTo(l, b)
    ..close();
  Path crest(double rise, double phase) => Path()
    ..moveTo(l, b - h * rise)
    ..cubicTo(l + w * (0.25 + phase), b - h * (rise + 0.38),
        l + w * (0.55 - phase), b + h * 0.05, l + w, b - h * (rise * 0.6));

  final back = fold(0.62, 0.08);
  canvas.drawPath(
    back,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [inks.silk, inks.silkDeep, inks.silk],
      ).createShader(area),
  );
  final front = fold(0.4, -0.06);
  canvas.drawPath(
    front,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [inks.silkDeep, inks.silk, inks.silkDeep],
        stops: const [0, 0.55, 1],
      ).createShader(area),
  );
  final sheen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = math.max(1, h * 0.035)
    ..color = DsColors.white.withValues(alpha: 0.6 * inks.silk.a.clamp(0, 1));
  canvas.drawPath(crest(0.62, 0.08), sheen..strokeWidth = math.max(1, h * 0.02));
  canvas.drawPath(crest(0.4, -0.06), sheen..strokeWidth = math.max(1, h * 0.03));
}

/// A single satin ribbon curling in from the bottom-start corner of a [reach]
/// box. Smaller and more graphic than [paintDsSilk].
void paintDsRibbonCurl(Canvas canvas, Size box, double reach, DsOrnamentInks inks) {
  final h = box.height;
  final u = reach;
  final band = Path()
    ..moveTo(0, h - u * 0.42)
    ..cubicTo(u * 0.22, h - u * 0.5, u * 0.28, h - u * 0.12, u * 0.72, h)
    ..lineTo(u * 0.32, h)
    ..cubicTo(u * 0.2, h - u * 0.1, u * 0.1, h - u * 0.2, 0, h - u * 0.16)
    ..close();
  final bounds = Rect.fromLTWH(0, h - u * 0.5, u * 0.75, u * 0.5);
  canvas.drawPath(
    band,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [inks.silkDeep, inks.silk, inks.silkDeep],
        stops: const [0, 0.5, 1],
      ).createShader(bounds),
  );
  canvas.drawPath(
    Path()
      ..moveTo(0, h - u * 0.33)
      ..cubicTo(u * 0.2, h - u * 0.4, u * 0.27, h - u * 0.1, u * 0.56, h),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, u * 0.025)
      ..strokeCap = StrokeCap.round
      ..color = DsColors.white.withValues(alpha: 0.55 * inks.silk.a.clamp(0, 1)),
  );
}

// ---------------------------------------------------------------------------
// Light, sparkle, organic shapes
// ---------------------------------------------------------------------------

/// A four-point couture sparkle centred on [c], [r] from centre to tip.
void paintDsSparkle(Canvas canvas, Offset c, double r, Color color) {
  final k = r * 0.16;
  canvas.drawPath(
    Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + k, c.dy - k, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + k, c.dy + k, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - k, c.dy + k, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - k, c.dy - k, c.dx, c.dy - r)
      ..close(),
    Paint()..color = color,
  );
}

/// A small cluster of sparkles and glints across [area].
void paintDsSparkleField(
  Canvas canvas,
  Rect area,
  double size,
  DsOrnamentInks inks, {
  int seed = 0,
}) {
  const pattern = [
    (0.15, 0.25, 1.0),
    (0.82, 0.18, 0.7),
    (0.7, 0.72, 0.85),
    (0.3, 0.8, 0.5),
    (0.52, 0.4, 0.45),
  ];
  for (var i = 0; i < pattern.length; i++) {
    final (fx, fy, s) = pattern[(i + seed) % pattern.length];
    final c = Offset(area.left + area.width * fx, area.top + area.height * fy);
    if (i.isEven) {
      paintDsSparkle(canvas, c, size * s, inks.sparkle);
    } else {
      canvas.drawCircle(c, size * s * 0.18, Paint()..color = inks.sparkle);
    }
  }
}

/// Soft, overlapping organic blobs: the abstract ground behind a card or
/// section. Three slightly squashed, rotated ellipses with radial fades.
void paintDsOrganicBlobs(
  Canvas canvas,
  Size size,
  DsOrnamentInks inks, {
  int seed = 0,
}) {
  final u = size.shortestSide;
  final blobs = [
    (Offset(size.width * 0.92, size.height * 0.08), u * 0.62, 0.4),
    (Offset(size.width * 0.06, size.height * 0.95), u * 0.55, -0.5),
    (Offset(size.width * 0.55, size.height * 1.05), u * 0.38, 0.9),
  ];
  for (var i = 0; i < blobs.length; i++) {
    final (c, r, turn) = blobs[(i + seed) % blobs.length];
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(turn);
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: r * 2.3,
      height: r * 1.6,
    );
    canvas.drawOval(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [inks.glow, inks.glow.withValues(alpha: 0)],
        ).createShader(rect),
    );
    canvas.restore();
  }
}

/// A soft bloom of light centred on [c].
void paintDsLightBloom(Canvas canvas, Offset c, double radius, Color color) {
  canvas.drawCircle(
    c,
    radius,
    Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: c, radius: radius)),
  );
}
