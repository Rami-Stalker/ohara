import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/foundation/motion/animations/scale_animations.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_colors.dart';

/// OHARA's decorative cards.
///
/// One card, several personalities. Every style shares the same build: a soft
/// gradient ground, an elegant hairline border, a wide tinted shadow, and a
/// painted decoration kept to the card's corners and foot so it never sits
/// under the content. What changes is the colour and the ornament:
///
/// | Style        | Ground                    | Ornament                          | Use for                     |
/// |--------------|---------------------------|-----------------------------------|-----------------------------|
/// | [blossom]    | rose blush                | cherry blossoms, petals, satin    | stats, highlights           |
/// | [satin]      | warm ivory-peach          | satin fold, a blossom             | profile, collections        |
/// | [lavender]   | lavender mist             | violet leaves and a blossom       | variety beside rose         |
/// | [pearl]      | pearl ivory               | pearl string, sprig, gold thread  | stores, categories, calm    |
/// | [roseGold]   | rose-gold blush           | gold arcs, sparkles               | points, rewards, premium    |
/// | [glass]      | translucent rose glass    | bubbles, light                    | notifications, over imagery |
/// | [offer]      | deep rose (white copy)    | blossoms, satin, sparkles         | offers and promotions       |
///
/// Decorations are painted (no image assets), follow light and dark mode, and
/// mirror with the reading direction. [density] sets how much is drawn;
/// [ornamentCorner] says which top corner the main ornament takes, so a card
/// can keep its content clear of it.
enum OharaCardStyle { blossom, satin, lavender, pearl, roseGold, glass, offer }

/// How much decoration a card carries.
enum OharaDecorationDensity {
  /// Corner ornament only: for cards among many, or with dense content.
  subtle,

  /// Corner ornament, a second accent and the satin foot: for the card that
  /// is the point of its section.
  rich,
}

class OharaDecorativeCard extends StatelessWidget {
  const OharaDecorativeCard({
    super.key,
    required this.child,
    this.style = OharaCardStyle.blossom,
    this.padding = const EdgeInsets.all(18),
    this.margin = EdgeInsets.zero,
    this.radius = 24,
    this.height,
    this.width,
    this.onTap,
    this.showDecoration = true,
    this.density = OharaDecorationDensity.rich,
    this.ornamentCorner = OharaCorner.topEnd,
    this.border,
    this.semanticLabel,
  });

  final Widget child;
  final OharaCardStyle style;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;
  final double? height;
  final double? width;
  final VoidCallback? onTap;
  final bool showDecoration;
  final OharaDecorationDensity density;

  /// The top corner the main ornament grows from.
  final OharaCorner ornamentCorner;
  final BoxBorder? border;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final palette = OharaCardPalette.of(context, style);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final shape = BorderRadius.circular(radius);

    final card = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: palette.background,
        ),
        borderRadius: shape,
        border: border ?? Border.all(color: palette.border, width: 0.9),
        boxShadow: [
          BoxShadow(
            color: palette.shadow,
            blurRadius: 22,
            offset: const Offset(0, 9),
            spreadRadius: -5,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // The decoration: painted behind the content, never hit-tested,
          // never part of layout.
          if (showDecoration)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: OharaDecorationPainter(
                      style: style,
                      palette: palette,
                      density: density,
                      corner: ornamentCorner,
                      rtl: rtl,
                    ),
                  ),
                ),
              ),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );

    final framed = Padding(padding: margin, child: card);
    final tap = onTap;
    if (tap == null) {
      return semanticLabel == null
          ? framed
          : Semantics(label: semanticLabel, child: framed);
    }
    return DsScaleAnimations.tapScale(
      onTap: tap,
      pressedScale: 0.97,
      semanticLabel: semanticLabel,
      excludeChildSemantics: semanticLabel != null,
      child: framed,
    );
  }
}

/// A top corner, in reading direction.
enum OharaCorner { topStart, topEnd }

/// The colours of one [OharaCardStyle] in the current brightness. Content on
/// a card reads its ink from here so text always matches its ground.
@immutable
class OharaCardPalette {
  const OharaCardPalette({
    required this.background,
    required this.accent,
    required this.accentDeep,
    required this.accentSoft,
    required this.border,
    required this.shadow,
    required this.line,
    required this.petal,
    required this.petalDeep,
    required this.leaf,
    required this.gold,
    required this.ink,
    required this.inkSoft,
    this.onDark = false,
  });

  /// The ground, from the top-start corner to the bottom-end one.
  final List<Color> background;

  /// Icons and highlights.
  final Color accent;

  /// Figures and titles: the accent at its deepest, for contrast.
  final Color accentDeep;

  /// Washes: satin, the halo behind an icon.
  final Color accentSoft;
  final Color border;
  final Color shadow;

  /// Hairlines and curves.
  final Color line;
  final Color petal;
  final Color petalDeep;
  final Color leaf;

  /// Champagne: thread, sparkles, stamens.
  final Color gold;

  /// Body copy and labels.
  final Color ink;
  final Color inkSoft;

  /// True when the ground is deep and copy on it is light.
  final bool onDark;

  static OharaCardPalette of(BuildContext context, OharaCardStyle style) =>
      Theme.of(context).brightness == Brightness.dark
      ? _dark(style)
      : _light(style);

  @override
  bool operator ==(Object other) =>
      other is OharaCardPalette &&
      other.accent == accent &&
      other.border == border &&
      other.shadow == shadow &&
      other.petal == petal &&
      other.leaf == leaf &&
      other.onDark == onDark &&
      other.background.length == background.length &&
      other.background.first == background.first &&
      other.background.last == background.last;

  @override
  int get hashCode => Object.hash(
    accent,
    border,
    shadow,
    petal,
    leaf,
    onDark,
    background.first,
    background.last,
  );
}

// Grounds the palette has no swatch for, named once here.
const _satinGround = Color(0xFFFFF9F5);
const _satinBlush = Color(0xFFF8E8E4);
const _pearlGround = Color(0xFFFFFEFC);
const _pearlShade = Color(0xFFF5F0EB);
const _roseGoldGround = Color(0xFFFFF8F5);
const _roseGoldBlush = Color(0xFFF4E1DD);
const _lavenderGround = Color(0xFFFBF8FD);
const _blossomGround = Color(0xFFFFF8FA);

OharaCardPalette _light(OharaCardStyle style) {
  const petal = Color(0xFFFFE4EE);
  return switch (style) {
    OharaCardStyle.blossom => OharaCardPalette(
      background: const [_blossomGround, DsColors.primary100],
      accent: DsColors.primary500,
      accentDeep: DsColors.primary800,
      accentSoft: DsColors.primary300.withValues(alpha: 0.32),
      border: DsColors.primary300.withValues(alpha: 0.45),
      shadow: DsColors.primary700.withValues(alpha: 0.14),
      line: DsColors.primary400.withValues(alpha: 0.35),
      petal: petal,
      petalDeep: DsColors.primary400,
      leaf: DsColors.primary300,
      gold: DsColors.gold400,
      ink: DsColors.neutral800,
      inkSoft: DsColors.neutral600,
    ),
    OharaCardStyle.satin => OharaCardPalette(
      background: const [_satinGround, _satinBlush],
      accent: DsColors.rosewood,
      accentDeep: DsColors.primary800,
      accentSoft: DsColors.primary300.withValues(alpha: 0.32),
      border: DsColors.rosewood.withValues(alpha: 0.28),
      shadow: DsColors.rosewood.withValues(alpha: 0.14),
      line: DsColors.rosewood.withValues(alpha: 0.3),
      petal: petal,
      petalDeep: DsColors.primary400,
      leaf: DsColors.primary300,
      gold: DsColors.gold400,
      ink: DsColors.neutral800,
      inkSoft: DsColors.neutral600,
    ),
    OharaCardStyle.lavender => OharaCardPalette(
      background: const [_lavenderGround, DsColors.secondary100],
      accent: DsColors.secondary500,
      accentDeep: DsColors.secondary800,
      accentSoft: DsColors.secondary300.withValues(alpha: 0.32),
      border: DsColors.secondary300.withValues(alpha: 0.5),
      shadow: DsColors.secondary700.withValues(alpha: 0.14),
      line: DsColors.secondary400.withValues(alpha: 0.35),
      petal: petal,
      petalDeep: DsColors.primary400,
      leaf: DsColors.secondary400,
      gold: DsColors.gold400,
      ink: DsColors.neutral800,
      inkSoft: DsColors.neutral600,
    ),
    OharaCardStyle.pearl => OharaCardPalette(
      background: const [_pearlGround, _pearlShade],
      accent: DsColors.gold500,
      accentDeep: DsColors.primary800,
      accentSoft: DsColors.gold200.withValues(alpha: 0.35),
      border: DsColors.gold300.withValues(alpha: 0.5),
      shadow: DsColors.gold600.withValues(alpha: 0.14),
      line: DsColors.gold300.withValues(alpha: 0.5),
      petal: petal,
      petalDeep: DsColors.primary300,
      leaf: DsColors.primary300,
      gold: DsColors.gold400,
      ink: DsColors.neutral800,
      inkSoft: DsColors.neutral600,
    ),
    OharaCardStyle.roseGold => OharaCardPalette(
      background: const [_roseGoldGround, _roseGoldBlush],
      accent: DsColors.rosewood,
      accentDeep: DsColors.primary800,
      accentSoft: DsColors.primary200.withValues(alpha: 0.4),
      border: DsColors.gold300.withValues(alpha: 0.55),
      shadow: DsColors.rosewood.withValues(alpha: 0.16),
      line: DsColors.gold400.withValues(alpha: 0.55),
      petal: petal,
      petalDeep: DsColors.primary400,
      leaf: DsColors.primary300,
      gold: DsColors.gold400,
      ink: DsColors.neutral800,
      inkSoft: DsColors.neutral600,
    ),
    OharaCardStyle.glass => OharaCardPalette(
      background: [
        DsColors.white.withValues(alpha: 0.9),
        const Color(0xFFF4EAF1),
      ],
      accent: DsColors.primary600,
      accentDeep: DsColors.primary800,
      accentSoft: DsColors.primary200.withValues(alpha: 0.4),
      border: DsColors.white.withValues(alpha: 0.85),
      shadow: DsColors.primary800.withValues(alpha: 0.12),
      line: DsColors.primary300.withValues(alpha: 0.4),
      petal: petal,
      petalDeep: DsColors.primary400,
      leaf: DsColors.primary300,
      gold: DsColors.gold400,
      ink: DsColors.neutral800,
      inkSoft: DsColors.neutral600,
    ),
    OharaCardStyle.offer => OharaCardPalette(
      background: const [DsColors.primary400, DsColors.primary600],
      accent: DsColors.white,
      accentDeep: DsColors.white,
      accentSoft: DsColors.white.withValues(alpha: 0.18),
      border: DsColors.primary300.withValues(alpha: 0.7),
      shadow: DsColors.primary700.withValues(alpha: 0.3),
      line: DsColors.white.withValues(alpha: 0.35),
      petal: DsColors.white,
      petalDeep: DsColors.primary200,
      leaf: DsColors.primary200,
      gold: DsColors.gold200,
      ink: DsColors.white,
      inkSoft: DsColors.white.withValues(alpha: 0.88),
      onDark: true,
    ),
  };
}

OharaCardPalette _dark(OharaCardStyle style) {
  final hue = switch (style) {
    OharaCardStyle.lavender => DsColors.secondary400,
    OharaCardStyle.pearl || OharaCardStyle.roseGold => DsColors.gold400,
    _ => DsColors.primary400,
  };
  final offer = style == OharaCardStyle.offer;
  final ground = DsColors.surfaceDark;
  return OharaCardPalette(
    background: offer
        ? const [DsColors.primary700, DsColors.primary900]
        : [
            Color.lerp(ground, hue, 0.08)!,
            Color.lerp(DsColors.surfaceVariantDark, hue, 0.2)!,
          ],
    accent: offer ? DsColors.white : Color.lerp(hue, DsColors.white, 0.2)!,
    accentDeep: offer ? DsColors.white : Color.lerp(hue, DsColors.white, 0.45)!,
    accentSoft: hue.withValues(alpha: 0.2),
    border: hue.withValues(alpha: 0.3),
    shadow: DsColors.black.withValues(alpha: 0.35),
    line: hue.withValues(alpha: 0.3),
    petal: DsColors.primary100.withValues(alpha: 0.7),
    petalDeep: DsColors.primary400.withValues(alpha: 0.8),
    leaf: (style == OharaCardStyle.lavender
            ? DsColors.secondary400
            : DsColors.primary400)
        .withValues(alpha: 0.6),
    gold: DsColors.gold300.withValues(alpha: 0.8),
    ink: DsColors.white.withValues(alpha: 0.94),
    inkSoft: DsColors.white.withValues(alpha: 0.7),
    onDark: true,
  );
}

/// Paints an [OharaDecorativeCard]'s ornament. Public so a bespoke surface
/// can carry the same decoration.
class OharaDecorationPainter extends CustomPainter {
  const OharaDecorationPainter({
    required this.style,
    required this.palette,
    this.density = OharaDecorationDensity.rich,
    this.corner = OharaCorner.topEnd,
    this.rtl = false,
  });

  final OharaCardStyle style;
  final OharaCardPalette palette;
  final OharaDecorationDensity density;
  final OharaCorner corner;
  final bool rtl;

  bool get _rich => density == OharaDecorationDensity.rich;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Everything below is drawn with the main ornament in the top-right
    // corner. Mirror so it lands in the requested corner in reading order.
    final endIsRight = !rtl;
    final wantRight = corner == OharaCorner.topEnd ? endIsRight : !endIsRight;
    canvas.save();
    if (!wantRight) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }

    // A pearl sheen across the opposite corner, on every style.
    _bloom(
      canvas,
      Offset(0, 0),
      size.longestSide * 0.7,
      DsColors.white.withValues(alpha: palette.onDark ? 0.08 : 0.45),
    );

    switch (style) {
      case OharaCardStyle.blossom:
        _paintBlossom(canvas, size);
      case OharaCardStyle.satin:
        _paintSatin(canvas, size);
      case OharaCardStyle.lavender:
        _paintLavender(canvas, size);
      case OharaCardStyle.pearl:
        _paintPearl(canvas, size);
      case OharaCardStyle.roseGold:
        _paintRoseGold(canvas, size);
      case OharaCardStyle.glass:
        _paintGlass(canvas, size);
      case OharaCardStyle.offer:
        _paintOffer(canvas, size);
    }
    canvas.restore();
  }

  /// The corner ornament's reach: a share of the shorter side, so it never
  /// crowds a small card nor sprawls across a wide one.
  double _reach(Size size, double share) => size.shortestSide * share;

  void _paintBlossom(Canvas canvas, Size size) {
    final r = _reach(size, 0.38);
    _blossomCluster(canvas, Offset(size.width, 0), r);
    if (_rich) {
      _satinFoot(canvas, size, height: 0.2);
      _goldThread(canvas, size, startX: 0, y: 0.82);
      _petals(canvas, Rect.fromLTWH(size.width * 0.05, size.height * 0.08,
          size.width * 0.3, size.height * 0.3), r * 0.11, 3);
    }
  }

  void _paintSatin(Canvas canvas, Size size) {
    // The satin fold from the original design, kept and lit along its crest.
    final w = size.width;
    final h = size.height;
    final fold = Path()
      ..moveTo(w * .62, h)
      ..cubicTo(w * .74, h * .78, w * .82, h * .66, w, h * .52)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      fold,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [palette.accentSoft, palette.petal.withValues(alpha: 0.5)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * .62, h)
        ..cubicTo(w * .74, h * .78, w * .82, h * .66, w, h * .52),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = DsColors.white.withValues(alpha: palette.onDark ? 0.2 : 0.7),
    );
    _blossomCluster(
      canvas,
      Offset(size.width, 0),
      _reach(size, _rich ? 0.36 : 0.3),
      small: true,
    );
    if (_rich) _satinFoot(canvas, size, height: 0.16);
  }

  void _paintLavender(Canvas canvas, Size size) {
    final r = _reach(size, 0.5);
    // Violet leaves climbing from the bottom-end corner, a blossom at their
    // foot: the reference's lavender card.
    _leafSprig(
      canvas,
      Offset(size.width + r * 0.04, size.height * 0.98),
      r,
      -math.pi / 2 - 0.35,
    );
    _blossom(
      canvas,
      Offset(size.width - r * 0.28, size.height - r * 0.2),
      r * 0.2,
    );
    if (_rich) {
      _blossom(
        canvas,
        Offset(size.width - r * 0.62, size.height - r * 0.08),
        r * 0.13,
        turn: 0.6,
      );
      _organic(canvas, size);
    }
  }

  void _paintPearl(Canvas canvas, Size size) {
    final r = _reach(size, 0.4);
    _leafSprig(canvas, Offset(size.width + r * 0.08, r * 0.62), r * 0.85,
        math.pi + 0.55);
    _blossom(canvas, Offset(size.width - r * 0.22, r * 0.22), r * 0.2);
    if (_rich) {
      _pearlString(canvas, size);
      _goldThread(canvas, size, startX: 0, y: 0.9);
    }
  }

  void _paintRoseGold(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // Gold arcs sweeping across the corner, like the reference points card.
    for (var i = 0; i < 2; i++) {
      final arc = Path()
        ..moveTo(w * (0.55 + i * 0.08), 0)
        ..cubicTo(w * 0.75, h * (0.3 + i * 0.05), w * 0.9, h * 0.18,
            w * 1.02, h * (0.42 + i * 0.1));
      canvas.drawPath(
        arc,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == 0 ? 1.3 : 0.9
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            colors: [palette.gold.withValues(alpha: 0), palette.gold],
          ).createShader(Rect.fromLTWH(w * 0.5, 0, w * 0.5, h * 0.5)),
      );
    }
    _sparkles(canvas, Rect.fromLTWH(w * 0.62, h * 0.06, w * 0.34, h * 0.4),
        _reach(size, 0.05));
    if (_rich) {
      _goldThread(canvas, size, startX: 0, y: 0.86);
      _petals(canvas, Rect.fromLTWH(0, h * 0.62, w * 0.25, h * 0.35),
          _reach(size, 0.05), 2);
    }
  }

  void _paintGlass(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final u = size.shortestSide;
    canvas.drawCircle(
      Offset(w * .92, h * .16),
      u * .25,
      Paint()..color = palette.accentSoft,
    );
    canvas.drawCircle(
      Offset(w * .98, h * .2),
      u * .16,
      Paint()
        ..color = DsColors.white.withValues(alpha: palette.onDark ? 0.12 : 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    if (_rich) {
      _blossomCluster(canvas, Offset(0, h), _reach(size, 0.32), small: true,
          flipY: true, flipX: true);
      _satinFoot(canvas, size, height: 0.14);
    }
  }

  void _paintOffer(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    _organic(canvas, size);
    _satinFoot(canvas, size, height: 0.24);
    _blossomCluster(canvas, Offset(w, h), _reach(size, 0.42), flipY: true);
    _sparkles(canvas, Rect.fromLTWH(w * 0.05, h * 0.06, w * 0.4, h * 0.3),
        _reach(size, 0.05));
  }

  // -------------------------------------------------------------------------
  // Pieces
  // -------------------------------------------------------------------------

  /// A cluster of cherry blossoms reaching in from [corner], with a bud and
  /// two leaves. Drawn for the top-right corner; [flipX]/[flipY] turn it.
  void _blossomCluster(
    Canvas canvas,
    Offset corner,
    double r, {
    bool small = false,
    bool flipX = false,
    bool flipY = false,
  }) {
    canvas.save();
    canvas.translate(corner.dx, corner.dy);
    canvas.scale(flipX ? -1 : 1, flipY ? -1 : 1);
    // In this frame the corner is the origin and the card lies to the left
    // (negative x) and below (positive y).
    _leaf(canvas, Offset(-r * 0.5, r * 0.32), math.pi * 0.82, r * 0.42);
    _leaf(canvas, Offset(-r * 0.3, r * 0.62), math.pi * 0.62, r * 0.34);
    _blossom(canvas, Offset(-r * 0.3, r * 0.3), r * 0.36, turn: 0.2);
    if (!small) {
      _blossom(canvas, Offset(-r * 0.86, r * 0.12), r * 0.24, turn: 0.9);
      _blossom(canvas, Offset(-r * 0.08, r * 0.86), r * 0.2, turn: -0.4);
      _bud(canvas, Offset(-r * 1.1, r * 0.36), r * 0.09, 2.2);
    } else {
      _blossom(canvas, Offset(-r * 0.78, r * 0.1), r * 0.2, turn: 0.9);
    }
    canvas.restore();
  }

  /// One cherry blossom: five notched petals with a blush at the heart and
  /// gold-tipped stamens.
  void _blossom(Canvas canvas, Offset c, double r, {double turn = 0}) {
    final shader = RadialGradient(
      colors: [palette.petal, palette.petal, palette.petalDeep],
      stops: const [0, 0.38, 1],
    ).createShader(Rect.fromCircle(center: c, radius: r));
    final petalPaint = Paint()..shader = shader;
    for (var i = 0; i < 5; i++) {
      final a = turn + i * math.pi * 2 / 5;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(a);
      canvas.drawPath(_petalPath(r), petalPaint);
      canvas.restore();
    }
    canvas.drawCircle(
      c,
      r * 0.36,
      Paint()
        ..shader = RadialGradient(
          colors: [
            palette.petalDeep,
            palette.petalDeep.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.36)),
    );
    final thread = Paint()
      ..strokeWidth = math.max(0.5, r * 0.03)
      ..strokeCap = StrokeCap.round
      ..color = palette.petalDeep;
    final tip = Paint()..color = palette.gold;
    for (var i = 0; i < 8; i++) {
      final a = turn + 0.3 + i * math.pi / 4;
      final end = c + Offset(math.cos(a), math.sin(a)) * r * 0.34;
      canvas.drawLine(c, end, thread);
      canvas.drawCircle(end, math.max(0.7, r * 0.05), tip);
    }
  }

  /// A cherry petal pointing up from the origin: a rounded teardrop with the
  /// small notch at its tip.
  Path _petalPath(double r) {
    final w = r * 0.62;
    return Path()
      ..moveTo(0, 0)
      ..cubicTo(-w * 0.55, -r * 0.25, -w * 0.62, -r * 0.82, -w * 0.2, -r)
      ..quadraticBezierTo(-w * 0.06, -r * 1.01, 0, -r * 0.86)
      ..quadraticBezierTo(w * 0.06, -r * 1.01, w * 0.2, -r)
      ..cubicTo(w * 0.62, -r * 0.82, w * 0.55, -r * 0.25, 0, 0)
      ..close();
  }

  void _bud(Canvas canvas, Offset at, double s, double angle) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(angle);
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..cubicTo(-s * 0.5, -s * 0.3, -s * 0.38, -s, 0, -s * 1.1)
        ..cubicTo(s * 0.38, -s, s * 0.5, -s * 0.3, 0, 0)
        ..close(),
      Paint()..color = palette.petalDeep,
    );
    canvas.restore();
  }

  /// A slender leaf with a pale midrib.
  void _leaf(Canvas canvas, Offset base, double angle, double length) {
    final w = length * 0.3;
    canvas.save();
    canvas.translate(base.dx, base.dy);
    canvas.rotate(angle);
    final leaf = Path()
      ..moveTo(0, 0)
      ..cubicTo(length * 0.25, -w, length * 0.7, -w * 0.9, length, 0)
      ..cubicTo(length * 0.7, w * 0.7, length * 0.25, w * 0.8, 0, 0)
      ..close();
    canvas.drawPath(
      leaf,
      Paint()
        ..shader = LinearGradient(
          colors: [palette.leaf, palette.leaf.withValues(alpha: 0.55)],
        ).createShader(Rect.fromLTWH(0, -w, length, w * 2)),
    );
    canvas.drawLine(
      Offset(length * 0.08, 0),
      Offset(length * 0.85, 0),
      Paint()
        ..strokeWidth = math.max(0.5, length * 0.02)
        ..color = DsColors.white.withValues(alpha: 0.5),
    );
    canvas.restore();
  }

  /// A curved stem of leaves growing from [base] along [angle].
  void _leafSprig(Canvas canvas, Offset base, double reach, double angle) {
    canvas.save();
    canvas.translate(base.dx, base.dy);
    canvas.rotate(angle);
    final stem = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(reach * 0.5, reach * 0.12, reach, 0);
    canvas.drawPath(
      stem,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, reach * 0.018)
        ..strokeCap = StrokeCap.round
        ..color = palette.leaf,
    );
    const stops = [0.2, 0.36, 0.52, 0.68, 0.84];
    for (var i = 0; i < stops.length; i++) {
      final t = stops[i];
      final p = Offset(reach * t, reach * 0.12 * 4 * t * (1 - t) * 0.5);
      final side = i.isEven ? -1.0 : 1.0;
      _leaf(canvas, p, side * 0.85, reach * (0.3 - i * 0.03));
    }
    _leaf(canvas, Offset(reach, 0), 0, reach * 0.22);
    canvas.restore();
  }

  /// A satin band flowing along the foot of the card, lit along its crest.
  void _satinFoot(Canvas canvas, Size size, {required double height}) {
    final w = size.width;
    final h = size.height;
    final top = h * (1 - height);
    final band = Path()
      ..moveTo(0, h)
      ..lineTo(0, top + h * height * 0.6)
      ..cubicTo(w * 0.3, top - h * height * 0.2, w * 0.6, top + h * height,
          w, top)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.accentSoft.withValues(alpha: palette.accentSoft.a * 0.6),
            palette.accentSoft,
            palette.petalDeep.withValues(alpha: palette.onDark ? 0.25 : 0.35),
          ],
        ).createShader(Rect.fromLTWH(0, top, w, h - top)),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, top + h * height * 0.6)
        ..cubicTo(w * 0.3, top - h * height * 0.2, w * 0.6, top + h * height,
            w, top),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = DsColors.white.withValues(alpha: palette.onDark ? 0.25 : 0.75),
    );
  }

  /// A fine gold thread sweeping across the start side of the foot.
  void _goldThread(
    Canvas canvas,
    Size size, {
    required double startX,
    required double y,
  }) {
    final w = size.width;
    final h = size.height;
    canvas.drawPath(
      Path()
        ..moveTo(startX, h * (y - 0.12))
        ..quadraticBezierTo(w * 0.22, h * (y + 0.06), w * 0.5, h * 1.02),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [palette.gold, palette.gold.withValues(alpha: 0)],
        ).createShader(Rect.fromLTWH(0, h * (y - 0.15), w * 0.5, h * 0.3)),
    );
  }

  /// A short string of pearls across the foot.
  void _pearlString(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = math.max(2.0, size.shortestSide * 0.022);
    for (var i = 0; i < 7; i++) {
      final t = i / 6;
      final c = Offset(w * (0.06 + t * 0.36), h * (0.9 - math.sin(t * math.pi) * 0.06));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.35),
            colors: [DsColors.white, palette.accentSoft, palette.line],
            stops: const [0, 0.6, 1],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
  }

  /// Loose petals drifting across [area].
  void _petals(Canvas canvas, Rect area, double s, int count) {
    const spots = [(0.2, 0.3, 0.6), (0.75, 0.15, 2.2), (0.5, 0.75, -0.8)];
    final paint = Paint()..color = palette.petalDeep.withValues(alpha: 0.55);
    for (var i = 0; i < count; i++) {
      final (fx, fy, turn) = spots[i % spots.length];
      canvas.save();
      canvas.translate(area.left + area.width * fx, area.top + area.height * fy);
      canvas.rotate(turn);
      canvas.drawPath(_petalPath(s), paint);
      canvas.restore();
    }
  }

  void _sparkles(Canvas canvas, Rect area, double s) {
    const spots = [(0.2, 0.25, 1.0), (0.78, 0.2, 0.7), (0.6, 0.78, 0.55)];
    final paint = Paint()..color = palette.gold;
    for (final (fx, fy, k) in spots) {
      final c = Offset(area.left + area.width * fx, area.top + area.height * fy);
      final r = s * k;
      final q = r * 0.16;
      canvas.drawPath(
        Path()
          ..moveTo(c.dx, c.dy - r)
          ..quadraticBezierTo(c.dx + q, c.dy - q, c.dx + r, c.dy)
          ..quadraticBezierTo(c.dx + q, c.dy + q, c.dx, c.dy + r)
          ..quadraticBezierTo(c.dx - q, c.dy + q, c.dx - r, c.dy)
          ..quadraticBezierTo(c.dx - q, c.dy - q, c.dx, c.dy - r)
          ..close(),
        paint,
      );
    }
  }

  /// Soft organic shapes in the ground.
  void _organic(Canvas canvas, Size size) {
    final u = size.shortestSide;
    for (final (c, r) in [
      (Offset(size.width * 0.1, size.height * 0.15), u * 0.5),
      (Offset(size.width * 0.75, size.height * 0.95), u * 0.45),
    ]) {
      _bloom(canvas, c, r, palette.accentSoft);
    }
  }

  void _bloom(Canvas canvas, Offset c, double r, Color color) {
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(OharaDecorationPainter old) =>
      old.style != style ||
      old.palette != palette ||
      old.density != density ||
      old.corner != corner ||
      old.rtl != rtl;
}

/// An icon on a round badge in the card's accent: filled (a rose gradient
/// with a white icon) or soft (a tinted disc with an accent icon), as in the
/// reference stat cards.
class OharaIconBadge extends StatelessWidget {
  const OharaIconBadge({
    super.key,
    required this.icon,
    this.style = OharaCardStyle.blossom,
    this.size = 52,
    this.filled = true,
  });

  final IconData icon;
  final OharaCardStyle style;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final palette = OharaCardPalette.of(context, style);
    final onOffer = style == OharaCardStyle.offer;
    final (top, bottom) = switch (style) {
      OharaCardStyle.lavender => (DsColors.secondary300, DsColors.secondary500),
      OharaCardStyle.pearl ||
      OharaCardStyle.roseGold => (DsColors.gold300, DsColors.gold500),
      _ => (DsColors.primary300, DsColors.primary500),
    };
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: filled && !onOffer
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [top, bottom],
                )
              : null,
          color: filled && !onOffer ? null : palette.accentSoft,
          border: Border.all(
            color: DsColors.white.withValues(alpha: palette.onDark ? 0.25 : 0.9),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: bottom.withValues(alpha: filled ? 0.3 : 0.12),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Icon(
          icon,
          size: size * 0.48,
          color: filled || onOffer ? DsColors.white : palette.accent,
        ),
      ),
    );
  }
}

/// A painted gift box with a satin bow: the reference's points and offers
/// art, drawn rather than shipped as an image.
class OharaGiftArt extends StatelessWidget {
  const OharaGiftArt({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: const _GiftPainter()),
  );
}

class _GiftPainter extends CustomPainter {
  const _GiftPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final box = Rect.fromLTWH(s * 0.16, s * 0.44, s * 0.68, s * 0.5);
    final lid = Rect.fromLTWH(s * 0.1, s * 0.32, s * 0.8, s * 0.16);
    // Soft shadow on the ground.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(s * 0.5, s * 0.95),
        width: s * 0.8,
        height: s * 0.08,
      ),
      Paint()
        ..color = DsColors.primary700.withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    final body = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [DsColors.primary100, DsColors.primary300],
      ).createShader(box);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, Radius.circular(s * 0.04)),
      body,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(lid, Radius.circular(s * 0.04)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [DsColors.primary50, DsColors.primary200],
        ).createShader(lid),
    );
    final ribbon = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [DsColors.primary400, DsColors.primary600],
      ).createShader(Rect.fromLTWH(0, s * 0.3, s, s * 0.64));
    canvas.drawRect(
      Rect.fromLTWH(s * 0.44, lid.top, s * 0.12, box.bottom - lid.top),
      ribbon,
    );
    // The bow: two loops and two tails.
    for (final dir in const [-1.0, 1.0]) {
      final loop = Path()
        ..moveTo(s * 0.5, s * 0.32)
        ..cubicTo(s * (0.5 + dir * 0.06), s * 0.08, s * (0.5 + dir * 0.36),
            s * 0.12, s * (0.5 + dir * 0.06), s * 0.32)
        ..close();
      canvas.drawPath(loop, ribbon);
      canvas.drawPath(
        Path()
          ..moveTo(s * (0.5 + dir * 0.05), s * 0.22)
          ..quadraticBezierTo(s * (0.5 + dir * 0.18), s * 0.17,
              s * (0.5 + dir * 0.24), s * 0.21),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.012
          ..color = DsColors.white.withValues(alpha: 0.6),
      );
    }
    canvas.drawCircle(Offset(s * 0.5, s * 0.31), s * 0.05, ribbon);
    // Light on the lid.
    canvas.drawLine(
      Offset(lid.left + s * 0.04, lid.top + s * 0.03),
      Offset(lid.left + s * 0.3, lid.top + s * 0.03),
      Paint()
        ..strokeWidth = s * 0.012
        ..strokeCap = StrokeCap.round
        ..color = DsColors.white.withValues(alpha: 0.7),
    );
  }

  @override
  bool shouldRepaint(_GiftPainter oldDelegate) => false;
}
