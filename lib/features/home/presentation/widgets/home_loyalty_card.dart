import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/loyalty.dart';
import 'package:ohara/features/home/presentation/providers/home_content_provider.dart';

/// The loyalty & rewards widget — a jewel-toned membership card showing points,
/// tier progress, available coupons and a personalized reward nudge.
class HomeLoyaltyCard extends ConsumerWidget {
  const HomeLoyaltyCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLoading = ref.watch(
      homeContentNotifierProvider.select((s) => s.isInitialLoading),
    );
    final loyalty = ref.watch(
      homeContentNotifierProvider.select((s) => s.content?.loyalty),
    );

    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: DsSpacing.lg),
        child: DsShimmer(
          child: DsSkeleton.box(height: 168, borderRadius: DsRadius.xxl),
        ),
      );
    }
    if (loyalty == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
      // The reference board's points card: rose-gold ground with gold arcs
      // and sparkles, a painted gift, the points in deep rose, and pill
      // actions.
      child: OharaDecorativeCard(
        style: OharaCardStyle.roseGold,
        radius: DsRadius.xxl,
        padding: const EdgeInsets.all(DsSpacing.lg),
        onTap: () => context.push(RoutePaths.rewards),
        child: _LoyaltyBody(loyalty: loyalty),
      ),
    );
  }
}

class _LoyaltyBody extends StatelessWidget {
  const _LoyaltyBody({required this.loyalty});

  final LoyaltySummary loyalty;

  @override
  Widget build(BuildContext context) {
    final palette = OharaCardPalette.of(context, OharaCardStyle.roseGold);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.rewardsTierMember(switch (loyalty.tier) {
                      LoyaltyTier.rose => context.l10n.loyaltyTierRose,
                      LoyaltyTier.gold => context.l10n.loyaltyTierGold,
                      LoyaltyTier.platinum => context.l10n.loyaltyTierPlatinum,
                      LoyaltyTier.diamond => context.l10n.loyaltyTierDiamond,
                    }),
                    style: DsTypography.overline(palette.accent),
                  ),
                  Text(
                    context.l10n.homeLoyaltyTitle,
                    style: context.dsText.cardTitle.displayFamily.bold.tint(
                      palette.ink,
                    ),
                  ),
                  DsGaps.vXs,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '${loyalty.points}',
                        style: context.dsText.screenTitle.displayFamily.bold
                            .tint(palette.accentDeep)
                            .copyWith(height: 1),
                      ),
                      DsGaps.hXxs,
                      Text(
                        context.l10n.points,
                        style: context.dsText.labelMedium.tint(palette.inkSoft),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const OharaGiftArt(size: 84),
          ],
        ),
        const SizedBox(height: DsSpacing.md),
        if (loyalty.nextTier != null) ...[
          ClipRRect(
            borderRadius: DsRadius.borderFull,
            child: Stack(
              children: [
                Container(height: 7, color: palette.accentSoft),
                FractionallySizedBox(
                  widthFactor: loyalty.tierProgress,
                  child: Container(
                    height: 7,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [DsColors.gold300, DsColors.primary400],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: DsSpacing.xs),
        ],
        Row(
          children: [
            Icon(Icons.auto_awesome_rounded, size: 14, color: palette.gold),
            const SizedBox(width: DsSpacing.xxs),
            Expanded(
              child: Text(
                loyalty.rewardHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.dsText.labelMedium.tint(palette.inkSoft),
              ),
            ),
          ],
        ),
        const SizedBox(height: DsSpacing.md),
        Row(
          children: [
            Expanded(
              child: _LoyaltyAction(
                icon: Icons.confirmation_number_outlined,
                label: context.l10n.homeLoyaltyCoupons(
                  loyalty.availableCoupons,
                ),
                onTap: () => context.push(RoutePaths.coupons),
              ),
            ),
            const SizedBox(width: DsSpacing.sm),
            Expanded(
              child: _LoyaltyAction(
                icon: Icons.redeem_rounded,
                label: context.l10n.redeem,
                onTap: () => context.push(RoutePaths.rewards),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A white pill with a rose hairline, as on the reference's points card.
class _LoyaltyAction extends StatelessWidget {
  const _LoyaltyAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = OharaCardPalette.of(context, OharaCardStyle.roseGold);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: DsSpacing.xs),
        decoration: BoxDecoration(
          color: isDark
              ? DsColors.white.withValues(alpha: 0.08)
              : DsColors.white.withValues(alpha: 0.85),
          borderRadius: DsRadius.borderFull,
          border: Border.all(color: palette.accent.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: palette.accent),
            const SizedBox(width: DsSpacing.xxs),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.dsText.labelMedium.semibold.tint(palette.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
