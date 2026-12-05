import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/installments/presentation/providers/installments_providers.dart';
import 'package:ohara/features/installments/presentation/widgets/installment_plan_card.dart';

/// «أقساطي» — every plan she has, open ones first as the server orders them.
class InstallmentsScreen extends ConsumerWidget {
  const InstallmentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(installmentPlansProvider);

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.installmentsTitle),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(installmentPlansProvider),
        child: async.when(
          loading: () => const Center(child: DsLoadingIndicator()),
          error: (_, _) => DsErrorState(
            message: l10n.installmentsLoadError,
            onRetry: () => ref.invalidate(installmentPlansProvider),
          ),
          data: (plans) => plans.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    DsGaps.vXxxl,
                    DsEmptyState(
                      icon: Icons.calendar_month_rounded,
                      title: l10n.installmentsEmptyTitle,
                      message: l10n.installmentsEmptyBody,
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(DsSpacing.lg),
                  itemCount: plans.length,
                  separatorBuilder: (_, _) => DsGaps.vMd,
                  itemBuilder: (context, index) {
                    final plan = plans[index];
                    return InstallmentPlanCard(
                      plan: plan,
                      onTap: () =>
                          context.push(RoutePaths.installmentOf(plan.id)),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
