import assert from 'node:assert/strict';
import test from 'node:test';
import { peakOverlap } from './rental-availability.service';
import {
  addDays,
  daysBetween,
  formatDate,
  lateDays,
  parseDate,
  quoteRental,
  rangesOverlap,
  rentalDays,
  todayLocal,
  weekdayOf,
} from './rental-dates';

const d = (value: string) => parseDate(value)!;

test('a date parses only if it round-trips', () => {
  assert.equal(formatDate(d('2026-12-24')), '2026-12-24');
  assert.equal(parseDate('2026-02-30'), null);
  assert.equal(parseDate('2026-13-01'), null);
  assert.equal(parseDate('24/12/2026'), null);
  assert.equal(parseDate(''), null);
});

test('Thursday to Saturday is a three-day rental', () => {
  assert.equal(rentalDays(d('2026-12-24'), d('2026-12-26')), 3);
  assert.equal(rentalDays(d('2026-12-24'), d('2026-12-24')), 1);
  assert.equal(daysBetween(d('2026-12-31'), d('2027-01-02')), 2);
});

test('weekdays count from Sunday, as the shop stores them', () => {
  // 2026-11-20 is a Friday.
  assert.equal(weekdayOf(d('2026-11-20')), 5);
  assert.equal(weekdayOf(addDays(d('2026-11-20'), 2)), 0);
});

test('"today" is the shop\'s wall calendar, not UTC', () => {
  // 22:30 UTC is already tomorrow in Damascus (UTC+3).
  const late = new Date('2026-11-19T22:30:00Z');
  assert.equal(formatDate(todayLocal(late, 180)), '2026-11-20');
  assert.equal(formatDate(todayLocal(late, 0)), '2026-11-19');
});

test('ranges are inclusive at both ends', () => {
  // Returned Saturday, cleaned through Sunday: not free on Sunday.
  assert.equal(rangesOverlap(d('2026-12-24'), d('2026-12-27'), d('2026-12-27'), d('2026-12-29')), true);
  assert.equal(rangesOverlap(d('2026-12-24'), d('2026-12-27'), d('2026-12-28'), d('2026-12-29')), false);
});

test('the base price covers up to the base period', () => {
  const pricing = { price: 100, basePeriodDays: 3, extraDayPrice: 20 };
  const limits = { minDays: 1, maxDays: 7 };
  assert.deepEqual(quoteRental(pricing, 1, limits), { ok: true, total: 100, extraDays: 0 });
  assert.deepEqual(quoteRental(pricing, 3, limits), { ok: true, total: 100, extraDays: 0 });
  assert.deepEqual(quoteRental(pricing, 5, limits), { ok: true, total: 140, extraDays: 2 });
});

test('a rental too short, too long, or past a capped base period is refused', () => {
  const limits = { minDays: 2, maxDays: 5 };
  assert.deepEqual(
    quoteRental({ price: 100, basePeriodDays: 3, extraDayPrice: 20 }, 1, limits),
    { ok: false, reason: 'too_short' },
  );
  assert.deepEqual(
    quoteRental({ price: 100, basePeriodDays: 3, extraDayPrice: 20 }, 6, limits),
    { ok: false, reason: 'too_long' },
  );
  assert.deepEqual(
    quoteRental({ price: 100, basePeriodDays: 3, extraDayPrice: null }, 4, limits),
    { ok: false, reason: 'beyond_base_period' },
  );
});

test('returned on the due day is on time; each day after is late', () => {
  assert.equal(lateDays(d('2026-12-26'), d('2026-12-26')), 0);
  assert.equal(lateDays(d('2026-12-26'), d('2026-12-25')), 0);
  assert.equal(lateDays(d('2026-12-26'), d('2026-12-29')), 3);
});

test('the peak counts units busy on one day, not bookings touching a range', () => {
  const w = (start: string, end: string) => ({ startDate: d(start), blockedUntil: d(end) });
  // Two short rentals that never meet hold one unit, not two.
  assert.equal(
    peakOverlap([w('2026-12-01', '2026-12-03'), w('2026-12-04', '2026-12-06')], d('2026-12-01'), d('2026-12-10')),
    1,
  );
  // Back to back on the same day: two.
  assert.equal(
    peakOverlap([w('2026-12-01', '2026-12-04'), w('2026-12-04', '2026-12-06')], d('2026-12-01'), d('2026-12-10')),
    2,
  );
  // Outside the asked range: nothing.
  assert.equal(peakOverlap([w('2026-11-01', '2026-11-03')], d('2026-12-01'), d('2026-12-10')), 0);
  assert.equal(
    peakOverlap(
      [w('2026-12-01', '2026-12-10'), w('2026-12-03', '2026-12-05'), w('2026-12-05', '2026-12-07')],
      d('2026-12-01'),
      d('2026-12-10'),
    ),
    3,
  );
});
