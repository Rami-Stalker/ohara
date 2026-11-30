import { Injectable, NotFoundException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Prisma, RentalShop, RentalShopStatus } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { LIVE_RENTAL_STATUSES } from './rentals.serializer';
import {
  addDays,
  daysBetween,
  eachDay,
  formatDate,
  parseDate,
  quoteRental,
  rentalDays,
  todayLocal,
  weekdayOf,
} from './rental-dates';

/** Why a range cannot be booked — a stable code the client words itself. */
export type RangeRefusal =
  | 'invalid_dates'
  | 'too_soon'
  | 'beyond_horizon'
  | 'too_short'
  | 'too_long'
  | 'beyond_base_period'
  | 'pickup_day_closed'
  | 'return_day_closed'
  | 'unavailable';

type ShopCalendar = Pick<
  RentalShop,
  | 'id'
  | 'closedWeekdays'
  | 'leadDays'
  | 'horizonDays'
  | 'minRentalDays'
  | 'maxRentalDays'
  | 'cleaningBufferDays'
>;

type Window = { startDate: Date; blockedUntil: Date };

/**
 * The single answer to "can she have this piece, in this size, on these days".
 *
 * Both the calendar on the piece's page and the booking itself ask it, so a
 * range she is shown as free is a range the booking will accept — barring a
 * second woman taking it in between, which the booking's lock settles.
 */
@Injectable()
export class RentalAvailabilityService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly config: ConfigService,
  ) {}

  get offsetMinutes(): number {
    return this.config.get<number>('rentals.utcOffsetMinutes') ?? 180;
  }

  today(now: Date = new Date()): Date {
    return todayLocal(now, this.offsetMinutes);
  }

  /** Whether the counter is open on `date` for a pickup or a return. */
  isOpenDay(shop: Pick<ShopCalendar, 'closedWeekdays'>, closures: Set<string>, date: Date) {
    return !shop.closedWeekdays.includes(weekdayOf(date)) && !closures.has(formatDate(date));
  }

  async closuresBetween(shopId: string, from: Date, to: Date): Promise<Set<string>> {
    const rows = await this.prisma.rentalClosure.findMany({
      where: { shopId, date: { gte: from, lte: to } },
      select: { date: true },
    });
    return new Set(rows.map((row) => formatDate(row.date)));
  }

  /**
   * Everything about a range except whether a unit is free: the dates parse,
   * pickup is not too soon nor too far, the length is one the shop and the
   * piece allow, and both ends fall on days the counter is open.
   */
  async checkRange(
    shop: ShopCalendar,
    pricing: { price: Prisma.Decimal; basePeriodDays: number; extraDayPrice: Prisma.Decimal | null },
    startDate: string,
    endDate: string,
    now: Date = new Date(),
  ): Promise<
    | { ok: true; start: Date; end: Date; blockedUntil: Date; days: number; total: Prisma.Decimal }
    | { ok: false; reason: RangeRefusal }
  > {
    const start = parseDate(startDate);
    const end = parseDate(endDate);
    if (!start || !end || end < start) return { ok: false, reason: 'invalid_dates' };

    const today = this.today(now);
    if (daysBetween(today, start) < shop.leadDays) return { ok: false, reason: 'too_soon' };
    if (daysBetween(today, start) > shop.horizonDays) {
      return { ok: false, reason: 'beyond_horizon' };
    }

    const days = rentalDays(start, end);
    const quote = quoteRental(
      {
        price: pricing.price.toNumber(),
        basePeriodDays: pricing.basePeriodDays,
        extraDayPrice: pricing.extraDayPrice ? pricing.extraDayPrice.toNumber() : null,
      },
      days,
      { minDays: shop.minRentalDays, maxDays: shop.maxRentalDays },
    );
    if (!quote.ok) return { ok: false, reason: quote.reason };

    const closures = await this.closuresBetween(shop.id, start, end);
    if (!this.isOpenDay(shop, closures, start)) return { ok: false, reason: 'pickup_day_closed' };
    if (!this.isOpenDay(shop, closures, end)) return { ok: false, reason: 'return_day_closed' };

    // In Decimal, not the float the rule above was checked in.
    const total = pricing.price.add(
      (pricing.extraDayPrice ?? new Prisma.Decimal(0)).mul(quote.extraDays),
    );
    return {
      ok: true,
      start,
      end,
      blockedUntil: addDays(end, shop.cleaningBufferDays),
      days,
      total,
    };
  }

  /**
   * The most units of a size busy on any single day of `[from, to]`, counted
   * exactly with a sweep over the bookings that touch it. Pass `tx` to read
   * under the caller's lock.
   */
  async peakBusy(
    variantId: string,
    from: Date,
    to: Date,
    tx?: Prisma.TransactionClient,
    excludeBookingId?: string,
  ): Promise<number> {
    const db = tx ?? this.prisma;
    const windows = await db.rentalBooking.findMany({
      where: {
        variantId,
        status: { in: LIVE_RENTAL_STATUSES },
        startDate: { lte: to },
        blockedUntil: { gte: from },
        ...(excludeBookingId ? { id: { not: excludeBookingId } } : {}),
      },
      select: { startDate: true, blockedUntil: true },
    });
    return peakOverlap(windows, from, to);
  }

  /**
   * The calendar a piece's page draws: for each size, how many units are free
   * on each day, and for each day whether the counter is open and whether a
   * pickup may be booked for it.
   */
  async calendar(itemId: string, fromDate: string | undefined, days: number, viewerId?: string) {
    const item = await this.prisma.rentalItem.findUnique({
      where: { id: itemId },
      include: {
        shop: true,
        variants: { orderBy: { sortOrder: 'asc' } },
      },
    });
    if (!item) throw new NotFoundException('Piece not found');
    const isOwner = item.shop.ownerId === viewerId;
    if (!isOwner && (!item.isActive || item.shop.status !== RentalShopStatus.ACTIVE)) {
      throw new NotFoundException('Piece not found');
    }

    const today = this.today();
    const from = (fromDate ? parseDate(fromDate) : null) ?? today;
    const to = addDays(from, days - 1);
    const closures = await this.closuresBetween(item.shopId, from, to);
    const variants = item.variants.filter((variant) => isOwner || variant.isActive);

    const bookings = await this.prisma.rentalBooking.findMany({
      where: {
        variantId: { in: variants.map((variant) => variant.id) },
        status: { in: LIVE_RENTAL_STATUSES },
        startDate: { lte: to },
        blockedUntil: { gte: from },
      },
      select: { variantId: true, startDate: true, blockedUntil: true },
    });

    const dates = eachDay(from, to);
    return {
      item_id: item.id,
      from: formatDate(from),
      today: formatDate(today),
      min_rental_days: item.shop.minRentalDays,
      max_rental_days: item.shop.maxRentalDays,
      cleaning_buffer_days: item.shop.cleaningBufferDays,
      base_period_days: item.basePeriodDays,
      has_extra_days: item.extraDayPrice !== null,
      days: dates.map((date) => {
        const lead = daysBetween(today, date);
        return {
          date: formatDate(date),
          open: this.isOpenDay(item.shop, closures, date),
          /// Whether a pickup may be *booked* for this day: open, past the
          /// shop's lead time, inside its horizon.
          can_start:
            this.isOpenDay(item.shop, closures, date) &&
            lead >= item.shop.leadDays &&
            lead <= item.shop.horizonDays,
        };
      }),
      variants: variants.map((variant) => {
        const own = bookings.filter((booking) => booking.variantId === variant.id);
        return {
          id: variant.id,
          size: variant.size,
          quantity: variant.isActive ? variant.quantity : 0,
          free: dates.map((date) => {
            const busy = own.filter(
              (booking) => booking.startDate <= date && booking.blockedUntil >= date,
            ).length;
            return Math.max(0, (variant.isActive ? variant.quantity : 0) - busy);
          }),
        };
      }),
    };
  }
}

/**
 * The most windows open on any one day inside `[from, to]`. Windows are
 * inclusive date ranges. Exported for its spec.
 */
export function peakOverlap(windows: Window[], from: Date, to: Date): number {
  if (windows.length === 0) return 0;
  const events: [number, number][] = [];
  for (const window of windows) {
    const start = Math.max(window.startDate.getTime(), from.getTime());
    const end = Math.min(window.blockedUntil.getTime(), to.getTime());
    if (start > end) continue;
    events.push([start, 1]);
    events.push([addDays(new Date(end), 1).getTime(), -1]);
  }
  // Ends sort before starts on the same day: the day after a window closes is
  // free for the next one to open.
  events.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  let open = 0;
  let peak = 0;
  for (const [, delta] of events) {
    open += delta;
    if (open > peak) peak = open;
  }
  return peak;
}
