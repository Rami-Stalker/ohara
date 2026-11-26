import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/installments/domain/entities/installment.dart';
import 'package:ohara/features/installments/presentation/providers/installments_providers.dart';

/// «قسّطيها» at checkout: pay in full, or pick how many instalments.
///
/// Shows nothing at all when she does not qualify and the reason is not one
/// she can act on here — a checkout is not the place to explain a credit
/// decision. When she could qualify by doing something (signing in), the
/// reason is shown under a disabled option instead.
///
/// The figures are the server's quote for the basket as it stands; checkout
/// re-derives the plan from the final total when the order is placed.
class InstallmentChoiceCard extends ConsumerWidget {
  const InstallmentChoiceCard({
    super.key,
    required this.total,
    required this.selectedCount,
    required this.onChanged,
  });

  final Money? total;

  /// Null for «pay in full».
  final int? selectedCount;
  final ValueChanged<InstallmentOption?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = this.total;
    if (total == null || total.isZero) return const SizedBox.shrink();
    final quote = ref.watch(installmentQuoteProvider(total)).value;
    if (quote == null) return const SizedBox.shrink();
    if (!quote.eligible && !quote.needsSignIn && quote.reasonCode != 'OVERDUE') {
      return const SizedBox.shrink();
    }

    final c = context.dsColors;
    final l10n = context.l10n;
    final selected = quote.options
        .where((option) => option.count == selectedCount)
        .firstOrNull;

    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.calendar_month_rounded, color: c.primary),
              DsGaps.hSm,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.installmentsSplit,
                      style: context.dsText.tileTitle.semibold.tint(
                        c.onSurface,
                      ),
                    ),
                    DsGaps.vXxxs,
                    Text(
                      l10n.installmentsSplitSubtitle,
                      style: context.dsText.caption.tint(c.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          DsGaps.vSm,
          if (!quote.eligible)
            Text(
              quote.needsSignIn
                  ? l10n.installmentsSignInToSplit
                  : quote.reason ?? '',
              style: context.dsText.caption.tint(c.onSurfaceVariant),
            )
          else ...[
            Wrap(
              spacing: DsSpacing.xs,
              runSpacing: DsSpacing.xs,
              children: [
                DsChip(
                  label: l10n.installmentsPayInFull,
                  selected: selected == null,
                  onTap: () => onChanged(null),
                ),
                for (final option in quote.options)
                  DsChip(
                    label: l10n.installmentsCountOption(option.count),
                    selected: selected?.count == option.count,
                    onTap: () => onChanged(option),
                  ),
              ],
            ),
            if (selected != null) ...[
              DsGaps.vSm,
              Text(
                l10n.installmentsDownPaymentToday(
                  selected.downPayment.format(),
                ),
                style: context.dsText.body.semibold.tint(c.onSurface),
              ),
              DsGaps.vXxxs,
              Text(
                l10n.installmentsMonthly(selected.monthly.format()),
                style: context.dsText.body.tint(c.primary),
              ),
              DsGaps.vXs,
              Text(
                '${l10n.installmentsShipsAfterDown} '
                '${l10n.installmentsNeedsPrepaid}',
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// «أو قسّطيها: X شهرياً» under a price — only when she would qualify.
class InstallmentTeaser extends ConsumerWidget {
  const InstallmentTeaser({super.key, required this.price});

  final Money price;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quote = ref.watch(installmentQuoteProvider(price)).value;
    final longest = quote?.longest;
    if (quote == null || !quote.eligible || longest == null) {
      return const SizedBox.shrink();
    }
    final c = context.dsColors;
    return Row(
      children: [
        Icon(Icons.calendar_month_rounded, size: 16, color: c.primary),
        DsGaps.hXxs,
        Flexible(
          child: Text(
            context.l10n.installmentsTeaser(longest.monthly.format()),
            style: context.dsText.caption.semibold.tint(c.primary),
          ),
        ),
      ],
    );
  }
}
