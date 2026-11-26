import assert from 'node:assert/strict';
import test from 'node:test';
import { Currency } from '@prisma/client';
import { Money } from '../../common/money';
import {
  IneligibleReason,
  InstallmentFacts,
  InstallmentTier,
  TIER_TERMS,
  absorbFromEnd,
  assessEligibility,
  daysPastDue,
  dueDates,
  quoteAll,
  quotePlan,
  reminderDue,
} from './installment-plan';

/**
 * «قسّطيها», as arithmetic — no database, no clock.
 */

const syp = (amount: number | string) => Money.of(amount, Currency.SYP);
const usd = (amount: number | string) => Money.of(amount, Currency.USD);

const GOOD: InstallmentFacts = {
  isGuest: false,
  phoneVerified: true,
  accountAgeDays: 120,
  deliveredParcels: 3,
  refusedParcels: 0,
  openDisputes: 0,
  openPlans: 0,
  hasDefaulted: false,
  hasOverdue: false,
  latePayments: 0,
};

// ── Eligibility ─────────────────────────────────────────────────────────────

test('a customer with a short clean record gets the standard terms', () => {
  assert.deepEqual(assessEligibility(GOOD), {
    eligible: true,
    tier: InstallmentTier.STANDARD,
  });
});

test('a long clean record earns the trusted terms', () => {
  assert.deepEqual(assessEligibility({ ...GOOD, deliveredParcels: 6 }), {
    eligible: true,
    tier: InstallmentTier.TRUSTED,
  });
});

test('one late instalment is enough to keep her on standard terms', () => {
  const result = assessEligibility({
    ...GOOD,
    deliveredParcels: 10,
    latePayments: 1,
  });
  assert.deepEqual(result, { eligible: true, tier: InstallmentTier.STANDARD });
});

test('the reason shown is the first one she can act on', () => {
  // A guest is told to sign in, not that her phone is unverified.
  assert.deepEqual(
    assessEligibility({ ...GOOD, isGuest: true, phoneVerified: false }),
    { eligible: false, reason: IneligibleReason.GUEST },
  );
  assert.deepEqual(
    assessEligibility({ ...GOOD, phoneVerified: false, hasOverdue: true }),
    { eligible: false, reason: IneligibleReason.PHONE_UNVERIFIED },
  );
});

test('every disqualifier is honoured', () => {
  const cases: [Partial<InstallmentFacts>, IneligibleReason][] = [
    [{ hasDefaulted: true }, IneligibleReason.DEFAULTED],
    [{ hasOverdue: true }, IneligibleReason.OVERDUE],
    [{ openDisputes: 1 }, IneligibleReason.OPEN_DISPUTE],
    [{ refusedParcels: 2 }, IneligibleReason.REFUSED_PARCELS],
    [{ deliveredParcels: 1 }, IneligibleReason.NOT_ENOUGH_HISTORY],
    [{ accountAgeDays: 3 }, IneligibleReason.NOT_ENOUGH_HISTORY],
    [{ openPlans: 2 }, IneligibleReason.TOO_MANY_PLANS],
  ];
  for (const [override, reason] of cases) {
    assert.deepEqual(assessEligibility({ ...GOOD, ...override }), {
      eligible: false,
      reason,
    });
  }
});

// ── The split ───────────────────────────────────────────────────────────────

test('the parts add back to the total exactly — no fee anywhere', () => {
  for (const total of [syp(1_000_000), syp(987_650), usd('99.99'), usd(250)]) {
    for (const quote of quoteAll(total, TIER_TERMS[InstallmentTier.STANDARD])) {
      const sum = quote.installments.reduce(
        (acc, part) => acc.plus(part),
        quote.downPayment,
      );
      assert.ok(sum.equals(total), `${total.toString()} / ${quote.count}`);
      assert.ok(quote.financed.equals(total.minus(quote.downPayment)));
      assert.equal(quote.installments.length, quote.count);
    }
  }
});

test('SYP figures are whole tens: no 33,333.33 on her screen', () => {
  const quote = quotePlan(
    syp(1_000_000),
    3,
    TIER_TERMS[InstallmentTier.STANDARD],
  )!;
  assert.equal(quote.downPayment.toJSON().amount, '400000.0000');
  for (const part of quote.installments) {
    assert.ok(part.toUnsafeNumber() % 10 === 0, part.toString());
  }
  // 600,000 over three: 200,000 each.
  assert.deepEqual(
    quote.installments.map((part) => part.toUnsafeNumber()),
    [200_000, 200_000, 200_000],
  );
});

test('the trusted down payment is a quarter', () => {
  const quote = quotePlan(usd(200), 4, TIER_TERMS[InstallmentTier.TRUSTED])!;
  assert.equal(quote.downPayment.toUnsafeNumber(), 50);
  assert.deepEqual(
    quote.installments.map((part) => part.toUnsafeNumber()),
    [37.5, 37.5, 37.5, 37.5],
  );
});

test('a total too small to split leaves that count off the menu', () => {
  // 30 SYP: down payment 20 (rounded up), 10 left — cannot be four instalments
  // of whole tens.
  const quotes = quoteAll(syp(30), TIER_TERMS[InstallmentTier.STANDARD]);
  assert.ok(quotes.every((quote) => quote.count < 4));
});

// ── The calendar ────────────────────────────────────────────────────────────

test('instalments fall due a month apart from activation', () => {
  const start = new Date('2026-11-01T10:00:00Z');
  const dates = dueDates(start, 3, 30);
  assert.deepEqual(
    dates.map((date) => date.toISOString()),
    [
      '2026-12-01T10:00:00.000Z',
      '2026-12-31T10:00:00.000Z',
      '2027-01-30T10:00:00.000Z',
    ],
  );
  assert.equal(daysPastDue(dates[0], new Date('2026-12-04T11:00:00Z')), 3);
  assert.equal(daysPastDue(dates[0], new Date('2026-11-29T09:00:00Z')), -3);
});

test('reminders: the latest mark reached, once', () => {
  assert.equal(reminderDue(-5, null), null);
  assert.equal(reminderDue(-2, null), -2);
  assert.equal(reminderDue(-1, -2), null);
  assert.equal(reminderDue(0, -2), 0);
  // An instance that slept from day −2 to day 8 sends one reminder, not three.
  assert.equal(reminderDue(8, -2), 7);
  assert.equal(reminderDue(9, 7), null);
});

// ── Relief ──────────────────────────────────────────────────────────────────

test('a cancellation shrinks the schedule from the far end', () => {
  const { amounts, leftover } = absorbFromEnd(
    [usd(30), usd(30), usd(30)],
    usd(45),
  );
  assert.deepEqual(
    amounts.map((part) => part.toUnsafeNumber()),
    [30, 15, 0],
  );
  assert.ok(leftover.isZero());
});

test('relief larger than the debt reports what is left to refund', () => {
  const { amounts, leftover } = absorbFromEnd([usd(10), usd(10)], usd(25));
  assert.deepEqual(amounts.map((part) => part.toUnsafeNumber()), [0, 0]);
  assert.equal(leftover.toUnsafeNumber(), 5);
});
