import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_widgets.dart';

/// «إيجاراتي» — coming up, with her now, and closed.
class MyRentalsScreen extends StatelessWidget {
  const MyRentalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: context.dsColors.background,
        appBar: OharaAppBar(
          title: l10n.rentalMyRentals,
          bottom: TabBar(
            tabs: [
              Tab(text: l10n.rentalTabUpcoming),
              Tab(text: l10n.rentalTabWithMe),
              Tab(text: l10n.rentalTabPast),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _List(filter: 'upcoming'),
            _List(filter: 'active'),
            _List(filter: 'past'),
          ],
        ),
      ),
    );
  }
}

class _List extends ConsumerWidget {
  const _List({required this.filter});

  final String filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(myRentalsProvider(filter));
    return async.when(
      loading: () => const Center(child: DsLoadingIndicator()),
      error: (_, _) => DsErrorState(
        message: l10n.rentalBookingsLoadError,
        onRetry: () => ref.invalidate(myRentalsProvider(filter)),
      ),
      data: (page) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(myRentalsProvider(filter)),
        child: page.items.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: DsSpacing.xxxl),
                  DsEmptyState(
                    icon: Icons.checkroom_outlined,
                    title: l10n.rentalNoBookings,
                    message: l10n.rentalNoBookingsBody,
                    actionLabel: l10n.rentalBrowse,
                    onAction: () => unawaited(context.push(RoutePaths.rentals)),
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
                    onTap: () => unawaited(
                      context.push(RoutePaths.rentalBookingOf(booking.id)),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
