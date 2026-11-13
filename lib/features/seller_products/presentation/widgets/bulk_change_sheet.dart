import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/core/utils/arabic_numerals.dart';
import 'package:ohara/features/seller_products/domain/entities/bulk_update.dart';
import 'package:ohara/features/seller_products/domain/entities/managed_product.dart';

/// Asks for one change to apply across [count] listings: a price change in
/// percent, a stock change in pieces, or both. Pops a valid [BulkChange], or
/// nothing when she backs out.
///
/// [sample] is one of the picked listings, so she sees what the percent does
/// to a real price before she applies it everywhere.
class BulkChangeSheet extends StatefulWidget {
  const BulkChangeSheet({super.key, required this.count, this.sample});

  final int count;
  final ManagedProduct? sample;

  static Future<BulkChange?> show(
    BuildContext context, {
    required int count,
    ManagedProduct? sample,
  }) => DsBottomSheet.show<BulkChange>(
    context,
    builder: (_) => BulkChangeSheet(count: count, sample: sample),
  );

  @override
  State<BulkChangeSheet> createState() => _BulkChangeSheetState();
}

class _BulkChangeSheetState extends State<BulkChangeSheet> {
  static const _quickPercents = [-10.0, -5.0, 5.0, 10.0, 20.0];

  final _percent = TextEditingController();
  final _stock = TextEditingController();

  @override
  void dispose() {
    _percent.dispose();
    _stock.dispose();
    super.dispose();
  }

  /// Arabic-Indic digits, the Arabic decimal comma and a typographic minus
  /// are all things a phone keyboard hands over; read them as she meant them.
  static String _normalise(String raw) => toWesternDigits(
    raw.trim(),
  ).replaceAll('٫', '.').replaceAll(',', '.').replaceAll('−', '-');

  double? get _percentValue {
    final text = _normalise(_percent.text);
    if (text.isEmpty) return 0;
    final value = double.tryParse(text);
    if (value == null || !value.isFinite) return null;
    // Two decimals at most, as the server takes it.
    return (value * 100).roundToDouble() / 100;
  }

  int? get _stockValue {
    final text = _normalise(_stock.text);
    if (text.isEmpty) return 0;
    return int.tryParse(text);
  }

  BulkChange? get _change {
    final percent = _percentValue;
    final stock = _stockValue;
    if (percent == null || stock == null) return null;
    return BulkChange(pricePercent: percent, stockDelta: stock);
  }

  String? _percentError(BuildContext context) {
    final value = _percentValue;
    if (value == null) return context.l10n.sellerBulkPercentInvalid;
    if (value < BulkChange.minPercent || value > BulkChange.maxPercent) {
      return context.l10n.sellerBulkPercentRange;
    }
    return null;
  }

  String? _stockError(BuildContext context) {
    final value = _stockValue;
    if (value == null || value.abs() > BulkChange.maxStockDelta) {
      return context.l10n.sellerBulkStockInvalid;
    }
    return null;
  }

  /// What the percent does to the sample's price, rounded as the server
  /// rounds it: whole lira, or cents for a dollar price.
  Money? _preview(double percent) {
    final sample = widget.sample;
    if (sample == null || percent == 0) return null;
    final next = sample.price.approximateValue * (100 + percent) / 100;
    final raw = sample.currency == Currency.syp
        ? next.round().toString()
        : next.toStringAsFixed(2);
    return Money(raw: raw, currency: sample.currency);
  }

  void _pick(double percent) {
    final text = percent == percent.roundToDouble()
        ? percent.toInt().toString()
        : percent.toString();
    setState(() => _percent.text = text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.atelier;
    final change = _change;
    final percent = _percentValue ?? 0;
    final preview = _preview(percent);

    return DsSheetScaffold(
      title: l10n.sellerBulkTitle(widget.count),
      subtitle: l10n.sellerBulkBlurb,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.sellerBulkPrice,
            style: context.dsText.labelStrong.tint(palette.ink),
          ),
          DsGaps.vSm,
          Wrap(
            spacing: DsSpacing.xs,
            runSpacing: DsSpacing.xs,
            children: [
              for (final quick in _quickPercents)
                DsChip(
                  // Isolated so the sign stays in front of the number.
                  label: '\u2066${quick > 0 ? '+' : ''}${quick.toInt()}%\u2069',
                  selected: percent == quick,
                  onTap: () => _pick(quick),
                ),
            ],
          ),
          DsGaps.vSm,
          DsInputField(
            controller: _percent,
            label: l10n.sellerBulkPercentLabel,
            hint: l10n.sellerBulkPercentHint,
            keyboardType: const TextInputType.numberWithOptions(
              signed: true,
              decimal: true,
            ),
            errorText: _percentError(context),
            onChanged: (_) => setState(() {}),
          ),
          if (preview != null && widget.sample != null) ...[
            DsGaps.vXs,
            Text(
              l10n.sellerBulkPreview(
                widget.sample!.title,
                widget.sample!.price.format(),
                preview.format(),
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.dsText.caption.tint(palette.muted),
            ),
          ],
          DsGaps.vLg,
          Text(
            l10n.sellerBulkStock,
            style: context.dsText.labelStrong.tint(palette.ink),
          ),
          DsGaps.vSm,
          DsInputField(
            controller: _stock,
            label: l10n.sellerBulkStockLabel,
            hint: l10n.sellerBulkStockHint,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            errorText: _stockError(context),
            onChanged: (_) => setState(() {}),
          ),
          DsGaps.vLg,
          DsButton(
            label: l10n.sellerBulkApply,
            icon: Icons.done_all_rounded,
            onPressed: change != null && change.isValid
                ? () => Navigator.of(context).pop(change)
                : null,
          ),
        ],
      ),
    );
  }
}
