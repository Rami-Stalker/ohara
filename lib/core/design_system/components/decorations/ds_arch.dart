import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Ohara's arch: a soft, rounded vanity-mirror frame.
///
/// Straight sides rising into one smooth, full-shouldered round crown, with
/// gently rounded feet. No point at the top: the silhouette reads as a
/// boutique mirror rather than a dome. It frames the sign-in emblem, every
/// profile portrait and the stat tiles, so the shape is defined once, here.
///
/// The path starts at the bottom of the left side and runs up and over the
/// crown first; painters that walk its metrics rely on that order.
Path dsArchPath(Rect r) {
  final w = r.width;
  final h = r.height;
  final rx = w / 2;
  // The crown is a half-ellipse as wide as the frame, flattened only when the
  // frame is too short to hold a full half-circle.
  final ry = math.min(rx, h * 0.5);
  final spring = r.top + ry;
  final cx = r.center.dx;
  // 0.552 draws a true circle; a touch more gives fuller, softer shoulders.
  const k = 0.6;
  final foot = math.min(w * 0.2, h * 0.14);
  return Path()
    ..moveTo(r.left, r.bottom - foot)
    ..lineTo(r.left, spring)
    ..cubicTo(r.left, spring - ry * k, cx - rx * k, r.top, cx, r.top)
    ..cubicTo(cx + rx * k, r.top, r.right, spring - ry * k, r.right, spring)
    ..lineTo(r.right, r.bottom - foot)
    ..quadraticBezierTo(r.right, r.bottom, r.right - foot, r.bottom)
    ..lineTo(r.left + foot, r.bottom)
    ..quadraticBezierTo(r.left, r.bottom, r.left, r.bottom - foot)
    ..close();
}

/// Clips a child to [dsArchPath], inset by [inset] on every side.
class DsArchClipper extends CustomClipper<Path> {
  const DsArchClipper({this.inset = 0});

  final double inset;

  @override
  Path getClip(Size size) => dsArchPath((Offset.zero & size).deflate(inset));

  @override
  bool shouldReclip(DsArchClipper oldClipper) => oldClipper.inset != inset;
}
