import { Currency, RoundingPolicy } from '@prisma/client';
import { Money, SYP_ROUNDING } from '../../common/money';

/**
 * «قسّطيها» — the arithmetic, with no database in sight.
 *
 * Everything here is a pure function of its inputs so the rules a customer is
 * quoted on the product page, the rules checkout enforces and the rules the
 * schedule is written with are provably the same rules.
 */

/** How many instalments she may split the rest into, after the down payment. */
export const INSTALLMENT_COUNTS = [2, 3, 4] as const;
export type InstallmentCount = (typeof INSTALLMENT_COUNTS)[number];

/** A month between instalments — salaries in Syria are monthly. */
export const INSTALLMENT_INTERVAL_DAYS = 30;

/**
 * Reminder marks, in days relative to the due date. Two days before, on the
 * day, and twice after. Never more often: an instalment reminder that nags is
 * a reason to uninstall, and the platform's remedy for a late payment is the
 * default rule below, not pressure.
 */
export const REMINDER_DAYS = [-2, 0, 3, 7] as const;

/** Days past due after which the plan defaults and collection is manual. */
export const DEFAULT_AFTER_DAYS = 14;

/**
 * The two levels of trust a plan can be offered at.
 *
 * The down payment is the platform's protection: what she pays before
 * anything ships is money that cannot go missing. A longer record earns a
 * smaller one and a higher ceiling.
 */
export enum InstallmentTier {
  STANDARD = 'standard',
  TRUSTED = 'trusted',
}

export interface TierTerms {
  /** Basis points of the order total paid up front. */
  readonly downPaymentBps: number;
  /** The largest order total, in USD, a plan may finance. */
  readonly maxOrderUsd: number;
}

export const TIER_TERMS: Readonly<Record<InstallmentTier, TierTerms>> =
  Object.freeze({
    [InstallmentTier.STANDARD]: { downPaymentBps: 4000, maxOrderUsd: 150 },
    [InstallmentTier.TRUSTED]: { downPaymentBps: 2500, maxOrderUsd: 400 },
  });

/** The smallest order worth splitting — below it the instalments are crumbs. */
export const MIN_ORDER_USD = 20;

/** What the eligibility check reads about her. */
export interface InstallmentFacts {
  readonly isGuest: boolean;
  readonly phoneVerified: boolean;
  readonly accountAgeDays: number;
  readonly deliveredParcels: number;
  readonly refusedParcels: number;
  readonly openDisputes: number;
  /** Plans neither completed nor cancelled. */
  readonly openPlans: number;
  readonly hasDefaulted: boolean;
  /** Any unpaid instalment past its due date, on any plan. */
  readonly hasOverdue: boolean;
  /** Instalments ever paid after their due date. */
  readonly latePayments: number;
}

export enum IneligibleReason {
  GUEST = 'GUEST',
  PHONE_UNVERIFIED = 'PHONE_UNVERIFIED',
  NOT_ENOUGH_HISTORY = 'NOT_ENOUGH_HISTORY',
  REFUSED_PARCELS = 'REFUSED_PARCELS',
  OPEN_DISPUTE = 'OPEN_DISPUTE',
  DEFAULTED = 'DEFAULTED',
  OVERDUE = 'OVERDUE',
  TOO_MANY_PLANS = 'TOO_MANY_PLANS',
}

/** Arabic, in the app's voice — shown as-is under the disabled option. */
export const INELIGIBLE_COPY: Readonly<Record<IneligibleReason, string>> =
  Object.freeze({
    [IneligibleReason.GUEST]: 'سجّلي الدخول حتى تقدري تقسّطي طلبكِ.',
    [IneligibleReason.PHONE_UNVERIFIED]: 'أكّدي رقم موبايلكِ أولاً لتفعيل التقسيط.',
    [IneligibleReason.NOT_ENOUGH_HISTORY]:
      'التقسيط بيتفعّل بعد أول طلبين يوصلوكِ بنجاح.',
    [IneligibleReason.REFUSED_PARCELS]:
      'التقسيط غير متاح حالياً بسبب طلبات سابقة رُفض استلامها.',
    [IneligibleReason.OPEN_DISPUTE]: 'التقسيط متوقف لحين حلّ النزاع المفتوح.',
    [IneligibleReason.DEFAULTED]:
      'التقسيط متوقف بسبب خطة سابقة لم تُسدّد. تواصلي مع الدعم.',
    [IneligibleReason.OVERDUE]: 'عندكِ قسط متأخر — سدّديه حتى تقدري تقسّطي من جديد.',
    [IneligibleReason.TOO_MANY_PLANS]:
      'عندكِ خطتا تقسيط مفتوحتان. كمّلي وحدة منهن أولاً.',
  });

export const MIN_ACCOUNT_AGE_DAYS = 14;
export const MIN_DELIVERED_PARCELS = 2;
export const TRUSTED_DELIVERED_PARCELS = 6;
export const MAX_OPEN_PLANS = 2;

export type Eligibility =
  | { readonly eligible: true; readonly tier: InstallmentTier }
  | { readonly eligible: false; readonly reason: IneligibleReason };

/**
 * Whether she may split a basket, and on which terms.
 *
 * Ordered so the reason she is shown is the one she can act on first: sign
 * in, then verify, then build a history — never "you have a defaulted plan"
 * to a woman who has not signed in.
 */
export function assessEligibility(facts: InstallmentFacts): Eligibility {
  const no = (reason: IneligibleReason): Eligibility => ({
    eligible: false,
    reason,
  });
  if (facts.isGuest) return no(IneligibleReason.GUEST);
  if (!facts.phoneVerified) return no(IneligibleReason.PHONE_UNVERIFIED);
  if (facts.hasDefaulted) return no(IneligibleReason.DEFAULTED);
  if (facts.hasOverdue) return no(IneligibleReason.OVERDUE);
  if (facts.openDisputes > 0) return no(IneligibleReason.OPEN_DISPUTE);
  if (facts.refusedParcels >= 2) return no(IneligibleReason.REFUSED_PARCELS);
  if (
    facts.deliveredParcels < MIN_DELIVERED_PARCELS ||
    facts.accountAgeDays < MIN_ACCOUNT_AGE_DAYS
  ) {
    return no(IneligibleReason.NOT_ENOUGH_HISTORY);
  }
  if (facts.openPlans >= MAX_OPEN_PLANS) {
    return no(IneligibleReason.TOO_MANY_PLANS);
  }

  const trusted =
    facts.deliveredParcels >= TRUSTED_DELIVERED_PARCELS &&
    facts.refusedParcels === 0 &&
    facts.latePayments === 0;
  return {
    eligible: true,
    tier: trusted ? InstallmentTier.TRUSTED : InstallmentTier.STANDARD,
  };
}

function roundingFor(currency: Currency): RoundingPolicy {
  return currency === Currency.SYP ? SYP_ROUNDING : RoundingPolicy.NONE;
}

export interface PlanQuote {
  readonly count: InstallmentCount;
  readonly total: Money;
  readonly downPayment: Money;
  readonly financed: Money;
  /** One amount per instalment, in order; they sum to `financed` exactly. */
  readonly installments: readonly Money[];
  readonly intervalDays: number;
}

/**
 * The split of one total into a down payment and `count` instalments.
 *
 * The down payment rounds *up* to the currency's step and every instalment
 * but the last rounds up too, so she never sees a figure like 33,333.33 SYP.
 * The last instalment takes whatever is left, which is what makes the parts
 * add back to the total to the last unit — there is no fee hiding anywhere.
 *
 * Returns null when the total is too small to split this many ways without an
 * instalment of zero.
 */
export function quotePlan(
  total: Money,
  count: InstallmentCount,
  terms: TierTerms,
): PlanQuote | null {
  const policy = roundingFor(total.currency);
  const downPayment = total
    .percentBps(terms.downPaymentBps)
    .roundUp(policy)
    .quantize();
  const financed = total.minus(downPayment);
  if (!financed.greaterThan(Money.zero(total.currency))) return null;

  const share = financed.dividedBy(count).roundUp(policy).quantize();
  const installments: Money[] = [];
  let remaining = financed;
  for (let index = 0; index < count - 1; index += 1) {
    installments.push(share);
    remaining = remaining.minus(share);
  }
  if (!remaining.greaterThan(Money.zero(total.currency))) return null;
  installments.push(remaining.quantize());

  return {
    count,
    total,
    downPayment,
    financed,
    installments,
    intervalDays: INSTALLMENT_INTERVAL_DAYS,
  };
}

/** Every split on offer for a total — the counts that produce a valid plan. */
export function quoteAll(total: Money, terms: TierTerms): PlanQuote[] {
  return INSTALLMENT_COUNTS.map((count) => quotePlan(total, count, terms)).filter(
    (quote): quote is PlanQuote => quote !== null,
  );
}

/** Due dates, counted from the moment the down payment cleared. */
export function dueDates(
  activatedAt: Date,
  count: number,
  intervalDays: number,
): Date[] {
  return Array.from(
    { length: count },
    (_, index) =>
      new Date(activatedAt.getTime() + (index + 1) * intervalDays * 86_400_000),
  );
}

/** Whole days from `due` to `now`; negative before the due date. */
export function daysPastDue(due: Date, now: Date): number {
  return Math.floor((now.getTime() - due.getTime()) / 86_400_000);
}

/**
 * The reminder mark that is due now and not yet sent, if any.
 *
 * Only the latest mark reached is returned, so an instance that slept through
 * two marks sends one reminder, not a burst.
 */
export function reminderDue(
  daysRelative: number,
  lastSent: number | null,
): number | null {
  const reached = REMINDER_DAYS.filter((mark) => mark <= daysRelative);
  if (reached.length === 0) return null;
  const mark = reached[reached.length - 1];
  if (lastSent !== null && lastSent >= mark) return null;
  return mark;
}

/**
 * Takes `amount` off a schedule, starting from the last instalment.
 *
 * Used when a cancellation or a return shrinks what she owes: the soonest
 * instalments are the ones she has planned around, so the relief lands at the
 * far end. Returns the new amount for each instalment in input order, plus
 * whatever could not be absorbed (more than was outstanding).
 */
export function absorbFromEnd(
  outstanding: readonly Money[],
  amount: Money,
): { amounts: Money[]; leftover: Money } {
  const amounts = [...outstanding];
  let left = amount;
  for (let index = amounts.length - 1; index >= 0; index -= 1) {
    if (!left.greaterThan(Money.zero(amount.currency))) break;
    const take = left.lessThan(amounts[index]) ? left : amounts[index];
    amounts[index] = amounts[index].minus(take);
    left = left.minus(take);
  }
  return { amounts, leftover: left };
}
