import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/media_decode.dart';
import 'package:ohara/core/media/media_variants.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/home/domain/entities/home_category.dart';
import 'package:ohara/features/home/presentation/providers/home_content_provider.dart';
import 'package:ohara/features/home/presentation/widgets/home_section_header.dart';

/// "Shop by category": a rail of small decorative category cards.
///
/// These used to be circular medallions, which read as *stories*, and then
/// wide photo plates with the name over the picture. They now follow the
/// brand's card board: each department is an [OharaDecorativeCard] with its
/// picture on a clear plate and its name and piece count under it, so the
/// photograph is never hidden behind copy or ornament. Neighbouring cards take
/// different styles; a featured department is rose-gold.
class HomeCategoriesShowcase extends ConsumerWidget {
  const HomeCategoriesShowcase({super.key});

  static const double _width = 112;
  static const double _height = 150;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLoading = ref.watch(
      homeContentNotifierProvider.select((s) => s.isInitialLoading),
    );
    final categories = ref.watch(
      homeContentNotifierProvider.select(
        (s) => s.content?.featuredCategories ?? const <HomeCategory>[],
      ),
    );

    if (!isLoading && categories.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          eyebrow: context.l10n.homeCategoriesEyebrow,
          title: context.l10n.homeShopByCategory,
          onSeeAll: () => context.push(RoutePaths.categories),
        ),
        SizedBox(
          height: _height + DsSpacing.md,
          child: isLoading
              ? _skeleton()
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  // Room under the cards for their soft shadow.
                  padding: const EdgeInsets.fromLTRB(
                    DsSpacing.lg,
                    0,
                    DsSpacing.lg,
                    DsSpacing.md,
                  ),
                  itemCount: categories.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: DsSpacing.sm),
                  itemBuilder: (context, i) => _CategoryTile(
                    category: categories[i],
                    index: i,
                    onTap: () =>
                        context.push(RoutePaths.categoryOf(categories[i].slug)),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _skeleton() {
    return DsShimmer(
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.lg,
          0,
          DsSpacing.lg,
          DsSpacing.md,
        ),
        itemCount: 5,
        separatorBuilder: (_, _) => const SizedBox(width: DsSpacing.sm),
        itemBuilder: (_, _) => const DsSkeleton.box(
          width: _width,
          height: _height,
          borderRadius: DsRadius.xl,
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.index,
    required this.onTap,
  });

  final HomeCategory category;
  final int index;
  final VoidCallback onTap;

  /// Neighbours never share a style; a featured department is rose-gold.
  static const _styles = [
    OharaCardStyle.pearl,
    OharaCardStyle.blossom,
    OharaCardStyle.lavender,
    OharaCardStyle.satin,
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final style = category.isFeatured
        ? OharaCardStyle.roseGold
        : _styles[index % _styles.length];
    final palette = OharaCardPalette.of(context, style);

    // The reference board's category card: a clear picture on its own plate,
    // the department's name under it, and only a corner of ornament.
    return SizedBox(
      width: HomeCategoriesShowcase._width,
      child: OharaDecorativeCard(
        style: style,
        density: OharaDecorationDensity.subtle,
        ornamentCorner: index.isEven ? OharaCorner.topEnd : OharaCorner.topStart,
        radius: DsRadius.xl,
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.xs,
          DsSpacing.xs,
          DsSpacing.xs,
          DsSpacing.xs,
        ),
        onTap: onTap,
        child: Column(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DsRadius.lg),
                child: CachedNetworkImage(
                  imageUrl: MediaVariants.thumb(category.imageUrl),
                  memCacheWidth: MediaDecode.widthFor(
                    context,
                    HomeCategoriesShowcase._width,
                  ),
                  width: double.infinity,
                  fit: BoxFit.cover,
                  fadeInDuration: DsMotion.normal,
                  placeholder: (_, _) => ColoredBox(color: c.shimmerBase),
                  errorWidget: (_, _, _) => ColoredBox(
                    color: palette.accentSoft,
                    child: Icon(
                      Icons.local_florist_outlined,
                      color: palette.accent,
                    ),
                  ),
                ),
              ),
            ),
            DsGaps.vXs,
            Text(
              category.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.dsText.labelLarge.bold.tint(palette.ink),
            ),
            if (category.productCount > 0)
              Text(
                context.l10n.piecesCount(_compact(category.productCount)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.dsText.caption.tint(palette.inkSoft),
              ),
          ],
        ),
      ),
    );
  }

  static String _compact(int n) {
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
    return '$n';
  }
}
