import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/price_watch/data/price_watch_remote_datasource.dart';
import 'package:ohara/features/price_watch/presentation/price_watch_providers.dart';

/// «سجل السعر» on the product page: the line over 30 days, the badge when
/// today is the lowest, and the bell that sets an alert.
///
/// Shows nothing until there is a history to draw — a single point is not a
/// trend, and a card that says "no data" is noise on a product page.
class PriceHistoryCard extends ConsumerWidget {
  const PriceHistoryCard({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(priceHistoryProvider(productId)).value;
    if (history == null || history.current == null) {
      return const SizedBox.shrink();
    }
    final c = context.dsColors;
    final l10n = context.l10n;
    final alert = ref
        .watch(priceAlertsProvider)
        .value
        ?.where((row) => row.productId == productId)
        .firstOrNull;

    // The gap above is part of the card, so an absent card leaves none.
    return Padding(
      padding: const EdgeInsets.only(top: DsSpacing.md),
      child: SurfaceCard(
        padding: const EdgeInsets.all(DsSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.show_chart_rounded, color: c.primary),
                DsGaps.hSm,
                Expanded(
                  child: Text(
                    l10n.priceHistoryTitle,
                    style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                  ),
                ),
                if (history.isLowest)
                  DsBadge(
                    label: l10n.priceHistoryLowest,
                    tone: DsBadgeTone.success,
                    icon: Icons.trending_down_rounded,
                  ),
              ],
            ),
            if (history.hasChart) ...[
              DsGaps.vSm,
              SizedBox(
                height: 72,
                child: Semantics(
                  label: l10n.priceHistoryRange(
                    history.lowest?.format() ?? '',
                    history.highest?.format() ?? '',
                  ),
                  child: CustomPaint(
                    painter: _Sparkline(
                      values: [
                        for (final point in history.points)
                          point.low.approximateValue,
                      ],
                      color: c.primary,
                      fill: c.primary.withValues(alpha: 0.12),
                    ),
                  ),
                ),
              ),
              DsGaps.vXs,
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.priceHistoryLow(history.lowest?.format() ?? ''),
                      style: context.dsText.caption.tint(c.onSurfaceVariant),
                    ),
                  ),
                  Text(
                    l10n.priceHistoryHigh(history.highest?.format() ?? ''),
                    style: context.dsText.caption.tint(c.onSurfaceVariant),
                  ),
                ],
              ),
            ],
            DsGaps.vSm,
            alert != null && !alert.triggered
                ? SecondaryButton(
                    label: l10n.priceAlertActive(alert.target.format()),
                    icon: Icons.notifications_active_rounded,
                    size: DsButtonSize.sm,
                    onPressed: () => showPriceAlertSheet(
                      context,
                      productId: productId,
                      history: history,
                      existing: alert,
                    ),
                  )
                : GhostButton(
                    label: l10n.priceAlertSet,
                    icon: Icons.notifications_none_rounded,
                    size: DsButtonSize.sm,
                    onPressed: () => showPriceAlertSheet(
                      context,
                      productId: productId,
                      history: history,
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

/// The line itself: a smoothed path of daily lows with a soft fill beneath.
class _Sparkline extends CustomPainter {
  _Sparkline({required this.values, required this.color, required this.fill});

  final List<double> values;
  final Color color;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final low = values.reduce((a, b) => a < b ? a : b);
    final high = values.reduce((a, b) => a > b ? a : b);
    final span = (high - low).abs() < 1e-9 ? 1.0 : high - low;
    Offset at(int index) => Offset(
      size.width * index / (values.length - 1),
      // A little headroom so the line never touches the edges.
      size.height * 0.1 +
          size.height * 0.8 * (1 - (values[index] - low) / span),
    );

    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var index = 1; index < values.length; index++) {
      line.lineTo(at(index).dx, at(index).dy);
    }
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas
      ..drawPath(area, Paint()..color = fill)
      ..drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(at(values.length - 1), 3.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Sparkline old) =>
      old.values != values || old.color != color;
}

/// «نبّهيني إذا نزل السعر» — pick a suggested price or type one.
Future<void> showPriceAlertSheet(
  BuildContext context, {
  required String productId,
  required PriceHistory history,
  PriceAlert? existing,
}) {
  return DsBottomSheet.showTitled<void>(
    context,
    title: context.l10n.priceAlertSet,
    subtitle: history.current == null
        ? null
        : context.l10n.priceAlertCurrent(history.current!.format()),
    child: _AlertSheet(
      productId: productId,
      history: history,
      existing: existing,
    ),
  );
}

class _AlertSheet extends ConsumerStatefulWidget {
  const _AlertSheet({
    required this.productId,
    required this.history,
    this.existing,
  });

  final String productId;
  final PriceHistory history;
  final PriceAlert? existing;

  @override
  ConsumerState<_AlertSheet> createState() => _AlertSheetState();
}

class _AlertSheetState extends ConsumerState<_AlertSheet> {
  final _custom = TextEditingController();
  Money? _picked;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _picked = widget.history.suggestedTargets.firstOrNull;
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  Money? get _target {
    final typed = int.tryParse(_custom.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (typed != null && typed > 0) {
      return Money(raw: '$typed', currency: Currency.syp);
    }
    return _picked;
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    if (!ref.read(authNotifierProvider).isAuthenticated) {
      DsSnackbar.error(context, l10n.priceAlertSignIn);
      return;
    }
    final target = _target;
    final current = widget.history.current;
    if (target == null ||
        (current != null &&
            target.approximateValue >= current.approximateValue)) {
      DsSnackbar.error(context, l10n.priceAlertBelowCurrent);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(priceWatchActionsProvider).set(widget.productId, target);
      if (!mounted) return;
      Navigator.of(context).pop();
      DsSnackbar.success(context, l10n.priceAlertSaved(target.format()));
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        DsSnackbar.error(context, l10n.priceAlertFailed);
      }
    }
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    try {
      await ref.read(priceWatchActionsProvider).remove(widget.productId);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: DsSpacing.xs,
          runSpacing: DsSpacing.xs,
          children: [
            for (final target in widget.history.suggestedTargets)
              DsChip(
                label: target.format(),
                selected: _custom.text.isEmpty && _picked == target,
                onTap: () => setState(() {
                  _picked = target;
                  _custom.clear();
                }),
              ),
          ],
        ),
        DsGaps.vMd,
        DsInputField(
          controller: _custom,
          label: l10n.priceAlertCustom,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
        ),
        DsGaps.vLg,
        PrimaryButton(
          label: l10n.priceAlertSave,
          icon: Icons.notifications_active_rounded,
          isLoading: _busy,
          onPressed: _busy ? null : _save,
        ),
        if (widget.existing != null) ...[
          DsGaps.vSm,
          GhostButton(
            label: l10n.priceAlertRemove,
            onPressed: _busy ? null : _remove,
          ),
        ],
      ],
    );
  }
}
