import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/foundation/motion/animations/scale_animations.dart';
import 'package:ohara/core/design_system/foundation/theme/extensions/color_extension.dart';
import 'package:ohara/core/design_system/foundation/theme/extensions/shadow_extension.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_radius.dart';
import 'package:ohara/core/design_system/foundation/tokens/ds_spacing.dart';

/// Elevation level for [SurfaceCard].
enum DsCardElevation { flat, low, medium }

/// A clean, opaque content card — the workhorse container of the system.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = DsSpacing.cardPaddingLg,
    this.borderRadius = DsRadius.card,
    this.onTap,
    this.elevation = DsCardElevation.low,
    this.showBorder = true,
    this.color,
    this.semanticLabel,
    // Backwards-compatible flag (maps to elevation).
    this.useLuxuryShadow = true,
  });

  final Widget child;
  final EdgeInsets padding;
  final double borderRadius;
  final VoidCallback? onTap;
  final DsCardElevation elevation;
  final bool showBorder;
  final Color? color;

  /// Names the card when it is tappable and its contents do not already say
  /// what tapping it does.
  final String? semanticLabel;

  final bool useLuxuryShadow;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final radius = BorderRadius.circular(borderRadius);

    final shadow = switch (elevation) {
      DsCardElevation.flat => null,
      DsCardElevation.low => context.shadowXs,
      DsCardElevation.medium => context.shadowSoft,
    };

    final shape = RoundedRectangleBorder(
      borderRadius: radius,
      side: showBorder
          ? BorderSide(color: c.border.withValues(alpha: 0.5))
          : BorderSide.none,
    );

    // The fill is a Material, not a coloured box: a ListTile, switch or
    // checkbox row inside paints its ink on the nearest Material, and under a
    // coloured box every tap on it gave no feedback at all. The shadow stays
    // on a colourless box outside, and the clip keeps a full-width row's
    // highlight inside the rounded corners.
    Widget card = Material(
      color: color ?? c.card,
      shape: shape,
      borderOnForeground: false,
      clipBehavior: Clip.antiAlias,
      textStyle: DefaultTextStyle.of(context).style,
      child: Padding(
        // A decorated Container counted the border into its padding; keep
        // the content where it was.
        padding: padding.add(shape.dimensions),
        child: child,
      ),
    );
    if (useLuxuryShadow && shadow != null) {
      card = DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: shadow),
        child: card,
      );
    }

    if (onTap == null) return card;
    return DsScaleAnimations.tapScale(
      pressedScale: 0.98,
      onTap: onTap!,
      semanticLabel: semanticLabel,
      child: card,
    );
  }
}
