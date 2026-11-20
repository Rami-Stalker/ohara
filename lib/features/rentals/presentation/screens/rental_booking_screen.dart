import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/rentals/data/datasources/rentals_remote_datasource.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_widgets.dart';
import 'package:ohara/features/settings/presentation/providers/address_book_provider.dart';

/// Renting a piece: a size, the days, pickup or delivery, and the price —
/// asked of the server at every change, never added up here.
///
/// The calendar shows the piece's real availability for the chosen size, so a
/// range she can select is a range the shop can lend; the quote then confirms
/// it and the booking re-checks it under a lock. If somebody takes the last
/// size-38 in between, she is told in words, and the calendar refreshes.
class RentalBookingScreen extends ConsumerStatefulWidget {
  const RentalBookingScreen({
    super.key,
    required this.itemId,
    this.initialSize,
  });

  final String itemId;
  final String? initialSize;

  @override
  ConsumerState<RentalBookingScreen> createState() =>
      _RentalBookingScreenState();
}

class _RentalBookingScreenState extends ConsumerState<RentalBookingScreen> {
  String? _variantId;
  String? _start;
  String? _end;
  RentalFulfilment _fulfilment = RentalFulfilment.pickup;
  String? _addressId;
  final _note = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _chooseSize(RentalVariant variant) => setState(() {
    _variantId = variant.id;
    _start = null;
    _end = null;
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final itemAsync = ref.watch(rentalItemProvider(widget.itemId));
    final calendarAsync = ref.watch(rentalCalendarProvider(widget.itemId));

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.rentalBookTitle),
      body: itemAsync.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          message: l10n.rentalItemLoadError,
          onRetry: () => ref.invalidate(rentalItemProvider(widget.itemId)),
        ),
        data: (item) {
          final variants = item.rentableVariants;
          if (_variantId == null && variants.isNotEmpty) {
            final preferred = variants
                .where((v) => v.size == widget.initialSize)
                .firstOrNull;
            _variantId =
                (preferred ?? (variants.length == 1 ? variants.first : null))
                    ?.id;
          }
          final shop = item.shop;
          return ListView(
            padding: const EdgeInsets.all(DsSpacing.lg),
            children: [
              Text(
                item.title,
                style: context.dsText.sectionTitle.tint(c.onSurface),
              ),
              DsGaps.vLg,
              _Step(number: 1, title: l10n.rentalStepSize),
              DsGaps.vSm,
              Wrap(
                spacing: DsSpacing.xs,
                runSpacing: DsSpacing.xs,
                children: [
                  for (final variant in variants)
                    DsChip(
                      label: variant.size,
                      selected: _variantId == variant.id,
                      onTap: () => _chooseSize(variant),
                    ),
                ],
              ),
              DsGaps.vLg,
              _Step(number: 2, title: l10n.rentalStepDates),
              DsGaps.vXxs,
              Text(
                _variantId == null
                    ? l10n.rentalPickSizeFirst
                    : _start == null
                    ? l10n.rentalPickPickupDay
                    : _end == null
                    ? l10n.rentalPickReturnDay
                    : RentalLabels.range(l10n, _start!, _end!),
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
              DsGaps.vSm,
              calendarAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(DsSpacing.xl),
                  child: Center(child: DsLoadingIndicator()),
                ),
                error: (_, _) => DsErrorState(
                  message: l10n.rentalCalendarLoadError,
                  onRetry: () =>
                      ref.invalidate(rentalCalendarProvider(widget.itemId)),
                ),
                data: (calendar) => AbsorbPointer(
                  absorbing: _variantId == null,
                  child: Opacity(
                    opacity: _variantId == null ? 0.4 : 1,
                    child: RentalRangeCalendar(
                      calendar: calendar,
                      variantId: _variantId,
                      start: _start,
                      end: _end,
                      onChanged: (start, end) => setState(() {
                        _start = start;
                        _end = end;
                      }),
                    ),
                  ),
                ),
              ),
              if (shop != null && shop.delivers) ...[
                DsGaps.vLg,
                _Step(number: 3, title: l10n.rentalStepFulfilment),
                DsGaps.vSm,
                SegmentedButton<RentalFulfilment>(
                  segments: [
                    ButtonSegment(
                      value: RentalFulfilment.pickup,
                      icon: const Icon(Icons.storefront_rounded),
                      label: Text(l10n.rentalPickup),
                    ),
                    ButtonSegment(
                      value: RentalFulfilment.delivery,
                      icon: const Icon(Icons.local_shipping_outlined),
                      label: Text(l10n.rentalDelivery),
                    ),
                  ],
                  selected: {_fulfilment},
                  showSelectedIcon: false,
                  onSelectionChanged: (value) =>
                      setState(() => _fulfilment = value.first),
                ),
                if (_fulfilment == RentalFulfilment.delivery) ...[
                  DsGaps.vSm,
                  _Addresses(
                    selected: _addressId,
                    onSelect: (id) => setState(() => _addressId = id),
                  ),
                ],
              ],
              DsGaps.vLg,
              DsInputField(
                controller: _note,
                label: l10n.rentalNoteLabel,
                hint: l10n.rentalNoteHint,
                maxLines: 3,
                maxLength: 500,
              ),
              if (_variantId != null && _start != null && _end != null) ...[
                DsGaps.vMd,
                _QuoteCard(
                  quoteKey: (
                    itemId: item.id,
                    variantId: _variantId!,
                    startDate: _start!,
                    endDate: _end!,
                    fulfilment: _fulfilment,
                  ),
                ),
              ],
              if (shop?.rentalTerms != null) ...[
                DsGaps.vMd,
                Text(
                  l10n.rentalTerms,
                  style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                ),
                DsGaps.vXxs,
                Text(
                  shop!.rentalTerms!,
                  style: context.dsText.caption.tint(c.onSurfaceVariant),
                ),
              ],
            ],
          );
        },
      ),
      bottomNavigationBar: itemAsync.maybeWhen(
        data: (item) => _BookBar(
          ready: _variantId != null && _start != null && _end != null,
          submitting: _submitting,
          instant: item.shop?.instantBooking ?? false,
          cancellationHours: item.shop?.cancellationHours ?? 48,
          onBook: () => unawaited(_book(item)),
        ),
        orElse: () => null,
      ),
    );
  }

  Future<void> _book(RentalItem item) async {
    final l10n = context.l10n;
    if (_fulfilment == RentalFulfilment.delivery && _addressId == null) {
      DsSnackbar.error(context, l10n.rentalPickAddress);
      return;
    }
    setState(() => _submitting = true);
    try {
      final booking = await ref
          .read(rentalActionsProvider)
          .book(
            item.id,
            RentalRequest(
              variantId: _variantId!,
              startDate: _start!,
              endDate: _end!,
              fulfilment: _fulfilment,
              addressId: _fulfilment == RentalFulfilment.delivery
                  ? _addressId
                  : null,
              note: _note.text,
            ),
          );
      if (!mounted) return;
      DsSnackbar.success(
        context,
        booking.status == RentalBookingStatus.confirmed
            ? l10n.rentalBookedConfirmed
            : l10n.rentalBookedRequested,
      );
      context.pushReplacement(RoutePaths.rentalBookingOf(booking.id));
    } on AppException catch (error) {
      if (!mounted) return;
      // Somebody may have just taken it: show her the calendar as it is now.
      ref.invalidate(rentalCalendarProvider(item.id));
      setState(() => _end = null);
      DsSnackbar.error(
        context,
        error.message.isNotEmpty ? error.message : l10n.rentalBookFailed,
      );
    } catch (_) {
      if (!mounted) return;
      DsSnackbar.error(context, l10n.rentalBookFailed);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title});

  final int number;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Row(
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: c.primary,
          child: Text(
            '$number',
            style: context.dsText.micro.semibold.tint(c.onPrimary),
          ),
        ),
        const SizedBox(width: DsSpacing.sm),
        Text(title, style: context.dsText.cardTitle.tint(c.onSurface)),
      ],
    );
  }
}

/// The price of exactly this range, from the server.
class _QuoteCard extends ConsumerWidget {
  const _QuoteCard({required this.quoteKey});

  final RentalQuoteKey quoteKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(rentalQuoteProvider(quoteKey));
    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(DsSpacing.md),
        child: Center(child: DsLoadingIndicator()),
      ),
      error: (_, _) => Text(
        l10n.rentalQuoteFailed,
        style: context.dsText.caption.tint(c.error),
      ),
      data: (quote) {
        if (!quote.available) {
          return Container(
            padding: const EdgeInsets.all(DsSpacing.md),
            decoration: BoxDecoration(
              color: c.warning.withValues(alpha: 0.10),
              borderRadius: DsRadius.borderLg,
            ),
            child: Text(
              quote.message ?? l10n.rentalUnavailable,
              style: context.dsText.body.tint(c.onSurface),
            ),
          );
        }
        Widget row(String label, String value, {bool strong = false}) =>
            Padding(
              padding: const EdgeInsets.symmetric(vertical: DsSpacing.xxs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style:
                          (strong
                                  ? context.dsText.body.semibold
                                  : context.dsText.body)
                              .tint(strong ? c.onSurface : c.onSurfaceVariant),
                    ),
                  ),
                  Text(
                    value,
                    style: context.dsText.body.semibold.tint(c.onSurface),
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
                l10n.rentalDaysCount(quote.rentalDays ?? 0),
                quote.rentalPrice?.format() ?? '',
              ),
              if (quote.deliveryFee != null && !quote.deliveryFee!.isZero)
                row(l10n.rentalDeliveryFee, quote.deliveryFee!.format()),
              const Divider(),
              row(
                l10n.rentalTotalAtCounter,
                quote.total?.format() ?? '',
                strong: true,
              ),
              if (quote.deposit != null && !quote.deposit!.isZero)
                row(l10n.rentalDepositHeld, quote.deposit!.format()),
              if (quote.lateFeePerDay != null)
                row(l10n.rentalLateFee, quote.lateFeePerDay!.format()),
              if (quote.blockedUntil != null) ...[
                DsGaps.vXs,
                Text(
                  l10n.rentalReturnBy(
                    RentalLabels.date(l10n, quoteKey.endDate),
                  ),
                  style: context.dsText.caption.tint(c.onSurfaceVariant),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Addresses extends ConsumerWidget {
  const _Addresses({required this.selected, required this.onSelect});

  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final book = ref.watch(addressBookProvider);
    if (book.isLoading && book.addresses.isEmpty) {
      return const DsLoadingIndicator();
    }
    if (book.addresses.isEmpty) {
      return DsButton(
        label: context.l10n.rentalAddAddress,
        icon: Icons.add_location_alt_outlined,
        variant: DsButtonVariant.tonal,
        onPressed: () => unawaited(context.push(RoutePaths.addresses)),
      );
    }
    return Column(
      children: [
        for (final address in book.addresses)
          InkWell(
            onTap: () => onSelect(address.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: DsSpacing.xs),
              child: Row(
                children: [
                  Icon(
                    selected == address.id
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 20,
                    color: selected == address.id
                        ? c.primary
                        : c.onSurfaceVariant,
                  ),
                  const SizedBox(width: DsSpacing.sm),
                  Expanded(
                    child: Text(
                      '${address.label} — ${address.addressLine}، ${address.city}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.dsText.body.tint(c.onSurface),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _BookBar extends StatelessWidget {
  const _BookBar({
    required this.ready,
    required this.submitting,
    required this.instant,
    required this.cancellationHours,
    required this.onBook,
  });

  final bool ready;
  final bool submitting;
  final bool instant;
  final int cancellationHours;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return Container(
      padding: EdgeInsets.fromLTRB(
        DsSpacing.lg,
        DsSpacing.sm,
        DsSpacing.lg,
        DsSpacing.sm + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DsButton(
            label: !ready
                ? l10n.rentalPickDatesButton
                : instant
                ? l10n.rentalConfirmRental
                : l10n.rentalSendRequest,
            isLoading: submitting,
            onPressed: ready ? onBook : null,
          ),
          DsGaps.vXxs,
          Text(
            l10n.rentalPayAtCounter(cancellationHours),
            textAlign: TextAlign.center,
            style: context.dsText.micro.tint(c.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
