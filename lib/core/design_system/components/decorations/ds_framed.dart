import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/components/decorations/ds_card_style.dart';
import 'package:ohara/core/design_system/components/decorations/ds_frame_shape.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_colors.dart';

/// Hands a [DsCardStyle] down to the cards below it.
///
/// A row or grid of figures wraps each child in a scope with the next style
/// of a curated set ([DsCardStyleScope.cycle]), and the cards read it with
/// [DsCardStyleScope.of]. The cards stay simple widgets; the row decides how
/// they vary.
class DsCardStyleScope extends InheritedWidget {
  const DsCardStyleScope({
    super.key,
    required this.style,
    required super.child,
  });

  final DsCardStyle style;

  /// The style above [context], or [fallback] when there is none.
  static DsCardStyle of(BuildContext context, {DsCardStyle? fallback}) =>
      context.dependOnInheritedWidgetOfExactType<DsCardStyleScope>()?.style ??
      fallback ??
      DsCardStyle.ivory;

  /// Whether a scope is set above [context].
  static bool isSet(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DsCardStyleScope>() != null;

  /// [children] each wrapped in the next style of [set].
  static List<Widget> cycle(List<Widget> children, List<DsCardStyle> set) => [
    for (var i = 0; i < children.length; i++)
      DsCardStyleScope(style: DsCardStyles.at(set, i), child: children[i]),
  ];

  @override
  bool updateShouldNotify(DsCardStyleScope oldWidget) =>
      oldWidget.style != style;
}

/// A photograph plate in Ohara's soft frame: the picture clipped to the
/// frame, a soft tinted glow under it and a pearl bevel just inside the edge.
///
/// For product, category and store imagery. The picture stays the hero; the
/// frame adds only the edge and the light.
class DsFramedImage extends StatelessWidget {
  const DsFramedImage({
    super.key,
    required this.child,
    this.radius,
    this.glow,
    this.bevel = true,
  });

  final Widget child;

  /// The corner radius; defaults to [DsFrame.radiusFor] of the plate's size.
  final double? radius;

  /// The glow under the plate; none when null.
  final Color? glow;
  final bool bevel;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: glow == null ? null : _PlateGlow(color: glow!, radius: radius),
      foregroundPainter: bevel ? _PlateBevel(radius: radius) : null,
      child: ClipPath(
        clipper: DsFrameClipper(radius: radius),
        child: child,
      ),
    );
  }
}

class _PlateGlow extends CustomPainter {
  const _PlateGlow({required this.color, this.radius});

  final Color color;
  final double? radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawPath(
      dsFramePath(rect.deflate(4), radius: radius).shift(const Offset(0, 7)),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
  }

  @override
  bool shouldRepaint(_PlateGlow old) =>
      old.color != color || old.radius != radius;
}

class _PlateBevel extends CustomPainter {
  const _PlateBevel({this.radius});

  final double? radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = radius ?? DsFrame.radiusFor(size);
    // The outer pearl edge, brightest at the top like light on a glass rim.
    canvas.drawPath(
      dsFramePath(rect.deflate(0.6), radius: r),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            DsColors.white.withValues(alpha: 0.75),
            DsColors.white.withValues(alpha: 0.15),
          ],
        ).createShader(rect),
    );
    const inset = 3.5;
    canvas.drawPath(
      dsFramePath(rect.deflate(inset), radius: DsFrame.nested(r, inset)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = DsColors.white.withValues(alpha: 0.28),
    );
  }

  @override
  bool shouldRepaint(_PlateBevel old) => old.radius != radius;
}

/// The look a category takes from what it is.
///
/// Read from the category's name or slug, in Arabic or English: evening
/// dresses bloom, abayas and scarves flow in silk, beauty catches light,
/// perfume and jewellery are champagne, bags take a ribbon, the home and
/// children's corners are botanical. Anything else takes the next look of
/// a curated cycle, so a grid never repeats itself in a row.
@immutable
class DsCategoryMotif {
  const DsCategoryMotif({
    required this.style,
    required this.icon,
    required this.ornaments,
  });

  final DsCardStyle style;
  final IconData icon;

  /// The ornaments the category's card carries.
  final List<DsOrnamentSpec> ornaments;

  static DsCategoryMotif of(String name, {int index = 0}) {
    final key = name.toLowerCase();
    bool has(List<String> words) => words.any(key.contains);

    if (has(['سهر', 'فستان', 'فساتين', 'عرس', 'عروس', 'زفاف', 'dress', 'evening', 'bridal', 'gown'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.blossom,
        icon: Icons.checkroom_rounded,
        ornaments: [
          DsOrnamentSpec(DsOrnamentKind.bloom, corner: DsCorner.topStart, scale: 0.9),
          DsOrnamentSpec(DsOrnamentKind.blossomBranch, corner: DsCorner.topEnd, scale: 0.55),
        ],
      );
    }
    if (has(['عباي', 'حجاب', 'شال', 'طرح', 'محتشم', 'abaya', 'hijab', 'scarf', 'modest', 'silk', 'حرير'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.lavender,
        icon: Icons.dry_cleaning_rounded,
        ornaments: [DsOrnamentSpec(DsOrnamentKind.silk, scale: 0.22, opacity: 0.85)],
      );
    }
    if (has(['تجميل', 'مكياج', 'ميك', 'عناية', 'بشر', 'beauty', 'makeup', 'skin', 'cosmetic', 'nail', 'أظافر'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.glass,
        icon: Icons.face_retouching_natural,
        ornaments: [
          DsOrnamentSpec(DsOrnamentKind.bloom, corner: DsCorner.topStart, scale: 1),
          DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.topEnd, scale: 0.4),
        ],
      );
    }
    if (has(['عطر', 'عطور', 'بخور', 'perfume', 'fragrance', 'oud', 'عود'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.champagne,
        icon: Icons.spa_rounded,
        ornaments: [
          DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.topEnd, scale: 0.38),
          DsOrnamentSpec(DsOrnamentKind.blossom, corner: DsCorner.bottomStart, scale: 0.16, opacity: 0.8),
        ],
      );
    }
    if (has(['مجوهر', 'ذهب', 'إكسسوار', 'اكسسوار', 'ساع', 'jewel', 'gold', 'accessor', 'watch'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.champagne,
        icon: Icons.diamond_outlined,
        ornaments: [
          DsOrnamentSpec(DsOrnamentKind.bloom, corner: DsCorner.topEnd, scale: 0.9),
          DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.topEnd, scale: 0.4),
        ],
      );
    }
    if (has(['حقيب', 'حقائب', 'شنط', 'شنطة', 'bag', 'clutch', 'purse'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.ivory,
        icon: Icons.shopping_bag_rounded,
        ornaments: [
          DsOrnamentSpec(DsOrnamentKind.ribbon, corner: DsCorner.bottomStart, scale: 0.5),
          DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.topEnd, scale: 0.28, opacity: 0.8),
        ],
      );
    }
    if (has(['حذاء', 'أحذية', 'احذية', 'كعب', 'shoe', 'heel', 'sandal'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.satin,
        icon: Icons.ice_skating_outlined,
        ornaments: [DsOrnamentSpec(DsOrnamentKind.ribbon, corner: DsCorner.bottomEnd, scale: 0.55)],
      );
    }
    if (has(['نوم', 'بيجام', 'لانجري', 'داخلي', 'sleep', 'pajama', 'lingerie'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.satin,
        icon: Icons.nightlight_round,
        ornaments: [DsOrnamentSpec(DsOrnamentKind.silk, scale: 0.22)],
      );
    }
    if (has(['أطفال', 'اطفال', 'بنات', 'طفل', 'kid', 'child', 'baby', 'girl'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.botanical,
        icon: Icons.child_care_rounded,
        ornaments: [
          DsOrnamentSpec(DsOrnamentKind.leafSprig, corner: DsCorner.topStart, scale: 0.45),
          DsOrnamentSpec(DsOrnamentKind.petals, corner: DsCorner.bottomEnd, scale: 0.35, opacity: 0.7),
        ],
      );
    }
    if (has(['منزل', 'بيت', 'ديكور', 'مفروش', 'home', 'decor', 'living'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.botanical,
        icon: Icons.weekend_rounded,
        ornaments: [DsOrnamentSpec(DsOrnamentKind.leafSprig, corner: DsCorner.topStart, scale: 0.5)],
      );
    }
    if (has(['رياض', 'sport', 'gym', 'active'])) {
      return const DsCategoryMotif(
        style: DsCardStyle.lavender,
        icon: Icons.self_improvement_rounded,
        ornaments: [DsOrnamentSpec(DsOrnamentKind.blobs, scale: 1)],
      );
    }
    return _cycle[index % _cycle.length];
  }

  static const _cycle = [
    DsCategoryMotif(
      style: DsCardStyle.blossom,
      icon: Icons.local_florist_outlined,
      ornaments: [
        DsOrnamentSpec(DsOrnamentKind.petals, corner: DsCorner.topEnd, scale: 0.4, opacity: 0.8),
        DsOrnamentSpec(DsOrnamentKind.blossom, corner: DsCorner.bottomStart, scale: 0.16),
      ],
    ),
    DsCategoryMotif(
      style: DsCardStyle.lavender,
      icon: Icons.style_outlined,
      ornaments: [
        DsOrnamentSpec(DsOrnamentKind.blobs, scale: 1),
        DsOrnamentSpec(DsOrnamentKind.leafSprig, corner: DsCorner.topStart, scale: 0.4),
      ],
    ),
    DsCategoryMotif(
      style: DsCardStyle.botanical,
      icon: Icons.spa_outlined,
      ornaments: [DsOrnamentSpec(DsOrnamentKind.leafSprig, corner: DsCorner.topStart, scale: 0.45)],
    ),
    DsCategoryMotif(
      style: DsCardStyle.satin,
      icon: Icons.checkroom_rounded,
      ornaments: [DsOrnamentSpec(DsOrnamentKind.silk, scale: 0.22)],
    ),
    DsCategoryMotif(
      style: DsCardStyle.ivory,
      icon: Icons.card_giftcard_rounded,
      ornaments: [
        DsOrnamentSpec(DsOrnamentKind.ribbon, corner: DsCorner.bottomStart, scale: 0.5),
        DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.topEnd, scale: 0.28),
      ],
    ),
    DsCategoryMotif(
      style: DsCardStyle.champagne,
      icon: Icons.auto_awesome_outlined,
      ornaments: [DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.topEnd, scale: 0.36)],
    ),
  ];

  /// A deep wash in the motif's hue, for laying copy over a photograph.
  Color veil(BuildContext context) => switch (style) {
    DsCardStyle.lavender => DsColors.secondary800,
    DsCardStyle.champagne => DsColors.gold700,
    DsCardStyle.botanical => DsColors.rosewoodDeep,
    DsCardStyle.ivory => DsColors.rosewoodDeep,
    DsCardStyle.glass || DsCardStyle.satin => DsColors.secondary700,
    _ => DsColors.primary800,
  };
}
