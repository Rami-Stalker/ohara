import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/installments/domain/entities/installment.dart';
import 'package:ohara/features/installments/presentation/widgets/installment_labels.dart';

/// One plan, on «أقساطي»: what is left, how far along, and the next date —
/// the three things she opens the page to learn.
class InstallmentPlanCard extends StatelessWidget {
  const InstallmentPlanCard({super.key, required this.plan, this.onTap});

  final InstallmentPlan plan;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final open = plan.status.isOpen;

    return SurfaceCard(
      onTap: onTap,
      semanticLabel: l10n.installmentsOrder(plan.orderNumber ?? ''),
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.calendar_month_rounded, color: c.primary),
              DsGaps.hSm,
              Expanded(
                child: Text(
                  l10n.installmentsOrder(plan.orderNumber ?? ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                ),
              ),
              DsBadge(
                label: InstallmentLabels.planStatus(l10n, plan.status),
                tone: InstallmentLabels.planTone(plan),
              ),
            ],
          ),
          DsGaps.vSm,
          Row(
            children: [
              Expanded(
                child: _Figure(
                  label: l10n.installmentsOutstanding,
                  value: plan.outstanding.format(),
                  emphasised: open,
                ),
              ),
              Expanded(
                child: _Figure(
                  label: l10n.installmentsOrderTotal,
                  value: plan.total.format(),
                ),
              ),
            ],
          ),
          DsGaps.vSm,
          DsMeter(
            value: plan.progress,
            color: plan.status == InstallmentPlanStatus.completed
                ? c.success
                : c.primary,
            semanticLabel: l10n.installmentsProgress(
              plan.paidCount,
              plan.installmentCount,
            ),
          ),
          DsGaps.vXs,
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.hasOverdue
                      ? l10n.installmentsHasOverdue
                      : plan.nextDueAt != null
                      ? l10n.installmentsNextDue(
                          InstallmentLabels.date(context, plan.nextDueAt!),
                        )
                      : '',
                  style: context.dsText.caption.tint(
                    plan.hasOverdue ? c.error : c.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                l10n.installmentsProgress(
                  plan.paidCount,
                  plan.installmentCount,
                ),
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.value,
    this.emphasised = false,
  });

  final String label;
  final String value;
  final bool emphasised;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.dsText.caption.tint(c.onSurfaceVariant)),
        DsGaps.vXxxs,
        Text(
          value,
          style: (emphasised
                  ? context.dsText.cardTitle.bold
                  : context.dsText.body.semibold)
              .tint(c.onSurface),
        ),
      ],
    );
  }
}
