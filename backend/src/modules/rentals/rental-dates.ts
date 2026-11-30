/**
 * Calendar-day arithmetic for rentals, and the price of a rental.
 *
 * A rental is reckoned in **local calendar dates**, not instants: she collects
 * on Thursday and returns on Saturday, whatever the hour. Dates travel as
 * `YYYY-MM-DD` strings and are stored in Postgres `date` columns, which Prisma
 * hands back as UTC-midnight `Date`s — so every function here works on UTC
 * midnights and never on a wall clock, and there is no time zone to get wrong
 * except in {@link todayLocal}, which is the one place "now" becomes a date.
 *
 * No Prisma, no Nest. Pure, so it is tested exhaustively in its own spec.
 */

const DAY_MS = 86_400_000;
const LOCAL_DATE = /^(\d{4})-(\d{2})-(\d{2})$/;

/** `YYYY-MM-DD` → UTC midnight, or null for anything that is not a real date. */
export function parseDate(value: string): Date | null {
  const match = LOCAL_DATE.exec(value);
  if (!match) return null;
  const [, y, m, d] = match.map(Number) as unknown as number[];
  const date = new Date(Date.UTC(y, m - 1, d));
  // `Date.UTC(2026, 1, 31)` quietly becomes March 3rd. A date that does not
  // round-trip is not a date.
  if (
    date.getUTCFullYear() !== y ||
    date.getUTCMonth() !== m - 1 ||
    date.getUTCDate() !== d
  ) {
    return null;
  }
  return date;
}

export function formatDate(date: Date): string {
  return date.toISOString().slice(0, 10);
}

export function addDays(date: Date, days: number): Date {
  return new Date(date.getTime() + days * DAY_MS);
}

/** Whole days from `from` to `to`; negative when `to` is earlier. */
export function daysBetween(from: Date, to: Date): number {
  return Math.round((to.getTime() - from.getTime()) / DAY_MS);
}

/** 0 = Sunday … 6 = Saturday, as the shop's `closedWeekdays` counts them. */
export function weekdayOf(date: Date): number {
  return date.getUTCDay();
}

/** Today, as a date on the shop's wall calendar. */
export function todayLocal(now: Date, offsetMinutes: number): Date {
  const local = new Date(now.getTime() + offsetMinutes * 60_000);
  return new Date(
    Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate()),
  );
}

/**
 * Days she has the piece: pickup and return both count. Thursday to Saturday
 * is three days, which is what a shop means by "a three-day rental".
 */
export function rentalDays(start: Date, end: Date): number {
  return daysBetween(start, end) + 1;
}

/**
 * Whether two inclusive date ranges share a day.
 *
 * Inclusive on both ends, unlike a salon's half-open hours: a dress returned
 * on Saturday and cleaned through Sunday is not free on Sunday.
 */
export function rangesOverlap(
  aStart: Date,
  aEnd: Date,
  bStart: Date,
  bEnd: Date,
): boolean {
  return aStart.getTime() <= bEnd.getTime() && aEnd.getTime() >= bStart.getTime();
}

/** Every date from `start` to `end`, inclusive. */
export function eachDay(start: Date, end: Date): Date[] {
  const out: Date[] = [];
  for (let day = start; day.getTime() <= end.getTime(); day = addDays(day, 1)) {
    out.push(day);
  }
  return out;
}

export interface RentalPricing {
  /** The price for the base period, as a number in the item's currency. */
  price: number;
  basePeriodDays: number;
  /** Each day past the base period. Null means the base period is the cap. */
  extraDayPrice: number | null;
}

export type QuoteRefusal =
  | 'too_short'
  | 'too_long'
  | 'beyond_base_period';

/**
 * What a rental of `days` costs, or why it cannot be had.
 *
 * The base price covers up to `basePeriodDays` — a one-day rental of a
 * three-day dress costs the three-day price, because that is how every shop
 * here prices one. Each day beyond costs `extraDayPrice`; with none set, the
 * base period is the longest she may keep it.
 */
export function quoteRental(
  pricing: RentalPricing,
  days: number,
  limits: { minDays: number; maxDays: number },
): { ok: true; total: number; extraDays: number } | { ok: false; reason: QuoteRefusal } {
  if (days < Math.max(1, limits.minDays)) return { ok: false, reason: 'too_short' };
  if (days > limits.maxDays) return { ok: false, reason: 'too_long' };
  const extraDays = Math.max(0, days - pricing.basePeriodDays);
  if (extraDays > 0 && pricing.extraDayPrice === null) {
    return { ok: false, reason: 'beyond_base_period' };
  }
  const total = pricing.price + extraDays * (pricing.extraDayPrice ?? 0);
  return { ok: true, total, extraDays };
}

/**
 * Days late, counted from the return date to the day it came back. Returned
 * on the day it was due — at any hour — is on time.
 */
export function lateDays(returnDate: Date, returnedOn: Date): number {
  return Math.max(0, daysBetween(returnDate, returnedOn));
}
