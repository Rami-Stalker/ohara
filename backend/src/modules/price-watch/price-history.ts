/**
 * «سجل السعر» — what a price history says, as arithmetic.
 *
 * Pure functions over the daily rows, so the product page's chart, the
 * «أقل سعر خلال 30 يوم» badge and the alert check read one set of rules.
 */

export interface DailyPrice {
  /** `YYYY-MM-DD`. */
  readonly day: string;
  readonly low: number;
  readonly high: number;
}

export interface PriceSummary {
  readonly lowest: number | null;
  readonly highest: number | null;
  /** Today's price is the lowest of the window — the badge. */
  readonly isLowest: boolean;
  /** Percent below the window's highest; 0 when not below. */
  readonly belowHighPct: number;
  /** The days the window actually has data for. */
  readonly daysTracked: number;
}

/** A badge needs history behind it; three days of data prove nothing. */
export const MIN_DAYS_FOR_BADGE = 7;

export function summarise(
  rows: readonly DailyPrice[],
  current: number | null,
): PriceSummary {
  const lows = rows.map((row) => row.low);
  const highs = rows.map((row) => row.high);
  if (current !== null) {
    lows.push(current);
    highs.push(current);
  }
  if (lows.length === 0) {
    return { lowest: null, highest: null, isLowest: false, belowHighPct: 0, daysTracked: 0 };
  }
  const lowest = Math.min(...lows);
  const highest = Math.max(...highs);
  const below =
    current !== null && highest > 0 && current < highest
      ? Math.round(((highest - current) / highest) * 100)
      : 0;
  return {
    lowest,
    highest,
    // Only a real low: a price that never moved is not "the lowest".
    isLowest:
      current !== null &&
      rows.length >= MIN_DAYS_FOR_BADGE &&
      current <= lowest &&
      highest > lowest,
    belowHighPct: below,
    daysTracked: rows.length,
  };
}

/** `Date` → the calendar day it falls on, in Damascus (UTC+3). */
export function damascusDay(at: Date): string {
  return new Date(at.getTime() + 3 * 3_600_000).toISOString().slice(0, 10);
}

/** Whether an alert should ring now. */
export function alertDue(target: number, current: number | null): boolean {
  return current !== null && current > 0 && current <= target;
}

/**
 * Targets offered under the price: 5, 10 and 20 percent off, rounded down to
 * a whole thousand for SYP so the chips read like prices people say.
 */
export function suggestedTargets(current: number): number[] {
  const round = (value: number) =>
    current >= 10_000 ? Math.floor(value / 1000) * 1000 : Math.floor(value);
  return [0.95, 0.9, 0.8]
    .map((factor) => round(current * factor))
    .filter((value, index, all) => value > 0 && value < current && all.indexOf(value) === index);
}
