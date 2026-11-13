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

/// "Shop by category" — a rail of landscape merchandising tiles.
///
/// These used to be circular medallions, which read as *stories*: the same
/// shape, the same size, the same ring, sitting two sections above the actual
/// stories rail. A department is not a person and has nothing to watch, so the
/// shape now says shelf instead — a wide framed plate with the department name
/// and its piece count set over the photo. Featured departments keep a
/// champagne hairline as the only carry-over.
class HomeCategoriesShowcase extends ConsumerWidget {
  const HomeCategoriesShowcase({super.key});

  static const double _width = 138;
  static const double _height = 92;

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
        // Room under the plates for their glow, so the rail does not cut it
        // off in a hard line.
        SizedBox(
          height: _height + DsSpacing.lg,
          child: isLoading
              ? _skeleton()
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(
                    DsSpacing.lg,
                    0,
                    DsSpacing.lg,
                    DsSpacing.lg,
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
          DsSpacing.lg,
        ),
        itemCount: 5,
        separatorBuilder: (_, _) => const SizedBox(width: DsSpacing.sm),
        itemBuilder: (_, _) => const DsSkeleton.box(
          width: _width,
          height: _height,
          borderRadius: 22,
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

  static const double _radius = 22;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    // What the department is decides its look: silk for abayas, blossom for
    // evening wear, light for beauty. See [DsCategoryMotif].
    final motif = DsCategoryMotif.of(
      '${category.slug} ${category.label}',
      index: index,
    );
    final veil = motif.veil(context);

    final plate = SizedBox(
      width: HomeCategoriesShowcase._width,
      height: HomeCategoriesShowcase._height,
      child: DsFramedImage(
        radius: _radius,
        glow: veil.withValues(alpha: 0.28),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CachedNetworkImage(
              imageUrl: MediaVariants.thumb(category.imageUrl),
              memCacheWidth: MediaDecode.widthFor(
                context,
                HomeCategoriesShowcase._width,
              ),
              fit: BoxFit.cover,
              fadeInDuration: DsMotion.normal,
              placeholder: (_, _) => ColoredBox(color: c.shimmerBase),
              errorWidget: (_, _, _) => ColoredBox(color: c.surfaceVariant),
            ),
            // A wash in the department's own hue rising from the foot, in
            // place of a grey scrim: the copy stays legible and the rail
            // reads as a set of colours rather than a row of shadows.
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      veil.withValues(alpha: 0.82),
                      veil.withValues(alpha: 0.28),
                      veil.withValues(alpha: 0),
                    ],
                    stops: const [0, 0.5, 0.85],
                  ),
                ),
              ),
            ),
            // Its motif, in light, over the photograph's top corner.
            IgnorePointer(
              child: DsOrnamentLayer(
                style: DsCardStyle.couture,
                ornaments: [
                  DsOrnamentSpec(
                    category.isFeatured
                        ? DsOrnamentKind.sparkles
                        : DsOrnamentKind.petals,
                    corner: DsCorner.topEnd,
                    scale: 0.5,
                    opacity: 0.75,
                  ),
                ],
              ),
            ),
            PositionedDirectional(
              start: DsSpacing.sm,
              end: DsSpacing.xs,
              bottom: DsSpacing.xs + 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    category.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.dsText.labelLarge.copyWith(
                      color: DsColors.onMedia,
                      fontWeight: DsTypography.bold,
                      height: 1.2,
                      shadows: const [
                        Shadow(blurRadius: 8, color: DsColors.mediaScrim),
                      ],
                    ),
                  ),
                  if (category.productCount > 0)
                    Text(
                      context.l10n.piecesCount(_compact(category.productCount)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.dsText.caption.copyWith(
                        color: DsColors.onMedia.withValues(alpha: 0.88),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return DsScaleAnimations.tapScale(
      pressedScale: 0.97,
      onTap: onTap,
      child: category.isFeatured
          // A featured department keeps its champagne thread, now in the
          // frame's own outline.
          ? CustomPaint(
              foregroundPainter: _ChampagneThread(radius: _radius),
              child: plate,
            )
          : plate,
    );
  }

  static String _compact(int n) {
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
    return '$n';
  }
}

/// A champagne thread around a featured department's plate.
class _ChampagneThread extends CustomPainter {
  const _ChampagneThread({required this.radius});

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.8);
    canvas.drawPath(
      dsFramePath(rect, radius: radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [DsColors.gold200, DsColors.gold400, DsColors.gold200],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_ChampagneThread old) => old.radius != radius;
}
