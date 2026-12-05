import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/installments/domain/entities/installment.dart';
import 'package:ohara/features/installments/presentation/providers/installments_providers.dart';
import 'package:ohara/features/installments/presentation/widgets/installment_labels.dart';
import 'package:ohara/features/installments/presentation/widgets/installment_plan_card.dart';

/// One plan: the summary card, then the schedule row by row with the down
/// payment first, and a pay button on the next instalment due.
///
/// What an instalment reminder opens, so the button she needs is on the
/// first screen without scrolling.
class InstallmentPlanScreen extends ConsumerWidget {
  const InstallmentPlanScreen({super.key, required this.planId});

  final String planId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(installmentPlanProvider(planId));

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.installmentsTitle),
      body: async.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          message: l10n.installmentsLoadError,
          onRetry: () => ref.invalidate(installmentPlanProvider(planId)),
        ),
        data: (plan) => RefreshIndicator(
          onRefresh: () async =>
              ref.invalidate(installmentPlanProvider(planId)),
          child: ListView(
            padding: const EdgeInsets.all(DsSpacing.lg),
            children: [
              InstallmentPlanCard(plan: plan),
              DsGaps.vLg,
              SurfaceCard(
                padding: const EdgeInsets.symmetric(vertical: DsSpacing.xs),
                child: Column(
                  children: [
                    _Row(
                      title: l10n.installmentDownPayment,
                      subtitle: InstallmentLabels.date(context, plan.createdAt),
                      amount: plan.downPayment.format(),
                      badge: DsBadge(
                        label: plan.status ==
                                InstallmentPlanStatus.awaitingDownPayment
                            ? l10n.installmentPlanAwaiting
                            : l10n.installmentStatusPaid,
                        tone: plan.status ==
                                InstallmentPlanStatus.awaitingDownPayment
                            ? DsBadgeTone.warning
                            : DsBadgeTone.success,
                      ),
                    ),
                    for (final row in plan.installments)
                      _InstallmentRow(
                        row: row,
                        isNext: row.id == plan.nextInstallmentId,
                        canPay: plan.status == InstallmentPlanStatus.active ||
                            plan.status == InstallmentPlanStatus.defaulted,
                      ),
                  ],
                ),
              ),
              DsGaps.vLg,
              SecondaryButton(
                label: l10n.installmentsViewOrder,
                icon: Icons.receipt_long_rounded,
                onPressed: () =>
                    context.push(RoutePaths.orderDetailOf(plan.orderId)),
              ),
              DsGaps.vXl,
            ],
          ),
        ),
      ),
    );
  }
}

class _InstallmentRow extends StatelessWidget {
  const _InstallmentRow({
    required this.row,
    required this.isNext,
    required this.canPay,
  });

  final Installment row;
  final bool isNext;
  final bool canPay;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = context.dsColors;
    final subtitle = row.paidAt != null
        ? l10n.installmentPaidOn(InstallmentLabels.date(context, row.paidAt!))
        : row.dueAt != null
        ? l10n.installmentDueOn(InstallmentLabels.date(context, row.dueAt!))
        : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Row(
          title: l10n.installmentNumber(row.sequence),
          subtitle: subtitle,
          amount: row.amount.format(),
          badge: DsBadge(
            label: InstallmentLabels.status(l10n, row),
            tone: InstallmentLabels.tone(row),
          ),
        ),
        if (row.rejectionReason != null && row.isPayable)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              DsSpacing.md,
              0,
              DsSpacing.md,
              DsSpacing.xs,
            ),
            child: Text(
              l10n.installmentRejected(row.rejectionReason!),
              style: context.dsText.caption.tint(c.error),
            ),
          ),
        if (isNext && canPay && row.isPayable)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              DsSpacing.md,
              DsSpacing.xxs,
              DsSpacing.md,
              DsSpacing.sm,
            ),
            child: PrimaryButton(
              label: l10n.installmentPay,
              icon: Icons.payments_rounded,
              onPressed: () => showInstallmentPaySheet(context, row),
            ),
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.badge,
  });

  final String title;
  final String subtitle;
  final String amount;
  final Widget badge;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.md,
        vertical: DsSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: context.dsText.body.semibold.tint(c.onSurface),
                ),
                if (subtitle.isNotEmpty) ...[
                  DsGaps.vXxxs,
                  Text(
                    subtitle,
                    style: context.dsText.caption.tint(c.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                amount,
                style: context.dsText.body.semibold.tint(c.onSurface),
              ),
              DsGaps.vXxxs,
              badge,
            ],
          ),
        ],
      ),
    );
  }
}

/// The sheet that pays one instalment.
Future<void> showInstallmentPaySheet(BuildContext context, Installment row) {
  return DsBottomSheet.showTitled<void>(
    context,
    title: context.l10n.installmentPayTitle(row.sequence),
    subtitle: row.amount.format(),
    child: _PaySheet(row: row),
  );
}

class _PaySheet extends ConsumerStatefulWidget {
  const _PaySheet({required this.row});

  final Installment row;

  @override
  ConsumerState<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends ConsumerState<_PaySheet> {
  String _method = 'platform_wallet';
  final _reference = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _needsReference => _method != 'platform_wallet';

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = context.l10n;
    final reference = _reference.text.trim();
    if (_needsReference && reference.length < 3) {
      setState(() => _error = l10n.installmentReferenceNeeded);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(installmentActionsProvider)
          .pay(
            widget.row.id,
            method: _method,
            reference: _needsReference ? reference : null,
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      DsSnackbar.show(
        context,
        message: _needsReference
            ? l10n.installmentSubmittedSnack
            : l10n.installmentPaidSnack,
        type: DsSnackbarType.success,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is AppException
            ? error.message
            : l10n.installmentsLoadError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = context.dsColors;
    final methods = <(String, String, IconData)>[
      (
        'platform_wallet',
        l10n.installmentPayFromWallet,
        Icons.account_balance_wallet_rounded,
      ),
      (
        'bank_transfer',
        l10n.installmentPayByTransfer,
        Icons.account_balance_rounded,
      ),
      ('hawala', l10n.installmentPayByHawala, Icons.swap_horiz_rounded),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: DsSpacing.xs,
          runSpacing: DsSpacing.xs,
          children: [
            for (final (wire, label, icon) in methods)
              DsChip(
                label: label,
                icon: icon,
                selected: _method == wire,
                onTap: _busy ? null : () => setState(() => _method = wire),
              ),
          ],
        ),
        if (_needsReference) ...[
          DsGaps.vMd,
          DsInputField(
            controller: _reference,
            label: l10n.installmentReferenceHint,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
        ],
        if (_error != null) ...[
          DsGaps.vSm,
          Text(_error!, style: context.dsText.caption.tint(c.error)),
        ],
        DsGaps.vLg,
        PrimaryButton(
          label: l10n.installmentPay,
          isLoading: _busy,
          onPressed: _busy ? null : _submit,
        ),
      ],
    );
  }
}
