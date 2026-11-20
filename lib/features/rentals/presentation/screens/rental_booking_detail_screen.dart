import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/chat/domain/entities/chat_start_request.dart';
import 'package:ohara/features/chat/presentation/widgets/message_seller_button.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_widgets.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// One rental, from either side of the counter.
///
/// Which side is looking is answered by the payload, not by a role check: the
/// shop's copy carries a `customer` block and hers does not. The buttons are
/// the server's booleans (`can_cancel`, `can_reschedule`, `can_review`) for
/// her, and the status's legal next step for the shop — so the screen never
/// offers a move the API would refuse.
class RentalBookingDetailScreen extends ConsumerWidget {
  const RentalBookingDetailScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(rentalBookingProvider(bookingId));
    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(
        title: async.value?.reference ?? l10n.rentalBookingTitle,
      ),
      body: async.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          message: l10n.rentalBookingLoadError,
          onRetry: () => ref.invalidate(rentalBookingProvider(bookingId)),
        ),
        data: (booking) => RefreshIndicator(
          onRefresh: () async =>
              ref.invalidate(rentalBookingProvider(bookingId)),
          child: _Body(booking: booking),
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.booking});

  final RentalBooking booking;

  bool get _isShop => booking.customer != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(DsSpacing.lg),
      children: [
        SurfaceCard(
          padding: const EdgeInsets.all(DsSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  DsBadge(
                    label: booking.isOverdue
                        ? l10n.rentalOverdue
                        : RentalLabels.status(l10n, booking.status),
                    tone: RentalLabels.tone(booking),
                  ),
                  const Spacer(),
                  Text(
                    booking.reference,
                    style: context.dsText.caption.semibold.tint(
                      c.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              DsGaps.vSm,
              Text(
                _isShop ? _shopHint(l10n) : RentalLabels.hint(l10n, booking),
                style: context.dsText.body.tint(c.onSurface),
              ),
            ],
          ),
        ),
        DsGaps.vMd,
        _Timeline(booking: booking),
        DsGaps.vMd,
        RentalBookingCard(
          booking: booking,
          onTap: () =>
              unawaited(context.push(RoutePaths.rentalItemOf(booking.itemId))),
        ),
        DsGaps.vMd,
        _Money(booking: booking),
        if (booking.fulfilment == RentalFulfilment.delivery &&
            booking.addressLine != null) ...[
          DsGaps.vMd,
          _Line(
            icon: Icons.local_shipping_outlined,
            text: l10n.rentalDeliverTo(booking.addressLine!),
          ),
        ],
        if (booking.customerNote != null) ...[
          DsGaps.vSm,
          _Line(
            icon: Icons.chat_bubble_outline_rounded,
            text: l10n.rentalHerNote(booking.customerNote!),
          ),
        ],
        if (booking.shopNote != null) ...[
          DsGaps.vSm,
          _Line(
            icon: Icons.storefront_outlined,
            text: l10n.rentalShopNote(booking.shopNote!),
          ),
        ],
        if (booking.cancellationReason != null) ...[
          DsGaps.vSm,
          _Line(
            icon: Icons.info_outline_rounded,
            text: booking.cancellationReason!,
          ),
        ],
        if (booking.cancelledLate) ...[
          DsGaps.vSm,
          _Line(icon: Icons.schedule_rounded, text: l10n.rentalCancelledLate),
        ],
        DsGaps.vLg,
        if (_isShop)
          _ShopActions(booking: booking)
        else
          _HerActions(booking: booking),
        DsGaps.vMd,
        if (_isShop && booking.customer != null)
          MessageSellerButton(
            label: l10n.rentalMessageCustomer,
            variant: DsButtonVariant.tonal,
            request: ChatStartRequest.peer(peerId: booking.customer!.id),
          )
        else if (!_isShop && booking.shop?.owner != null)
          MessageSellerButton(
            label: l10n.rentalMessageShop,
            variant: DsButtonVariant.tonal,
            request: ChatStartRequest.peer(peerId: booking.shop!.owner!.id),
          ),
        if (booking.review != null) ...[
          DsGaps.vLg,
          Text(
            l10n.rentalYourReview,
            style: context.dsText.cardTitle.tint(c.onSurface),
          ),
          DsGaps.vSm,
          Text(
            '${'★' * booking.review!.rating}  ${booking.review!.body ?? ''}',
          ),
        ],
      ],
    );
  }

  String _shopHint(AppLocalizations l10n) {
    if (booking.isOverdue) return l10n.rentalShopHintOverdue;
    return switch (booking.status) {
      RentalBookingStatus.requested => l10n.rentalShopHintRequested,
      RentalBookingStatus.confirmed => l10n.rentalShopHintConfirmed,
      RentalBookingStatus.pickedUp => l10n.rentalShopHintPickedUp,
      RentalBookingStatus.returned => l10n.rentalShopHintReturned,
      _ => RentalLabels.hint(l10n, booking),
    };
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: c.primary),
        const SizedBox(width: DsSpacing.sm),
        Expanded(
          child: Text(text, style: context.dsText.body.tint(c.onSurface)),
        ),
      ],
    );
  }
}

/// Requested → confirmed → collected → returned → closed, with today's step lit.
class _Timeline extends StatelessWidget {
  const _Timeline({required this.booking});

  final RentalBooking booking;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    if (booking.status == RentalBookingStatus.cancelled ||
        booking.status == RentalBookingStatus.declined ||
        booking.status == RentalBookingStatus.noShow) {
      return const SizedBox.shrink();
    }
    const steps = [
      RentalBookingStatus.requested,
      RentalBookingStatus.confirmed,
      RentalBookingStatus.pickedUp,
      RentalBookingStatus.returned,
      RentalBookingStatus.completed,
    ];
    final reached = steps.indexOf(booking.status);
    return Row(
      children: [
        for (var i = 0; i < steps.length; i += 1) ...[
          Expanded(
            child: Column(
              children: [
                Icon(
                  i <= reached
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: i <= reached
                      ? c.primary
                      : c.onSurfaceVariant.withValues(alpha: 0.5),
                ),
                DsGaps.vXxxs,
                Text(
                  RentalLabels.status(l10n, steps[i]),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: context.dsText.micro.tint(
                    i <= reached ? c.onSurface : c.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Money extends StatelessWidget {
  const _Money({required this.booking});

  final RentalBooking booking;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    Widget row(
      String label,
      String value, {
      bool strong = false,
      Color? color,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: DsSpacing.xxs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style:
                  (strong ? context.dsText.body.semibold : context.dsText.body)
                      .tint(strong ? c.onSurface : c.onSurfaceVariant),
            ),
          ),
          Text(
            value,
            style: context.dsText.body.semibold.tint(color ?? c.onSurface),
          ),
        ],
      ),
    );
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row(
            l10n.rentalDaysCount(booking.rentalDays),
            booking.rentalPrice.format(),
          ),
          if (!booking.deliveryFee.isZero)
            row(l10n.rentalDeliveryFee, booking.deliveryFee.format()),
          row(l10n.rentalTotalAtCounter, booking.total.format(), strong: true),
          if (!booking.deposit.isZero)
            row(l10n.rentalDepositHeld, booking.deposit.format()),
          if (booking.lateDays > 0)
            row(
              l10n.rentalLateDays(booking.lateDays),
              booking.lateFee.format(),
              color: c.error,
            ),
          if (!booking.depositDeduction.isZero)
            row(
              l10n.rentalDeduction,
              booking.depositDeduction.format(),
              color: c.error,
            ),
          if (booking.deductionReason != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                booking.deductionReason!,
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
            ),
          if (booking.depositRefund != null)
            row(
              l10n.rentalDepositReturned,
              booking.depositRefund!.format(),
              strong: true,
              color: c.success,
            ),
          DsGaps.vXs,
          Text(
            l10n.rentalPaidAtCounterNote,
            style: context.dsText.micro.tint(c.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _HerActions extends ConsumerWidget {
  const _HerActions({required this.booking});

  final RentalBooking booking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (booking.canReview)
          DsButton(
            label: l10n.rentalRateIt,
            icon: Icons.star_outline_rounded,
            onPressed: () => unawaited(_review(context, ref)),
          ),
        if (booking.canReschedule) ...[
          DsGaps.vSm,
          DsButton(
            label: l10n.rentalChangeDates,
            icon: Icons.edit_calendar_rounded,
            variant: DsButtonVariant.tonal,
            onPressed: () =>
                unawaited(showRescheduleSheet(context, ref, booking)),
          ),
        ],
        if (booking.canCancel) ...[
          DsGaps.vSm,
          DsButton(
            label: l10n.rentalCancel,
            icon: Icons.close_rounded,
            variant: DsButtonVariant.ghost,
            onPressed: () => unawaited(_cancel(context, ref)),
          ),
        ],
      ],
    );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final reason = await DsDialog.prompt(
      context,
      title: l10n.rentalCancelTitle,
      message: booking.shop == null
          ? null
          : l10n.rentalCancelNotice(booking.shop!.cancellationHours),
      hintText: l10n.rentalCancelReasonHint,
      confirmLabel: l10n.rentalCancel,
      required: false,
      maxLength: 300,
    );
    if (reason == null || !context.mounted) return;
    await runAction(
      context,
      () => ref.read(rentalActionsProvider).cancel(booking.id, reason: reason),
    );
  }

  Future<void> _review(BuildContext context, WidgetRef ref) async {
    final result =
        await DsBottomSheet.show<({int rating, String? fit, String body})>(
          context,
          builder: (_) => const _ReviewSheet(),
        );
    if (result == null || !context.mounted) return;
    await runAction(
      context,
      () => ref
          .read(rentalActionsProvider)
          .review(
            booking.id,
            rating: result.rating,
            fit: result.fit,
            body: result.body,
          ),
      success: context.l10n.rentalReviewThanks,
    );
  }
}

/// The shop's next legal move, one primary button at a time, with the rare
/// alternatives (decline, no-show) beside it.
class _ShopActions extends ConsumerWidget {
  const _ShopActions({required this.booking});

  final RentalBooking booking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final actions = ref.read(rentalActionsProvider);
    final buttons = <Widget>[];
    switch (booking.status) {
      case RentalBookingStatus.requested:
        buttons
          ..add(
            DsButton(
              label: l10n.rentalConfirm,
              icon: Icons.check_rounded,
              onPressed: () => unawaited(
                runAction(context, () => actions.confirm(booking.id)),
              ),
            ),
          )
          ..add(
            DsButton(
              label: l10n.rentalDecline,
              variant: DsButtonVariant.ghost,
              onPressed: () => unawaited(_decline(context, ref)),
            ),
          );
      case RentalBookingStatus.confirmed:
        buttons
          ..add(
            DsButton(
              label: l10n.rentalMarkPickedUp,
              icon: Icons.shopping_bag_outlined,
              onPressed: () => unawaited(
                runAction(context, () => actions.pickedUp(booking.id)),
              ),
            ),
          )
          ..add(
            DsButton(
              label: l10n.rentalChangeDates,
              variant: DsButtonVariant.tonal,
              onPressed: () =>
                  unawaited(showRescheduleSheet(context, ref, booking)),
            ),
          )
          ..add(
            DsButton(
              label: l10n.rentalMarkNoShow,
              variant: DsButtonVariant.ghost,
              onPressed: () => unawaited(
                runAction(context, () => actions.noShow(booking.id)),
              ),
            ),
          )
          ..add(
            DsButton(
              label: l10n.rentalCancel,
              variant: DsButtonVariant.ghost,
              onPressed: () => unawaited(
                runAction(context, () => actions.cancel(booking.id)),
              ),
            ),
          );
      case RentalBookingStatus.pickedUp:
        buttons.add(
          DsButton(
            label: l10n.rentalMarkReturned,
            icon: Icons.assignment_return_outlined,
            onPressed: () => unawaited(
              runAction(context, () => actions.returned(booking.id)),
            ),
          ),
        );
      case RentalBookingStatus.returned:
        buttons.add(
          DsButton(
            label: l10n.rentalCloseAndSettle,
            icon: Icons.verified_outlined,
            onPressed: () => unawaited(_complete(context, ref)),
          ),
        );
      default:
        break;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final button in buttons) ...[button, DsGaps.vSm],
      ],
    );
  }

  Future<void> _decline(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final reason = await DsDialog.prompt(
      context,
      title: l10n.rentalDeclineTitle,
      hintText: l10n.rentalDeclineHint,
      confirmLabel: l10n.rentalDecline,
      maxLength: 300,
    );
    if (reason == null || reason.trim().length < 2 || !context.mounted) return;
    await runAction(
      context,
      () => ref.read(rentalActionsProvider).decline(booking.id, reason.trim()),
    );
  }

  Future<void> _complete(BuildContext context, WidgetRef ref) async {
    final result =
        await DsBottomSheet.show<({num deduction, String? reason, bool waive})>(
          context,
          builder: (_) => _SettleSheet(booking: booking),
        );
    if (result == null || !context.mounted) return;
    await runAction(
      context,
      () => ref
          .read(rentalActionsProvider)
          .complete(
            booking.id,
            deduction: result.deduction,
            reason: result.reason,
            waiveLateFee: result.waive,
          ),
    );
  }
}

/// Run one write and say how it went, in her words or the server's.
Future<void> runAction(
  BuildContext context,
  Future<Object?> Function() action, {
  String? success,
}) async {
  final l10n = context.l10n;
  try {
    await action();
    if (!context.mounted) return;
    DsSnackbar.success(context, success ?? l10n.rentalSaved);
  } on AppException catch (error) {
    if (!context.mounted) return;
    DsSnackbar.error(
      context,
      error.message.isNotEmpty ? error.message : l10n.rentalActionFailed,
    );
  } catch (_) {
    if (!context.mounted) return;
    DsSnackbar.error(context, l10n.rentalActionFailed);
  }
}

/// New dates for a rental not yet collected, on the piece's own calendar with
/// this rental's days counted as free.
Future<void> showRescheduleSheet(
  BuildContext context,
  WidgetRef ref,
  RentalBooking booking,
) async {
  final picked = await DsBottomSheet.show<({String start, String end})>(
    context,
    builder: (_) => _RescheduleSheet(booking: booking),
  );
  if (picked == null || !context.mounted) return;
  await runAction(
    context,
    () => ref
        .read(rentalActionsProvider)
        .reschedule(booking.id, picked.start, picked.end),
  );
}

class _RescheduleSheet extends ConsumerStatefulWidget {
  const _RescheduleSheet({required this.booking});

  final RentalBooking booking;

  @override
  ConsumerState<_RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends ConsumerState<_RescheduleSheet> {
  String? _start;
  String? _end;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final calendar = ref.watch(rentalCalendarProvider(widget.booking.itemId));
    return DsSheetScaffold(
      title: l10n.rentalChangeDates,
      subtitle: l10n.rentalChangeDatesBody,
      footer: DsButton(
        label: l10n.rentalSaveDates,
        onPressed: _start != null && _end != null
            ? () => Navigator.of(context).pop((start: _start!, end: _end!))
            : null,
      ),
      child: calendar.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => Text(l10n.rentalCalendarLoadError),
        data: (data) => RentalRangeCalendar(
          calendar: data,
          variantId: widget.booking.variantId,
          start: _start,
          end: _end,
          ignoreBookingOf: (
            start: widget.booking.startDate,
            end: widget.booking.endDate,
          ),
          onChanged: (start, end) => setState(() {
            _start = start;
            _end = end;
          }),
        ),
      ),
    );
  }
}

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet();

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  int _rating = 5;
  String? _fit;
  final _body = TextEditingController();

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return DsSheetScaffold(
      title: l10n.rentalRateIt,
      footer: DsButton(
        label: l10n.rentalSendReview,
        onPressed: () => Navigator.of(
          context,
        ).pop((rating: _rating, fit: _fit, body: _body.text)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 1; i <= 5; i += 1)
                IconButton(
                  tooltip: '$i',
                  icon: Icon(
                    i <= _rating
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    color: c.warning,
                    size: 32,
                  ),
                  onPressed: () => setState(() => _rating = i),
                ),
            ],
          ),
          DsGaps.vSm,
          Text(
            l10n.rentalHowDidItFit,
            style: context.dsText.tileTitle.semibold.tint(c.onSurface),
          ),
          DsGaps.vXs,
          Wrap(
            spacing: DsSpacing.xs,
            children: [
              for (final key in const ['small', 'true', 'large'])
                DsChip(
                  label: RentalLabels.fit(l10n, key),
                  selected: _fit == key,
                  onTap: () => setState(() => _fit = _fit == key ? null : key),
                ),
            ],
          ),
          DsGaps.vMd,
          DsInputField(
            controller: _body,
            hint: l10n.rentalReviewHint,
            maxLines: 4,
            maxLength: 1000,
          ),
        ],
      ),
    );
  }
}

/// Settling at check-in: keep part of the deposit for damage — with a reason
/// she will read — and forgive the late days if the shop chooses to.
class _SettleSheet extends StatefulWidget {
  const _SettleSheet({required this.booking});

  final RentalBooking booking;

  @override
  State<_SettleSheet> createState() => _SettleSheetState();
}

class _SettleSheetState extends State<_SettleSheet> {
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  bool _waive = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = context.l10n;
    final amount = num.tryParse(_amount.text.trim()) ?? 0;
    if (amount < 0 || amount > widget.booking.deposit.approximateValue) {
      setState(() => _error = l10n.rentalDeductionTooHigh);
      return;
    }
    if (amount > 0 && _reason.text.trim().isEmpty) {
      setState(() => _error = l10n.rentalDeductionNeedsReason);
      return;
    }
    Navigator.of(
      context,
    ).pop((deduction: amount, reason: _reason.text.trim(), waive: _waive));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final booking = widget.booking;
    return DsSheetScaffold(
      title: l10n.rentalCloseAndSettle,
      subtitle: l10n.rentalSettleBody(booking.deposit.format()),
      footer: DsButton(label: l10n.rentalCloseAndSettle, onPressed: _submit),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          DsInputField(
            controller: _amount,
            label: l10n.rentalDeductionLabel,
            hint: '0',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          DsGaps.vSm,
          DsInputField(
            controller: _reason,
            label: l10n.rentalDeductionReason,
            maxLines: 2,
            maxLength: 500,
          ),
          if (booking.lateDays > 0) ...[
            DsGaps.vSm,
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _waive,
              onChanged: (value) => setState(() => _waive = value),
              title: Text(l10n.rentalWaiveLateFee(booking.lateFee.format())),
            ),
          ],
          if (_error != null) ...[
            DsGaps.vXs,
            Text(_error!, style: context.dsText.caption.tint(c.error)),
          ],
        ],
      ),
    );
  }
}
