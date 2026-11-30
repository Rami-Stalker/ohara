import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/rentals/presentation/screens/rental_booking_detail_screen.dart';
import 'package:ohara/features/rentals/presentation/screens/rental_shop_screen.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_widgets.dart';

/// «الحجوزات» — the counter's queue.
///
/// The first tab is *what needs you now*: requests to answer, pickups due,
/// late returns and pieces back waiting to be checked. Each card carries its
/// one obvious next step, so a busy afternoon is a column of taps rather than
/// a column of screens.
class RentalQueueScreen extends StatelessWidget {
  const RentalQueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: context.dsColors.background,
        appBar: OharaAppBar(
          title: l10n.rentalAppBookings,
          showBack: false,
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: l10n.rentalTabAttention),
              Tab(text: l10n.rentalTabUpcoming),
              Tab(text: l10n.rentalTabOut),
              Tab(text: l10n.rentalTabPast),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _Queue(filter: 'attention'),
            _Queue(filter: 'upcoming'),
            _Queue(filter: 'active'),
            _Queue(filter: 'past'),
          ],
        ),
      ),
    );
  }
}

class _Queue extends ConsumerWidget {
  const _Queue({required this.filter});

  final String filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(rentalQueueProvider(filter));
    return async.when(
      loading: () => const Center(child: DsLoadingIndicator()),
      error: (_, _) => DsErrorState(
        message: l10n.rentalBookingsLoadError,
        onRetry: () => ref.invalidate(rentalQueueProvider(filter)),
      ),
      data: (page) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(rentalQueueProvider(filter)),
        child: page.items.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: DsSpacing.xxxl),
                  DsEmptyState(
                    icon: filter == 'attention'
                        ? Icons.task_alt_rounded
                        : Icons.event_note_outlined,
                    title: filter == 'attention'
                        ? l10n.rentalQueueAllClear
                        : l10n.rentalQueueEmpty,
                    message: filter == 'attention'
                        ? l10n.rentalQueueAllClearBody
                        : null,
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.all(DsSpacing.lg),
                itemCount: page.items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: DsSpacing.sm),
                itemBuilder: (context, index) {
                  final booking = page.items[index];
                  return RentalBookingCard(
                    booking: booking,
                    trailing: _quickAction(context, ref, booking),
                    onTap: () => unawaited(
                      context.push(RoutePaths.rentalBookingOf(booking.id)),
                    ),
                  );
                },
              ),
      ),
    );
  }

  /// The one-tap step for this rental; anything needing a form (decline,
  /// settle) opens the rental instead.
  Widget? _quickAction(
    BuildContext context,
    WidgetRef ref,
    RentalBooking booking,
  ) {
    final l10n = context.l10n;
    final actions = ref.read(rentalActionsProvider);
    Widget button(String label, Future<Object?> Function() action) => DsButton(
      label: label,
      size: DsButtonSize.sm,
      isExpanded: false,
      variant: DsButtonVariant.tonal,
      onPressed: () => unawaited(runAction(context, action)),
    );
    final today = RentalLabels.format(DateTime.now());
    return switch (booking.status) {
      RentalBookingStatus.requested => button(
        l10n.rentalConfirm,
        () => actions.confirm(booking.id),
      ),
      RentalBookingStatus.confirmed
          when booking.startDate.compareTo(today) <= 0 =>
        button(l10n.rentalMarkPickedUp, () => actions.pickedUp(booking.id)),
      RentalBookingStatus.pickedUp => button(
        l10n.rentalMarkReturned,
        () => actions.returned(booking.id),
      ),
      RentalBookingStatus.returned => DsButton(
        label: l10n.rentalCloseAndSettle,
        size: DsButtonSize.sm,
        isExpanded: false,
        variant: DsButtonVariant.tonal,
        onPressed: () =>
            unawaited(context.push(RoutePaths.rentalBookingOf(booking.id))),
      ),
      _ => null,
    };
  }
}

/// «خزانتي» — every piece the shop lends, live or hidden.
class RentalWardrobeScreen extends ConsumerWidget {
  const RentalWardrobeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(myRentalItemsProvider);
    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.rentalAppWardrobe, showBack: false),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () =>
            unawaited(context.push(RoutePaths.rentalItemEditorOf(null))),
        icon: const Icon(Icons.add_rounded),
        label: Text(l10n.rentalAddPiece),
      ),
      body: async.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          message: l10n.rentalWorkspaceLoadError,
          onRetry: () => ref.invalidate(myRentalItemsProvider),
        ),
        data: (items) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(myRentalItemsProvider),
          child: items.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: DsSpacing.xxxl),
                    DsEmptyState(
                      icon: Icons.checkroom_outlined,
                      title: l10n.rentalWardrobeEmpty,
                      message: l10n.rentalWardrobeEmptyBody,
                      actionLabel: l10n.rentalAddPiece,
                      onAction: () => unawaited(
                        context.push(RoutePaths.rentalItemEditorOf(null)),
                      ),
                    ),
                  ],
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(
                    DsSpacing.lg,
                    DsSpacing.lg,
                    DsSpacing.lg,
                    96,
                  ),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 240,
                    mainAxisSpacing: DsSpacing.md,
                    crossAxisSpacing: DsSpacing.md,
                    childAspectRatio: 0.6,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return RentalItemCard(
                      item: item,
                      showShop: false,
                      onTap: () => unawaited(
                        context.push(RoutePaths.rentalItemEditorOf(item.id)),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// «التقييمات» — what renters said, and the shop's answers.
class RentalReviewsScreen extends ConsumerWidget {
  const RentalReviewsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: context.dsColors.background,
        appBar: OharaAppBar(
          title: l10n.rentalReviews,
          showBack: false,
          bottom: TabBar(
            tabs: [
              Tab(text: l10n.rentalReviewsUnanswered),
              Tab(text: l10n.rentalReviewsAll),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_Reviews(unanswered: true), _Reviews(unanswered: false)],
        ),
      ),
    );
  }
}

class _Reviews extends ConsumerWidget {
  const _Reviews({required this.unanswered});

  final bool unanswered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(rentalOwnReviewsProvider(unanswered));
    return async.when(
      loading: () => const Center(child: DsLoadingIndicator()),
      error: (_, _) => DsErrorState(
        message: l10n.rentalWorkspaceLoadError,
        onRetry: () => ref.invalidate(rentalOwnReviewsProvider(unanswered)),
      ),
      data: (page) => page.items.isEmpty
          ? DsEmptyState(
              icon: Icons.reviews_outlined,
              title: unanswered
                  ? l10n.rentalReviewsAllAnswered
                  : l10n.rentalReviewsNone,
            )
          : ListView.separated(
              padding: const EdgeInsets.all(DsSpacing.lg),
              itemCount: page.items.length,
              separatorBuilder: (_, _) => const SizedBox(height: DsSpacing.sm),
              itemBuilder: (context, index) {
                final review = page.items[index];
                return RentalReviewTile(
                  review: review,
                  onReply: () => unawaited(_reply(context, ref, review)),
                );
              },
            ),
    );
  }

  Future<void> _reply(
    BuildContext context,
    WidgetRef ref,
    RentalReview review,
  ) async {
    final l10n = context.l10n;
    final body = await DsDialog.prompt(
      context,
      title: l10n.rentalReply,
      initialValue: review.shopReply,
      hintText: l10n.rentalReplyHint,
      maxLines: 4,
      maxLength: 1000,
    );
    if (body == null || body.trim().isEmpty || !context.mounted) return;
    await runAction(
      context,
      () => ref.read(rentalActionsProvider).reply(review.id, body.trim()),
    );
  }
}
