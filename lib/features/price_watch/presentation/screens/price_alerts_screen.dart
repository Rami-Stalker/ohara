import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/authorized_media_image.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/price_watch/presentation/price_watch_providers.dart';

/// «تنبيهات الأسعار» — every price she is waiting for, and how far off it is.
class PriceAlertsScreen extends ConsumerWidget {
  const PriceAlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(priceAlertsProvider);

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.priceAlertsTitle),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(priceAlertsProvider),
        child: async.when(
          loading: () => const Center(child: DsLoadingIndicator()),
          error: (_, _) => DsErrorState(
            message: l10n.priceAlertFailed,
            onRetry: () => ref.invalidate(priceAlertsProvider),
          ),
          data: (alerts) => alerts.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    DsGaps.vXxxl,
                    DsEmptyState(
                      icon: Icons.notifications_none_rounded,
                      title: l10n.priceAlertsEmptyTitle,
                      message: l10n.priceAlertsEmptyBody,
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(DsSpacing.lg),
                  itemCount: alerts.length,
                  separatorBuilder: (_, _) => DsGaps.vSm,
                  itemBuilder: (context, index) {
                    final alert = alerts[index];
                    return SurfaceCard(
                      onTap: () => context.push(
                        RoutePaths.productDetailsOf(alert.productId),
                      ),
                      padding: const EdgeInsets.all(DsSpacing.md),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: DsRadius.borderMd,
                            child: SizedBox(
                              width: 56,
                              height: 56,
                              child: alert.image == null
                                  ? ColoredBox(color: c.surfaceVariant)
                                  : AuthorizedMediaImage(
                                      url: alert.image!,
                                      width: 56,
                                      height: 56,
                                      variantWidth: 112,
                                    ),
                            ),
                          ),
                          DsGaps.hSm,
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  alert.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.dsText.body.semibold.tint(
                                    c.onSurface,
                                  ),
                                ),
                                Text(
                                  l10n.priceAlertTarget(alert.target.format()),
                                  style: context.dsText.caption.tint(c.primary),
                                ),
                                if (alert.current != null)
                                  Text(
                                    l10n.priceAlertCurrent(
                                      alert.current!.format(),
                                    ),
                                    style: context.dsText.caption.tint(
                                      c.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (alert.triggered)
                            DsBadge(
                              label: l10n.priceAlertReached,
                              tone: DsBadgeTone.success,
                            ),
                          IconButton(
                            tooltip: l10n.priceAlertRemove,
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => ref
                                .read(priceWatchActionsProvider)
                                .remove(alert.productId),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
