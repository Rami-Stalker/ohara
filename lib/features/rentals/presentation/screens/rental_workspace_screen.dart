import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/rentals/data/datasources/rentals_remote_datasource.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';

/// «اليوم» — the rental shop app's first screen.
///
/// Built around the counter's day rather than around totals: what has to be
/// answered, who is collecting today, what is coming back, what is late.
/// Totals are below, because a shop owner opens this at ten in the morning to
/// know who is walking in, not what the month came to.
class RentalWorkspaceScreen extends ConsumerWidget {
  const RentalWorkspaceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final shop = ref.watch(myRentalShopProvider);
    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.rentalAppToday, showBack: false),
      body: shop.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          message: l10n.rentalWorkspaceLoadError,
          onRetry: () => ref.invalidate(myRentalShopProvider),
        ),
        data: (shop) => shop == null
            ? ListView(
                children: [
                  const SizedBox(height: DsSpacing.xxxl),
                  DsEmptyState(
                    icon: Icons.storefront_outlined,
                    title: l10n.rentalOpenOnOhara,
                    message: l10n.rentalOpenOnOharaBody,
                    actionLabel: l10n.rentalStart,
                    onAction: () =>
                        unawaited(context.push(RoutePaths.rentalShopEditor)),
                  ),
                ],
              )
            : RefreshIndicator(
                onRefresh: () async {
                  ref
                    ..invalidate(myRentalShopProvider)
                    ..invalidate(rentalSummaryProvider);
                },
                child: _Dashboard(shop: shop),
              ),
      ),
      floatingActionButton: shop.value == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () =>
                  unawaited(context.push(RoutePaths.rentalItemEditorOf(null))),
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.rentalAddPiece),
            ),
    );
  }
}

class _Dashboard extends ConsumerWidget {
  const _Dashboard({required this.shop});

  final RentalShop shop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final summary = ref.watch(rentalSummaryProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.lg,
        DsSpacing.lg,
        DsSpacing.lg,
        96,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                shop.name,
                style: context.dsText.sectionTitle.tint(c.onSurface),
              ),
            ),
            DsBadge(
              label: switch (shop.status) {
                RentalShopStatus.active => l10n.rentalLive,
                RentalShopStatus.draft => l10n.rentalDraft,
                RentalShopStatus.suspended => l10n.rentalSuspended,
              },
              tone: switch (shop.status) {
                RentalShopStatus.active => DsBadgeTone.success,
                RentalShopStatus.draft => DsBadgeTone.neutral,
                RentalShopStatus.suspended => DsBadgeTone.sale,
              },
            ),
          ],
        ),
        DsGaps.vMd,
        summary.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(DsSpacing.xl),
            child: Center(child: DsLoadingIndicator()),
          ),
          error: (_, _) => DsErrorState(
            message: l10n.rentalWorkspaceLoadError,
            onRetry: () => ref.invalidate(rentalSummaryProvider),
          ),
          data: (s) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._checklist(context, ref, s),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: DsSpacing.sm,
                crossAxisSpacing: DsSpacing.sm,
                childAspectRatio: 1.05,
                children: [
                  _Tile(
                    value: s.requestsWaiting,
                    label: l10n.rentalKpiRequests,
                    icon: Icons.mark_email_unread_outlined,
                    urgent: s.requestsWaiting > 0,
                    onTap: () => context.go(RoutePaths.rentalQueue),
                  ),
                  _Tile(
                    value: s.pickupsToday,
                    label: l10n.rentalKpiPickupsToday,
                    icon: Icons.shopping_bag_outlined,
                    onTap: () => context.go(RoutePaths.rentalQueue),
                  ),
                  _Tile(
                    value: s.returnsToday,
                    label: l10n.rentalKpiReturnsToday,
                    icon: Icons.assignment_return_outlined,
                    onTap: () => context.go(RoutePaths.rentalQueue),
                  ),
                  _Tile(
                    value: s.overdue,
                    label: l10n.rentalKpiOverdue,
                    icon: Icons.warning_amber_rounded,
                    urgent: s.overdue > 0,
                    onTap: () => context.go(RoutePaths.rentalQueue),
                  ),
                  _Tile(
                    value: s.outNow,
                    label: l10n.rentalKpiOutNow,
                    icon: Icons.checkroom_rounded,
                  ),
                  _Tile(
                    value: s.awaitingCheck,
                    label: l10n.rentalKpiAwaitingCheck,
                    icon: Icons.fact_check_outlined,
                    urgent: s.awaitingCheck > 0,
                    onTap: () => context.go(RoutePaths.rentalQueue),
                  ),
                ],
              ),
              DsGaps.vLg,
              SurfaceCard(
                padding: const EdgeInsets.all(DsSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.rentalThisMonth,
                      style: context.dsText.cardTitle.tint(c.onSurface),
                    ),
                    DsGaps.vSm,
                    _Row(
                      label: l10n.rentalCompletedRentals,
                      value: '${s.completedThisMonth}',
                    ),
                    _Row(
                      label: l10n.rentalEarnedRecorded,
                      value: s.earnedThisMonth.isEmpty
                          ? '—'
                          : s.earnedThisMonth
                                .map((m) => m.format())
                                .join(' + '),
                    ),
                    _Row(
                      label: l10n.rentalDepositsHeld,
                      value: s.depositsHeld.isEmpty
                          ? '—'
                          : s.depositsHeld.map((m) => m.format()).join(' + '),
                    ),
                    _Row(
                      label: l10n.rentalPickupsThisWeek,
                      value: '${s.pickupsThisWeek}',
                    ),
                    _Row(
                      label: l10n.rentalRating,
                      value: s.reviewsCount == 0
                          ? '—'
                          : '${s.rating.toStringAsFixed(1)} ★ (${s.reviewsCount})',
                    ),
                    DsGaps.vXs,
                    Text(
                      l10n.rentalRecordedNote,
                      style: context.dsText.micro.tint(c.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (s.unansweredReviews > 0) ...[
                DsGaps.vMd,
                _Notice(
                  message: l10n.rentalUnansweredReviews(s.unansweredReviews),
                  action: l10n.rentalAnswer,
                  onAction: () => context.go(RoutePaths.rentalReviews),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// What stands between this shop and a woman renting from it, one step at
  /// a time in the order they must be done.
  List<Widget> _checklist(
    BuildContext context,
    WidgetRef ref,
    RentalShopSummary s,
  ) {
    final l10n = context.l10n;
    Widget notice(String message, String action, VoidCallback onAction) =>
        Padding(
          padding: const EdgeInsets.only(bottom: DsSpacing.md),
          child: _Notice(message: message, action: action, onAction: onAction),
        );
    if (!s.hasItems) {
      return [
        notice(
          l10n.rentalChecklistItems,
          l10n.rentalAddPiece,
          () => unawaited(context.push(RoutePaths.rentalItemEditorOf(null))),
        ),
      ];
    }
    if (!s.hasPhoto) {
      return [
        notice(
          l10n.rentalChecklistPhoto,
          l10n.rentalEditShop,
          () => unawaited(context.push(RoutePaths.rentalShopEditor)),
        ),
      ];
    }
    if (s.status == RentalShopStatus.draft) {
      return [
        notice(
          l10n.rentalChecklistPublish,
          l10n.rentalPublish,
          () => unawaited(_publish(context, ref)),
        ),
      ];
    }
    if (s.status == RentalShopStatus.suspended) {
      return [
        Padding(
          padding: const EdgeInsets.only(bottom: DsSpacing.md),
          child: _Notice(message: l10n.rentalSuspendedBody),
        ),
      ];
    }
    return const [];
  }

  Future<void> _publish(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    try {
      await ref
          .read(rentalActionsProvider)
          .saveShop(
            RentalShopDraft(
              name: shop.name,
              governorate: shop.governorate,
              city: shop.city,
              addressLine: shop.addressLine ?? '',
              publish: true,
            ),
          );
      if (!context.mounted) return;
      DsSnackbar.success(context, l10n.rentalPublished);
    } on AppException catch (error) {
      if (!context.mounted) return;
      DsSnackbar.error(
        context,
        error.message.isNotEmpty ? error.message : l10n.rentalPublishFailed,
      );
    }
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.value,
    required this.label,
    required this.icon,
    this.urgent = false,
    this.onTap,
  });

  final int value;
  final String label;
  final IconData icon;
  final bool urgent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final tint = urgent ? c.error : c.primary;
    return Semantics(
      button: onTap != null,
      label: '$label: $value',
      child: SurfaceCard(
        onTap: onTap,
        padding: const EdgeInsets.all(DsSpacing.sm),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20, color: tint),
            DsGaps.vXxs,
            Text(
              '$value',
              style: context.dsText.sectionTitle.tint(
                urgent ? c.error : c.onSurface,
              ),
            ),
            Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: context.dsText.micro.tint(c.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DsSpacing.xxs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: context.dsText.body.tint(c.onSurfaceVariant),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: context.dsText.body.semibold.tint(c.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.message, this.action, this.onAction});

  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Container(
      padding: const EdgeInsets.all(DsSpacing.md),
      decoration: BoxDecoration(
        color: c.warning.withValues(alpha: 0.10),
        borderRadius: DsRadius.borderLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 16, color: c.warning),
              const SizedBox(width: DsSpacing.xs),
              Expanded(
                child: Text(
                  message,
                  style: context.dsText.body.tint(c.onSurface),
                ),
              ),
            ],
          ),
          if (action != null && onAction != null) ...[
            DsGaps.vXs,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: DsButton(
                label: action!,
                size: DsButtonSize.sm,
                isExpanded: false,
                variant: DsButtonVariant.tonal,
                onPressed: onAction,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
