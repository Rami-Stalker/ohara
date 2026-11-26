import assert from 'node:assert/strict';
import test from 'node:test';
import {
  alertDue,
  damascusDay,
  suggestedTargets,
  summarise,
} from './price-history';

/** «سجل السعر», as arithmetic. */

const days = (lows: number[]) =>
  lows.map((low, index) => ({ day: `2026-11-${String(index + 1).padStart(2, '0')}`, low, high: low }));

test('the lowest-in-30-days badge needs a real dip and a real history', () => {
  // A price that never moved is not "the lowest".
  assert.equal(summarise(days([100, 100, 100, 100, 100, 100, 100]), 100).isLowest, false);
  // Three days prove nothing.
  assert.equal(summarise(days([120, 110, 100]), 90).isLowest, false);
  const week = summarise(days([120, 120, 110, 110, 100, 100, 100]), 90);
  assert.equal(week.isLowest, true);
  assert.equal(week.lowest, 90);
  assert.equal(week.highest, 120);
  assert.equal(week.belowHighPct, 25);
});

test('no history and no price is an empty summary, not a crash', () => {
  const empty = summarise([], null);
  assert.equal(empty.lowest, null);
  assert.equal(empty.isLowest, false);
});

test('the day turns at midnight in Damascus', () => {
  assert.equal(damascusDay(new Date('2026-11-26T20:59:00Z')), '2026-11-26');
  assert.equal(damascusDay(new Date('2026-11-26T21:00:00Z')), '2026-11-27');
});

test('an alert rings at or below the target, never without a price', () => {
  assert.equal(alertDue(100_000, 99_000), true);
  assert.equal(alertDue(100_000, 100_000), true);
  assert.equal(alertDue(100_000, 100_010), false);
  assert.equal(alertDue(100_000, null), false);
});

test('suggested targets are whole thousands below the price', () => {
  assert.deepEqual(suggestedTargets(250_000), [237_000, 225_000, 200_000]);
  assert.ok(suggestedTargets(30).every((value) => value < 30 && value > 0));
});
