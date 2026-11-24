import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/core/utils/arabic_numerals.dart';
import 'package:ohara/features/admin_finance/domain/entities/carrier_payable.dart';
import 'package:ohara/features/admin_finance/presentation/providers/admin_finance_provider.dart';

/// Delivery fees the platform owes each carrier, and the way to pay them.
///
/// The fees accrue parcel by parcel as deliveries settle, and until this
/// section existed nothing in the console could discharge them: the debt grew
/// for ever. Each carrier is shown with both sides of the relationship — what
/// we owe it, and the cash-on-delivery money it is holding for us — because a
/// carrier is usually paid by keeping part of that cash rather than by a
/// transfer, and the person paying needs both figures to choose.
class CarrierPayablesSection extends ConsumerWidget {
  const CarrierPayablesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.console;
    final l10n = context.l10n;
    final payables = ref.watch(carrierPayablesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: DsSpacing.md),
          child: Text(
            l10n.financeCarrierPayables,
            style: context.dsText.cardTitle.bold.tint(palette.ink),
          ),
        ),
        switch (payables) {
          AsyncData(:final value) when value.isEmpty => _Note(
            text: l10n.financeCarrierPayablesEmpty,
          ),
          AsyncData(:final value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final payable in value) _PayableTile(payable: payable),
            ],
          ),
          AsyncError() => _Note(text: l10n.financeCarrierPayablesError),
          _ => const Padding(
            padding: EdgeInsets.all(DsSpacing.md),
            child: DsLoadingIndicator.inline(),
          ),
        },
      ],
    );
  }
}

class _PayableTile extends ConsumerStatefulWidget {
  const _PayableTile({required this.payable});

  final CarrierPayable payable;

  @override
  ConsumerState<_PayableTile> createState() => _PayableTileState();
}

class _PayableTileState extends ConsumerState<_PayableTile> {
  bool _busy = false;

  Future<void> _pay() async {
    final l10n = context.l10n;
    final request = await showDialog<_PayRequest>(
      context: context,
      builder: (context) => _PayCarrierDialog(payable: widget.payable),
    );
    if (request == null || !mounted) return;

    setState(() => _busy = true);
    final result = await ref
        .read(adminFinanceRepositoryProvider)
        .payCarrier(
          courierId: widget.payable.courierId,
          amount: request.amount,
          method: request.method,
          reference: request.reference,
          note: request.note,
        );
    if (!mounted) return;
    setState(() => _busy = false);

    switch (result) {
      case Success():
        DsSnackbar.success(context, l10n.financeCarrierPaid);
        ref.invalidate(carrierPayablesProvider);
        // Paying moves cash or nets it against cash in transit; the positions
        // and the courier-cash list above both change.
        await ref.read(adminFinanceNotifierProvider.notifier).refresh();
      case Error(:final failure):
        DsSnackbar.error(context, failure.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.console;
    final l10n = context.l10n;
    final payable = widget.payable;
    final net = payable.netPosition;

    return Container(
      margin: const EdgeInsets.only(bottom: DsSpacing.sm),
      padding: const EdgeInsets.all(DsSpacing.md),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(DsRadius.lg),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.local_shipping_outlined, color: palette.primary),
              const SizedBox(width: DsSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      payable.name ?? '—',
                      style: context.dsText.body.bold.tint(palette.ink),
                    ),
                    if (payable.phone != null)
                      Text(
                        payable.phone!,
                        textDirection: TextDirection.ltr,
                        style: context.dsText.caption.tint(palette.muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: DsSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _Figure(
                  label: l10n.financeCarrierFeesOwed,
                  amount: payable.feesOwed,
                  emphasise: true,
                ),
              ),
              Expanded(
                child: _Figure(
                  label: l10n.financeCarrierCashHeld,
                  amount: payable.cashHeld,
                ),
              ),
            ],
          ),
          if (!net.isZero) ...[
            const SizedBox(height: DsSpacing.xs),
            Text(
              net.isNegative
                  ? l10n.financeCarrierWeOwe(net.absolute.format())
                  : l10n.financeCarrierOwesUs(net.format()),
              style: context.dsText.caption.tint(
                net.isNegative ? palette.cautionInk : palette.muted,
              ),
            ),
          ],
          const SizedBox(height: DsSpacing.sm),
          PrimaryButton(
            label: l10n.financeCarrierPay,
            icon: Icons.payments_outlined,
            size: DsButtonSize.md,
            isLoading: _busy,
            onPressed: _busy ? null : _pay,
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.amount,
    this.emphasise = false,
  });

  final String label;
  final Money amount;
  final bool emphasise;

  @override
  Widget build(BuildContext context) {
    final palette = context.console;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.dsText.caption.tint(palette.muted)),
        const SizedBox(height: DsSpacing.xxs),
        Text(
          amount.format(),
          style:
              (emphasise
                      ? context.dsText.price.tabular
                      : context.dsText.body.tabular)
                  .tint(palette.ink),
        ),
      ],
    );
  }
}

/// What the dialog hands back when the operator confirms.
class _PayRequest {
  const _PayRequest({
    required this.amount,
    required this.method,
    required this.reference,
    this.note,
  });

  final Money amount;
  final CarrierPaymentMethod method;
  final String reference;
  final String? note;
}

class _PayCarrierDialog extends StatefulWidget {
  const _PayCarrierDialog({required this.payable});

  final CarrierPayable payable;

  @override
  State<_PayCarrierDialog> createState() => _PayCarrierDialogState();
}

class _PayCarrierDialogState extends State<_PayCarrierDialog> {
  late final TextEditingController _amount;
  final _reference = TextEditingController();
  final _note = TextEditingController();
  CarrierPaymentMethod _method = CarrierPaymentMethod.cash;
  String? _amountError;
  String? _referenceError;

  @override
  void initState() {
    super.initState();
    // The whole bill by default — the common case is paying it off.
    _amount = TextEditingController(text: _plain(widget.payable.feesOwed.raw));
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _note.dispose();
    super.dispose();
  }

  /// The most this method may move: never more than is owed, and an offset
  /// never more than the cash the carrier actually holds. The server enforces
  /// both; checking here only spares the operator a round trip.
  Money get _ceiling {
    final owed = widget.payable.feesOwed;
    if (_method == CarrierPaymentMethod.cash) return owed;
    final held = widget.payable.cashHeld;
    return held.approximateValue < owed.approximateValue ? held : owed;
  }

  /// Switching to an offset lowers the ceiling to the cash the carrier holds;
  /// an amount above it is brought down rather than left to fail on submit.
  void _selectMethod(CarrierPaymentMethod method) {
    setState(() {
      _method = method;
      _amountError = null;
      final raw = _normalise(_amount.text);
      final value = double.tryParse(raw);
      if (value != null && value > _ceiling.approximateValue) {
        _amount.text = _plain(_ceiling.raw);
      }
    });
  }

  void _submit() {
    final l10n = context.l10n;
    final raw = _normalise(_amount.text);
    final valid = RegExp(r'^\d+(\.\d{1,4})?$').hasMatch(raw);
    final value = valid ? double.parse(raw) : 0.0;
    final reference = _reference.text.trim();
    final ceiling = _ceiling;

    setState(() {
      _amountError = !valid || value <= 0
          ? l10n.financeCarrierPayInvalidAmount
          : value > ceiling.approximateValue
          ? l10n.financeCarrierPayTooMuch(ceiling.format())
          : null;
      _referenceError = reference.isEmpty
          ? l10n.financeCarrierPayNeedsReference
          : null;
    });
    if (_amountError != null || _referenceError != null) return;

    final note = _note.text.trim();
    Navigator.of(context).pop(
      _PayRequest(
        amount: Money(raw: raw, currency: widget.payable.feesOwed.currency),
        method: _method,
        reference: reference,
        note: note.isEmpty ? null : note,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.console;
    final l10n = context.l10n;
    final payable = widget.payable;

    return AlertDialog(
      title: Text(l10n.financeCarrierPayTitle(payable.name ?? '—')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _Figure(
                    label: l10n.financeCarrierFeesOwed,
                    amount: payable.feesOwed,
                    emphasise: true,
                  ),
                ),
                Expanded(
                  child: _Figure(
                    label: l10n.financeCarrierCashHeld,
                    amount: payable.cashHeld,
                  ),
                ),
              ],
            ),
            const SizedBox(height: DsSpacing.md),
            Wrap(
              spacing: DsSpacing.xs,
              runSpacing: DsSpacing.xs,
              children: [
                DsChip(
                  label: l10n.financeCarrierPayMethodCash,
                  icon: Icons.account_balance_outlined,
                  selected: _method == CarrierPaymentMethod.cash,
                  onTap: () => _selectMethod(CarrierPaymentMethod.cash),
                ),
                DsChip(
                  label: l10n.financeCarrierPayMethodOffset,
                  icon: Icons.swap_horiz_rounded,
                  selected: _method == CarrierPaymentMethod.offset,
                  enabled: payable.canOffset,
                  onTap: payable.canOffset
                      ? () => _selectMethod(CarrierPaymentMethod.offset)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: DsSpacing.xs),
            Text(
              _method == CarrierPaymentMethod.cash
                  ? l10n.financeCarrierPayCashHint
                  : l10n.financeCarrierPayOffsetHint,
              style: context.dsText.caption.tint(palette.muted),
            ),
            const SizedBox(height: DsSpacing.md),
            DsInputField(
              controller: _amount,
              label: l10n.financeCarrierPayAmount,
              errorText: _amountError,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,٫]')),
              ],
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: DsSpacing.sm),
            DsInputField(
              controller: _reference,
              label: l10n.financeCarrierPayReference,
              errorText: _referenceError,
              maxLength: 120,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: DsSpacing.sm),
            DsInputField(
              controller: _note,
              label: l10n.financeCarrierPayNote,
              maxLength: 500,
              maxLines: 2,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(l10n.financeCarrierPaySubmit),
        ),
      ],
    );
  }
}

/// `30000.0000` → `30000`, `12.5000` → `12.5`: the server's four places are
/// noise in a field she is about to read and maybe edit.
String _plain(String raw) {
  if (!raw.contains('.')) return raw;
  final trimmed = raw.replaceFirst(RegExp(r'0+$'), '');
  return trimmed.endsWith('.')
      ? trimmed.substring(0, trimmed.length - 1)
      : trimmed;
}

/// Accepts what an Arabic keyboard types — Arabic-Indic digits, the Arabic
/// decimal separator, thousands commas — and returns a plain decimal.
String _normalise(String input) => toWesternDigits(
  input.trim(),
).replaceAll('٫', '.').replaceAll(RegExp(r'[,\s]'), '');

class _Note extends StatelessWidget {
  const _Note({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.console;
    return Container(
      padding: const EdgeInsets.all(DsSpacing.md),
      decoration: BoxDecoration(
        color: palette.surfaceAlt,
        borderRadius: BorderRadius.circular(DsRadius.lg),
      ),
      child: Text(text, style: context.dsText.bodySmall.tint(palette.muted)),
    );
  }
}
