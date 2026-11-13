import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/components/decorations/ds_botanicals.dart';
import 'package:ohara/core/design_system/foundation/theme/extensions/color_extension.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_colors.dart';

/// Ohara's card styles: one family, several personalities.
///
/// Every style shares the soft frame's outline, its double pearl rim and its
/// tinted glow, so a screen full of them still reads as one brand. What
/// changes is the glass, the colour of the light and the ornament. Choose by
/// what the card is for, not by turn:
///
/// | Style        | Character                            | Use for                          |
/// |--------------|--------------------------------------|----------------------------------|
/// | [blossom]    | rose glass, cherry branch, petals    | hero figures, social highlights  |
/// | [ivory]      | warm ivory, rose rim, ribbon curl    | calm tiles, secondary figures    |
/// | [lavender]   | lavender glass, mauve sprig          | variety beside rose, seller data |
/// | [botanical]  | white, a sage leaf sprig in a corner | categories, gentle accents       |
/// | [satin]      | white, silk flowing along the foot   | collections, wardrobe, fashion   |
/// | [glass]      | translucent layered sheets           | over imagery and auroras         |
/// | [champagne]  | ivory-gold glass, sparkle            | boutiques, premium, rewards      |
/// | [couture]    | deep rose-to-mauve, light blossoms   | promotions and featured moments  |
/// | [plain]      | clean card, hairline rim, no ornament| dense information, tables, lists |
///
/// Ornament density ([DsOrnamentDensity]) is the second dial: `rich` for a
/// card that is the point of the screen, `quiet` for one among many, `none`
/// when the card carries a lot of information.
enum DsCardStyle {
  blossom,
  ivory,
  lavender,
  botanical,
  satin,
  glass,
  champagne,
  couture,
  plain,
}

/// How much ornament a card carries.
enum DsOrnamentDensity { none, quiet, rich }

/// What can be drawn on a card.
enum DsOrnamentKind {
  /// A flowering cherry bough reaching in from a corner.
  blossomBranch,

  /// One open cherry blossom tucked into a corner.
  blossom,

  /// Loose petals drifting near a corner.
  petals,

  /// A leafy sprig reaching in from a corner.
  leafSprig,

  /// Satin flowing along the whole foot of the card.
  silk,

  /// A single ribbon curling in from a bottom corner.
  ribbon,

  /// A small cluster of sparkles and glints.
  sparkles,

  /// Soft abstract blobs filling the ground.
  blobs,

  /// A bloom of light in a corner.
  bloom,

  /// Translucent sheets layered inside the frame, for glass.
  layers,
}

/// The corner an ornament belongs to, in reading direction.
enum DsCorner { topStart, topEnd, bottomStart, bottomEnd }

/// One ornament placed on a card.
@immutable
class DsOrnamentSpec {
  const DsOrnamentSpec(
    this.kind, {
    this.corner = DsCorner.topEnd,
    this.scale = 0.5,
    this.opacity = 1,
  });

  final DsOrnamentKind kind;
  final DsCorner corner;

  /// The ornament's reach as a share of the card's shortest side (or, for
  /// [DsOrnamentKind.silk], of its height).
  final double scale;
  final double opacity;

  @override
  bool operator ==(Object other) =>
      other is DsOrnamentSpec &&
      other.kind == kind &&
      other.corner == corner &&
      other.scale == scale &&
      other.opacity == opacity;

  @override
  int get hashCode => Object.hash(kind, corner, scale, opacity);
}

/// Everything a [DsCardStyle] resolves to in one brightness.
@immutable
class DsCardRecipe {
  const DsCardRecipe({
    required this.style,
    required this.fill,
    required this.rimTop,
    required this.rimBottom,
    required this.bevel,
    required this.glow,
    required this.ink,
    required this.inkSoft,
    required this.figure,
    required this.halo,
    required this.inks,
    required this.rich,
    required this.quiet,
    this.onDark = false,
  });

  final DsCardStyle style;

  /// The glass, from the top-start corner to the bottom-end one.
  final List<Color> fill;
  final Color rimTop;
  final Color rimBottom;

  /// The inner bevel line; transparent for none.
  final Color bevel;
  final Color glow;

  /// Icons, figures and hearts.
  final Color ink;

  /// Labels and secondary copy.
  final Color inkSoft;

  /// The gradient a hero figure is set in.
  final List<Color> figure;

  /// The blush behind an icon.
  final Color halo;
  final DsOrnamentInks inks;

  /// Ornaments at [DsOrnamentDensity.rich].
  final List<DsOrnamentSpec> rich;

  /// Ornaments at [DsOrnamentDensity.quiet].
  final List<DsOrnamentSpec> quiet;

  /// True when the glass is deep enough that copy on it is light.
  final bool onDark;

  List<DsOrnamentSpec> ornaments(DsOrnamentDensity density) =>
      switch (density) {
        DsOrnamentDensity.none => const [],
        DsOrnamentDensity.quiet => quiet,
        DsOrnamentDensity.rich => rich,
      };

  static DsCardRecipe of(BuildContext context, DsCardStyle style) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark
        ? _dark(style, context.dsColors)
        : _light(style, context.dsColors);
  }

  @override
  bool operator ==(Object other) =>
      other is DsCardRecipe &&
      other.style == style &&
      other.onDark == onDark &&
      other.inks == inks &&
      other.glow == glow &&
      other.rimTop == rimTop &&
      other.rimBottom == rimBottom &&
      other.bevel == bevel &&
      _sameColors(other.fill, fill);

  @override
  int get hashCode =>
      Object.hash(style, onDark, inks, glow, rimTop, rimBottom, bevel);
}

bool _sameColors(List<Color> a, List<Color> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// Ornament sets
// ---------------------------------------------------------------------------

const _blossomRich = [
  DsOrnamentSpec(DsOrnamentKind.bloom, corner: DsCorner.topStart, scale: 0.9),
  DsOrnamentSpec(
    DsOrnamentKind.blossomBranch,
    corner: DsCorner.topEnd,
    scale: 0.58,
  ),
  DsOrnamentSpec(
    DsOrnamentKind.petals,
    corner: DsCorner.bottomStart,
    scale: 0.42,
    opacity: 0.75,
  ),
];
const _blossomQuiet = [
  DsOrnamentSpec(DsOrnamentKind.blossom, corner: DsCorner.bottomEnd, scale: 0.2),
  DsOrnamentSpec(
    DsOrnamentKind.petals,
    corner: DsCorner.topEnd,
    scale: 0.3,
    opacity: 0.55,
  ),
];

const _ivoryRich = [
  DsOrnamentSpec(DsOrnamentKind.ribbon, corner: DsCorner.bottomStart, scale: 0.62),
  DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.topEnd, scale: 0.34),
];
const _ivoryQuiet = [
  DsOrnamentSpec(
    DsOrnamentKind.sparkles,
    corner: DsCorner.topEnd,
    scale: 0.28,
    opacity: 0.8,
  ),
];

const _lavenderRich = [
  DsOrnamentSpec(DsOrnamentKind.blobs, scale: 1),
  DsOrnamentSpec(DsOrnamentKind.leafSprig, corner: DsCorner.topStart, scale: 0.46),
  DsOrnamentSpec(
    DsOrnamentKind.sparkles,
    corner: DsCorner.bottomEnd,
    scale: 0.3,
    opacity: 0.7,
  ),
];
const _lavenderQuiet = [
  DsOrnamentSpec(DsOrnamentKind.blobs, scale: 1, opacity: 0.7),
  DsOrnamentSpec(DsOrnamentKind.leafSprig, corner: DsCorner.topStart, scale: 0.34),
];

const _botanicalRich = [
  DsOrnamentSpec(DsOrnamentKind.leafSprig, corner: DsCorner.topStart, scale: 0.5),
  DsOrnamentSpec(
    DsOrnamentKind.blossom,
    corner: DsCorner.bottomEnd,
    scale: 0.16,
    opacity: 0.85,
  ),
];
const _botanicalQuiet = [
  DsOrnamentSpec(DsOrnamentKind.leafSprig, corner: DsCorner.topStart, scale: 0.36),
];

const _satinRich = [
  DsOrnamentSpec(DsOrnamentKind.bloom, corner: DsCorner.topEnd, scale: 0.8),
  DsOrnamentSpec(DsOrnamentKind.silk, scale: 0.26),
];
const _satinQuiet = [
  DsOrnamentSpec(DsOrnamentKind.ribbon, corner: DsCorner.bottomEnd, scale: 0.5),
];

const _glassRich = [
  DsOrnamentSpec(DsOrnamentKind.layers, scale: 1),
  DsOrnamentSpec(DsOrnamentKind.bloom, corner: DsCorner.topStart, scale: 1),
  DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.topEnd, scale: 0.3),
];
const _glassQuiet = [
  DsOrnamentSpec(DsOrnamentKind.layers, scale: 1, opacity: 0.7),
  DsOrnamentSpec(DsOrnamentKind.bloom, corner: DsCorner.topStart, scale: 0.9),
];

const _champagneRich = [
  DsOrnamentSpec(DsOrnamentKind.bloom, corner: DsCorner.topEnd, scale: 0.9),
  DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.topEnd, scale: 0.36),
  DsOrnamentSpec(
    DsOrnamentKind.blossom,
    corner: DsCorner.bottomStart,
    scale: 0.17,
    opacity: 0.8,
  ),
];
const _champagneQuiet = [
  DsOrnamentSpec(
    DsOrnamentKind.sparkles,
    corner: DsCorner.topEnd,
    scale: 0.3,
    opacity: 0.85,
  ),
];

const _coutureRich = [
  DsOrnamentSpec(DsOrnamentKind.blobs, scale: 1, opacity: 0.8),
  DsOrnamentSpec(
    DsOrnamentKind.blossomBranch,
    corner: DsCorner.topEnd,
    scale: 0.58,
  ),
  DsOrnamentSpec(
    DsOrnamentKind.petals,
    corner: DsCorner.bottomStart,
    scale: 0.5,
    opacity: 0.8,
  ),
  DsOrnamentSpec(DsOrnamentKind.sparkles, corner: DsCorner.bottomEnd, scale: 0.3),
];
const _coutureQuiet = [
  DsOrnamentSpec(DsOrnamentKind.blobs, scale: 1, opacity: 0.6),
  DsOrnamentSpec(
    DsOrnamentKind.petals,
    corner: DsCorner.topEnd,
    scale: 0.4,
    opacity: 0.7,
  ),
];

// ---------------------------------------------------------------------------
// Light recipes
// ---------------------------------------------------------------------------

const _ivoryGround = Color(0xFFFFFCF8);

DsCardRecipe _light(DsCardStyle style, DsColorScheme colors) {
  // The shared rose inks; styles override what they need.
  final roseInks = DsOrnamentInks(
    petal: const Color(0xFFFFF7FA),
    petalDeep: DsColors.primary300.withValues(alpha: 0.9),
    leaf: DsColors.primary300.withValues(alpha: 0.75),
    stem: DsColors.rosewood.withValues(alpha: 0.55),
    silk: DsColors.primary100,
    silkDeep: DsColors.primary300.withValues(alpha: 0.85),
    sparkle: DsColors.gold400,
    glow: DsColors.primary200.withValues(alpha: 0.55),
  );

  return switch (style) {
    DsCardStyle.blossom => DsCardRecipe(
      style: style,
      fill: const [DsColors.white, DsColors.primary50, DsColors.primary100],
      rimTop: DsColors.white,
      rimBottom: DsColors.primary300.withValues(alpha: 0.7),
      bevel: DsColors.white.withValues(alpha: 0.9),
      glow: DsColors.primary300.withValues(alpha: 0.4),
      ink: DsColors.primary600,
      inkSoft: DsColors.neutral600,
      figure: const [DsColors.primary500, DsColors.primary700],
      halo: DsColors.primary100,
      inks: roseInks,
      rich: _blossomRich,
      quiet: _blossomQuiet,
    ),
    DsCardStyle.ivory => DsCardRecipe(
      style: style,
      fill: const [DsColors.white, _ivoryGround, DsColors.gold50],
      rimTop: DsColors.white,
      rimBottom: DsColors.primary200,
      bevel: DsColors.white.withValues(alpha: 0.9),
      glow: DsColors.gold300.withValues(alpha: 0.28),
      ink: DsColors.primary600,
      inkSoft: DsColors.neutral600,
      figure: const [DsColors.primary600, DsColors.rosewoodDeep],
      halo: DsColors.primary50,
      inks: roseInks,
      rich: _ivoryRich,
      quiet: _ivoryQuiet,
    ),
    DsCardStyle.lavender => DsCardRecipe(
      style: style,
      fill: const [DsColors.white, DsColors.secondary50, DsColors.secondary100],
      rimTop: DsColors.white,
      rimBottom: DsColors.secondary300.withValues(alpha: 0.8),
      bevel: DsColors.white.withValues(alpha: 0.9),
      glow: DsColors.secondary300.withValues(alpha: 0.38),
      ink: DsColors.secondary600,
      inkSoft: DsColors.neutral600,
      figure: const [DsColors.secondary500, DsColors.secondary700],
      halo: DsColors.secondary100,
      inks: DsOrnamentInks(
        petal: DsColors.secondary50,
        petalDeep: DsColors.secondary300,
        leaf: DsColors.secondary300.withValues(alpha: 0.8),
        stem: DsColors.secondary400.withValues(alpha: 0.7),
        silk: DsColors.secondary100,
        silkDeep: DsColors.secondary300,
        sparkle: DsColors.secondary400,
        glow: DsColors.secondary200.withValues(alpha: 0.6),
      ),
      rich: _lavenderRich,
      quiet: _lavenderQuiet,
    ),
    DsCardStyle.botanical => DsCardRecipe(
      style: style,
      fill: const [DsColors.white, DsColors.white, DsColors.primary50],
      rimTop: DsColors.white,
      rimBottom: DsColors.primary200,
      bevel: DsColors.white.withValues(alpha: 0.9),
      glow: DsColors.primary200.withValues(alpha: 0.4),
      ink: DsColors.primary600,
      inkSoft: DsColors.neutral600,
      figure: const [DsColors.primary500, DsColors.primary700],
      halo: DsColors.primary50,
      inks: DsOrnamentInks(
        petal: const Color(0xFFFFF7FA),
        petalDeep: DsColors.primary300,
        leaf: DsColors.sageGreen.withValues(alpha: 0.75),
        stem: DsColors.sageGreen,
        silk: DsColors.primary100,
        silkDeep: DsColors.primary300,
        sparkle: DsColors.gold400,
        glow: DsColors.primary100,
      ),
      rich: _botanicalRich,
      quiet: _botanicalQuiet,
    ),
    DsCardStyle.satin => DsCardRecipe(
      style: style,
      fill: const [DsColors.white, DsColors.primary50],
      rimTop: DsColors.white,
      rimBottom: DsColors.primary300.withValues(alpha: 0.6),
      bevel: DsColors.white.withValues(alpha: 0.9),
      glow: DsColors.primary300.withValues(alpha: 0.32),
      ink: DsColors.primary600,
      inkSoft: DsColors.neutral600,
      figure: const [DsColors.primary500, DsColors.secondary600],
      halo: DsColors.primary100,
      inks: roseInks,
      rich: _satinRich,
      quiet: _satinQuiet,
    ),
    DsCardStyle.glass => DsCardRecipe(
      style: style,
      fill: [
        DsColors.white.withValues(alpha: 0.72),
        DsColors.primary50.withValues(alpha: 0.6),
      ],
      rimTop: DsColors.white,
      rimBottom: DsColors.primary200.withValues(alpha: 0.8),
      bevel: DsColors.white,
      glow: DsColors.primary200.withValues(alpha: 0.3),
      ink: DsColors.primary600,
      inkSoft: DsColors.neutral600,
      figure: const [DsColors.primary500, DsColors.secondary600],
      halo: DsColors.white.withValues(alpha: 0.8),
      inks: roseInks.copyGlow(DsColors.white.withValues(alpha: 0.75)),
      rich: _glassRich,
      quiet: _glassQuiet,
    ),
    DsCardStyle.champagne => DsCardRecipe(
      style: style,
      fill: const [DsColors.white, DsColors.gold50, DsColors.gold100],
      rimTop: DsColors.white,
      rimBottom: DsColors.gold300,
      bevel: DsColors.white.withValues(alpha: 0.9),
      glow: DsColors.gold300.withValues(alpha: 0.34),
      ink: DsColors.gold600,
      inkSoft: DsColors.neutral600,
      figure: const [DsColors.gold500, DsColors.gold700],
      halo: DsColors.gold100,
      inks: DsOrnamentInks(
        petal: DsColors.white,
        petalDeep: DsColors.gold300,
        leaf: DsColors.gold300.withValues(alpha: 0.7),
        stem: DsColors.gold400.withValues(alpha: 0.6),
        silk: DsColors.gold100,
        silkDeep: DsColors.gold300,
        sparkle: DsColors.gold400,
        glow: DsColors.gold100,
      ),
      rich: _champagneRich,
      quiet: _champagneQuiet,
    ),
    DsCardStyle.couture => DsCardRecipe(
      style: style,
      fill: const [DsColors.primary400, DsColors.primary600, DsColors.secondary600],
      rimTop: DsColors.primary200,
      rimBottom: DsColors.primary700,
      bevel: DsColors.white.withValues(alpha: 0.4),
      glow: DsColors.primary500.withValues(alpha: 0.42),
      ink: DsColors.white,
      inkSoft: DsColors.white.withValues(alpha: 0.86),
      figure: const [DsColors.white, DsColors.primary100],
      halo: DsColors.white.withValues(alpha: 0.2),
      inks: DsOrnamentInks(
        petal: DsColors.white.withValues(alpha: 0.85),
        petalDeep: DsColors.primary200.withValues(alpha: 0.75),
        leaf: DsColors.white.withValues(alpha: 0.35),
        stem: DsColors.white.withValues(alpha: 0.45),
        silk: DsColors.primary300.withValues(alpha: 0.6),
        silkDeep: DsColors.primary700.withValues(alpha: 0.6),
        sparkle: DsColors.gold200,
        glow: DsColors.primary300.withValues(alpha: 0.45),
      ),
      rich: _coutureRich,
      quiet: _coutureQuiet,
      onDark: true,
    ),
    DsCardStyle.plain => DsCardRecipe(
      style: style,
      fill: [colors.card, colors.card],
      rimTop: colors.border.withValues(alpha: 0.6),
      rimBottom: colors.border,
      bevel: DsColors.transparent,
      glow: colors.shadow,
      ink: colors.primary,
      inkSoft: colors.onSurfaceVariant,
      figure: [colors.onSurface, colors.onSurface],
      halo: colors.primaryContainer,
      inks: roseInks,
      rich: const [],
      quiet: const [],
    ),
  };
}

// ---------------------------------------------------------------------------
// Dark recipes: the same personalities at night. The ground is the elevated
// surface, warmed with the style's hue; ornaments are dimmed so they glow
// rather than shout.
// ---------------------------------------------------------------------------

DsCardRecipe _dark(DsCardStyle style, DsColorScheme colors) {
  final light = _light(style, colors);
  final ground = colors.surfaceElevated;
  if (style == DsCardStyle.plain) return light;
  final (hue, ink) = switch (style) {
    DsCardStyle.lavender => (DsColors.secondary500, DsColors.secondary200),
    DsCardStyle.champagne => (DsColors.gold500, DsColors.gold200),
    DsCardStyle.couture => (DsColors.primary700, DsColors.white),
    _ => (DsColors.primary500, DsColors.primary200),
  };
  final couture = style == DsCardStyle.couture;
  return DsCardRecipe(
    style: style,
    fill: couture
        ? const [DsColors.primary700, DsColors.primary800, DsColors.secondary800]
        : [
            Color.lerp(ground, DsColors.white, 0.04)!,
            Color.lerp(ground, hue, 0.1)!,
            Color.lerp(ground, hue, 0.2)!,
          ],
    rimTop: hue.withValues(alpha: 0.55),
    rimBottom: hue.withValues(alpha: 0.25),
    bevel: DsColors.white.withValues(alpha: 0.08),
    glow: DsColors.black.withValues(alpha: 0.42),
    ink: ink,
    inkSoft: couture ? DsColors.white.withValues(alpha: 0.8) : colors.onSurfaceVariant,
    figure: couture ? const [DsColors.white, DsColors.primary100] : [ink, hue],
    halo: hue.withValues(alpha: 0.22),
    inks: style == DsCardStyle.glass
        ? light.inks.fade(0.45).copyGlow(DsColors.white.withValues(alpha: 0.1))
        : light.inks.fade(couture ? 0.6 : 0.45),
    rich: light.rich,
    quiet: light.quiet,
    onDark: true,
  );
}

extension on DsOrnamentInks {
  DsOrnamentInks copyGlow(Color glow) => DsOrnamentInks(
    petal: petal,
    petalDeep: petalDeep,
    leaf: leaf,
    stem: stem,
    silk: silk,
    silkDeep: silkDeep,
    sparkle: sparkle,
    glow: glow,
  );
}

/// Curated rotations, so a row of cards varies the way a designer would vary
/// it, not at random. Pick with [DsCardStyles.at].
abstract final class DsCardStyles {
  /// A shopper's counts: rose hero, lavender, ivory.
  static const stats = [
    DsCardStyle.blossom,
    DsCardStyle.lavender,
    DsCardStyle.satin,
  ];

  /// A boutique's counts: champagne-led, with rose and ivory.
  static const boutiqueStats = [
    DsCardStyle.champagne,
    DsCardStyle.blossom,
    DsCardStyle.ivory,
  ];

  /// Figures on a dashboard: calm, readable, still varied.
  static const dashboard = [
    DsCardStyle.ivory,
    DsCardStyle.lavender,
    DsCardStyle.botanical,
    DsCardStyle.champagne,
  ];

  /// Promotions and featured moments.
  static const featured = [
    DsCardStyle.couture,
    DsCardStyle.blossom,
    DsCardStyle.champagne,
  ];

  static DsCardStyle at(List<DsCardStyle> set, int index) =>
      set[index % set.length];
}
