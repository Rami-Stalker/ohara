import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/product.dart';
import 'package:ohara/features/smart_shopping/data/smart_shopping_remote_datasource.dart';

final smartShoppingDataSourceProvider = Provider<SmartShoppingRemoteDataSource>(
  (ref) => SmartShoppingRemoteDataSourceImpl(ref.watch(dioProvider)),
);

/// Null until a product has enough reviews; a failure hides the card.
final reviewSummaryProvider = FutureProvider.autoDispose
    .family<ReviewSummary?, String>((ref, productId) async {
      try {
        return await ref
            .watch(smartShoppingDataSourceProvider)
            .reviewSummary(productId);
      } catch (_) {
        return null;
      }
    });

final completeTheLookProvider = FutureProvider.autoDispose
    .family<List<Product>, String>((ref, productId) async {
      try {
        return await ref
            .watch(smartShoppingDataSourceProvider)
            .completeTheLook(productId);
      } catch (_) {
        return const [];
      }
    });

/// «ملخص المراجعات» — above the reviews, so she reads the gist first.
class ReviewSummaryCard extends ConsumerWidget {
  const ReviewSummaryCard({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(reviewSummaryProvider(productId)).value;
    if (summary == null || summary.summary.isEmpty) {
      return const SizedBox.shrink();
    }
    final c = context.dsColors;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.md),
      child: SurfaceCard(
        padding: const EdgeInsets.all(DsSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: c.primary),
                DsGaps.hSm,
                Expanded(
                  child: Text(
                    l10n.reviewSummaryTitle,
                    style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                  ),
                ),
                Text(
                  l10n.reviewSummaryBasis(summary.reviewsCount),
                  style: context.dsText.caption.tint(c.onSurfaceVariant),
                ),
              ],
            ),
            DsGaps.vSm,
            Text(summary.summary, style: context.dsText.body.tint(c.onSurface)),
            if (summary.praised.isNotEmpty ||
                summary.criticised.isNotEmpty) ...[
              DsGaps.vSm,
              Wrap(
                spacing: DsSpacing.xs,
                runSpacing: DsSpacing.xs,
                children: [
                  for (final label in summary.praised)
                    DsBadge(
                      label: label,
                      tone: DsBadgeTone.success,
                      icon: Icons.thumb_up_alt_outlined,
                    ),
                  for (final label in summary.criticised)
                    DsBadge(
                      label: label,
                      tone: DsBadgeTone.warning,
                      icon: Icons.info_outline_rounded,
                    ),
                ],
              ),
            ],
            if (summary.byModel) ...[
              DsGaps.vXs,
              Text(
                l10n.reviewSummaryByAi,
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// «أكملي الإطلالة» — what goes with this piece, from other departments.
class CompleteTheLookRail extends ConsumerWidget {
  const CompleteTheLookRail({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(completeTheLookProvider(productId));
    final products = async.value ?? const <Product>[];
    if (products.isEmpty && !async.isLoading) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.lg),
      child: ProductRail(
        title: context.l10n.completeTheLookTitle,
        products: products,
        isLoading: async.isLoading && products.isEmpty,
        onTapProduct: (p) => context.push(RoutePaths.productDetailsOf(p.id)),
      ),
    );
  }
}
