import 'package:flutter/material.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/authorized_media_image.dart';
import 'package:ohara/core/media/media_variants.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';

/// One piece on a grid: the photograph, what it is, what it costs for how
/// long, and the sizes. The deposit waits for the piece's page.
class RentalItemCard extends StatelessWidget {
  const RentalItemCard({
    super.key,
    required this.item,
    this.onTap,
    this.showShop = true,
  });

  final RentalItem item;
  final VoidCallback? onTap;
  final bool showShop;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return Semantics(
      button: onTap != null,
      label: item.title,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: DsRadius.borderCard,
            border: Border.all(color: c.border.withValues(alpha: 0.5)),
            boxShadow: context.shadowSoft,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.coverUrl != null)
                      AuthorizedMediaImage(
                        url: item.coverUrl!,
                        blurHash: item.coverBlurHash,
                        variantWidth: MediaVariants.thumbnail,
                        fallback: ColoredBox(color: c.surfaceVariant),
                      )
                    else
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: context.primaryGradient,
                        ),
                        child: Icon(
                          Icons.checkroom_rounded,
                          size: 36,
                          color: c.onPrimary.withValues(alpha: 0.85),
                        ),
                      ),
                    if (!item.isActive)
                      PositionedDirectional(
                        top: DsSpacing.xs,
                        start: DsSpacing.xs,
                        child: DsBadge(
                          label: l10n.rentalHidden,
                          tone: DsBadgeTone.neutral,
                          solid: true,
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(DsSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.dsText.cardTitle.tint(c.onSurface),
                    ),
                    if (showShop && item.shop != null) ...[
                      DsGaps.vXxxs,
                      Text(
                        item.shop!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.dsText.caption.tint(c.onSurfaceVariant),
                      ),
                    ],
                    DsGaps.vXxs,
                    Text(
                      l10n.rentalPriceForDays(
                        item.price.format(),
                        item.basePeriodDays,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DsTypography.price(
                        c.price,
                        size: DsTypography.bodySmall,
                      ),
                    ),
                    if (item.sizes.isNotEmpty) ...[
                      DsGaps.vXxxs,
                      Text(
                        item.sizes.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.dsText.micro.tint(c.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One shop in the directory.
class RentalShopCard extends StatelessWidget {
  const RentalShopCard({super.key, required this.shop, this.onTap});

  final RentalShop shop;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final url = shop.coverUrl ?? shop.logoUrl;
    return SurfaceCard(
      onTap: onTap,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (url != null)
                  AuthorizedMediaImage(
                    url: url,
                    variantWidth: MediaVariants.thumbnail,
                    fallback: ColoredBox(color: c.surfaceVariant),
                  )
                else
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: context.primaryGradient,
                    ),
                    child: Icon(
                      Icons.storefront_rounded,
                      size: 36,
                      color: c.onPrimary,
                    ),
                  ),
                PositionedDirectional(
                  top: DsSpacing.xs,
                  start: DsSpacing.xs,
                  child: Wrap(
                    spacing: DsSpacing.xxs,
                    children: [
                      if (shop.delivers)
                        DsBadge(label: l10n.rentalDelivers, solid: true),
                      if (shop.offersAlterations)
                        DsBadge(
                          label: l10n.rentalAlterations,
                          tone: DsBadgeTone.accent,
                          solid: true,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(DsSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        shop.name,
                        style: context.dsText.cardTitle.tint(c.onSurface),
                      ),
                      DsGaps.vXxxs,
                      Text(
                        [
                          shop.area,
                          l10n.rentalPiecesCount(shop.itemsCount),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.dsText.caption.tint(c.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                RatingPill(rating: shop.rating, count: shop.reviewsCount),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// «★ 4.8 (23)», or «جديد» for a business nobody has reviewed yet — never a
/// hollow 0.0 that reads as a bad rating.
class RatingPill extends StatelessWidget {
  const RatingPill({super.key, required this.rating, required this.count});

  final double rating;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    if (count == 0) {
      return Text(
        context.l10n.rentalNew,
        style: context.dsText.caption.semibold.tint(c.primary),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.star_rounded, size: 15, color: c.warning),
        DsGaps.hXxxs,
        Text(
          rating.toStringAsFixed(1),
          style: context.dsText.caption.semibold.tint(c.onSurface),
        ),
        DsGaps.hXxxs,
        Text('($count)', style: context.dsText.micro.tint(c.onSurfaceVariant)),
      ],
    );
  }
}

/// One rental in a list — hers, or the shop's queue.
class RentalBookingCard extends StatelessWidget {
  const RentalBookingCard({
    super.key,
    required this.booking,
    this.onTap,
    this.trailing,
  });

  final RentalBooking booking;
  final VoidCallback? onTap;

  /// The shop's one-tap action for this rental, when it has one.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final who = booking.customer?.name ?? booking.shop?.name;
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: DsRadius.borderMd,
                child: SizedBox(
                  width: 56,
                  height: 72,
                  child: booking.itemCoverUrl == null
                      ? ColoredBox(
                          color: c.surfaceVariant,
                          child: Icon(
                            Icons.checkroom_rounded,
                            color: c.onSurfaceVariant,
                          ),
                        )
                      : AuthorizedMediaImage(
                          url: booking.itemCoverUrl!,
                          variantWidth: MediaVariants.thumbnail,
                          fallback: ColoredBox(color: c.surfaceVariant),
                        ),
                ),
              ),
              const SizedBox(width: DsSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            booking.itemTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.dsText.tileTitle.semibold.tint(
                              c.onSurface,
                            ),
                          ),
                        ),
                        DsBadge(
                          label: booking.isOverdue
                              ? l10n.rentalOverdue
                              : RentalLabels.status(l10n, booking.status),
                          tone: RentalLabels.tone(booking),
                        ),
                      ],
                    ),
                    DsGaps.vXxxs,
                    Text(
                      '${l10n.rentalSizeLabel(booking.size)} · ${l10n.rentalDaysCount(booking.rentalDays)}',
                      style: context.dsText.caption.tint(c.onSurfaceVariant),
                    ),
                    DsGaps.vXxxs,
                    Text(
                      RentalLabels.range(
                        l10n,
                        booking.startDate,
                        booking.endDate,
                      ),
                      style: context.dsText.caption.semibold.tint(c.onSurface),
                    ),
                    if (who != null) ...[
                      DsGaps.vXxxs,
                      Text(
                        '$who · ${booking.reference}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.dsText.micro.tint(c.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (trailing != null) ...[
            DsGaps.vSm,
            Align(alignment: AlignmentDirectional.centerEnd, child: trailing),
          ],
        ],
      ),
    );
  }
}

/// Picking a rental's days on the piece's own calendar.
///
/// The calendar is the server's (`GET …/calendar`): per day whether a pickup
/// may begin, per size how many units are free. This widget only lets her
/// choose a range that calendar says is possible — open on both ends, inside
/// the shop's limits, and free for the size through the cleaning days — and
/// the quote and the booking then check it again for real.
class RentalRangeCalendar extends StatelessWidget {
  const RentalRangeCalendar({
    super.key,
    required this.calendar,
    required this.variantId,
    required this.start,
    required this.end,
    required this.onChanged,
    this.ignoreBookingOf,
  });

  final RentalCalendar calendar;
  final String? variantId;
  final String? start;
  final String? end;
  final void Function(String? start, String? end) onChanged;

  /// When moving an existing rental, its own held days count as free.
  final ({String start, String end})? ignoreBookingOf;

  int _free(int index) {
    final variant = calendar.variants
        .where((v) => v.id == variantId)
        .firstOrNull;
    if (variant == null || index < 0 || index >= variant.free.length) return 0;
    var free = variant.free[index];
    final own = ignoreBookingOf;
    if (own != null) {
      final from = calendar.indexOf(own.start);
      final to = calendar.indexOf(own.end);
      if (from >= 0 &&
          to >= 0 &&
          index >= from &&
          index <= to + calendar.cleaningBufferDays) {
        free += 1;
      }
    }
    return free;
  }

  bool _rangeFree(int from, int to) {
    final last = to + calendar.cleaningBufferDays;
    for (var i = from; i <= last && i < calendar.days.length; i += 1) {
      if (_free(i) < 1) return false;
    }
    return true;
  }

  void _tap(int index) {
    final day = calendar.days[index];
    final startIndex = start == null ? -1 : calendar.indexOf(start!);
    final choosingEnd = start != null && end == null && index >= startIndex;
    if (choosingEnd) {
      final length = index - startIndex + 1;
      final ok =
          day.open &&
          length <= calendar.longestRental &&
          length >= calendar.minRentalDays &&
          _rangeFree(startIndex, index);
      if (ok) {
        onChanged(start, day.date);
        return;
      }
    }
    // A fresh start: it has to be a day a pickup can begin with the size free.
    if (day.canStart && _rangeFree(index, index)) {
      onChanged(day.date, null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    if (calendar.days.isEmpty) return const SizedBox.shrink();

    final first = RentalLabels.parse(calendar.days.first.date)!;
    // Weeks start on Saturday, as a Syrian wall calendar does.
    final lead = (first.weekday % 7 + 1) % 7;
    final startIndex = start == null ? -1 : calendar.indexOf(start!);
    final endIndex = end == null ? -1 : calendar.indexOf(end!);
    const order = [6, 0, 1, 2, 3, 4, 5];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final weekday in order)
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    RentalLabels.weekday(l10n, weekday),
                    style: context.dsText.micro.tint(c.onSurfaceVariant),
                  ),
                ),
              ),
          ],
        ),
        DsGaps.vXs,
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
          ),
          itemCount: lead + calendar.days.length,
          itemBuilder: (context, cell) {
            if (cell < lead) return const SizedBox.shrink();
            final index = cell - lead;
            final day = calendar.days[index];
            final date = RentalLabels.parse(day.date)!;
            final free = _free(index) > 0;
            final inRange =
                startIndex >= 0 &&
                ((endIndex >= 0 && index >= startIndex && index <= endIndex) ||
                    index == startIndex);
            final edge = index == startIndex || index == endIndex;
            final selectable =
                (day.canStart && free) ||
                (startIndex >= 0 &&
                    endIndex < 0 &&
                    index >= startIndex &&
                    day.open &&
                    free);
            final showMonth = date.day == 1 || index == 0;
            return Semantics(
              button: selectable,
              selected: inRange,
              label:
                  '${RentalLabels.date(l10n, day.date)}'
                  '${free ? '' : ' — ${l10n.rentalBooked}'}',
              child: InkWell(
                borderRadius: DsRadius.borderMd,
                onTap: selectable ? () => _tap(index) : null,
                child: Container(
                  decoration: BoxDecoration(
                    color: edge
                        ? c.primary
                        : inRange
                        ? c.primary.withValues(alpha: 0.14)
                        : null,
                    borderRadius: DsRadius.borderMd,
                    border: !free && day.open
                        ? Border.all(color: c.border.withValues(alpha: 0.6))
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${date.day}',
                        style: context.dsText.body.semibold
                            .tint(
                              edge
                                  ? c.onPrimary
                                  : selectable
                                  ? c.onSurface
                                  : c.onSurfaceVariant.withValues(alpha: 0.4),
                            )
                            .copyWith(
                              decoration: !free && day.open
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                      ),
                      if (showMonth)
                        Text(
                          '${date.month}/${date.year % 100}',
                          style: context.dsText.micro.tint(
                            edge ? c.onPrimary : c.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
