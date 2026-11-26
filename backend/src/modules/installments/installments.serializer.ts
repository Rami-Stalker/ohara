import { InstallmentStatus } from '@prisma/client';
import { Money } from '../../common/money';
import { PlanQuote, daysPastDue } from './installment-plan';
import { InstallmentQuote, PlanWithInstallments } from './installments.service';

const amount = (money: Money) => money.toJSON();

export function serializeQuote(plan: PlanQuote) {
  return {
    count: plan.count,
    interval_days: plan.intervalDays,
    total: amount(plan.total),
    down_payment: amount(plan.downPayment),
    financed: amount(plan.financed),
    installments: plan.installments.map(amount),
  };
}

export function serializeInstallmentQuote(quote: InstallmentQuote) {
  return {
    eligible: quote.eligible,
    reason: quote.reason,
    reason_code: quote.reasonCode,
    tier: quote.tier,
    max_total: quote.maxTotal ? amount(quote.maxTotal) : null,
    plans: quote.plans.map(serializeQuote),
  };
}

/**
 * A plan as she reads it: what is paid, what is left, and the next date.
 * `overdue` is computed here rather than stored, so it is never stale.
 */
export function serializePlan(plan: PlanWithInstallments, now = new Date()) {
  const currency = plan.currency;
  const of = (value: { toString(): string }) => Money.of(value.toString(), currency);
  const zero = Money.zero(currency);
  const paid = plan.installments
    .filter((row) => row.status === InstallmentStatus.PAID)
    .reduce((sum, row) => sum.plus(of(row.amount)), zero);
  const outstanding = plan.installments
    .filter(
      (row) =>
        row.status === InstallmentStatus.DUE ||
        row.status === InstallmentStatus.SUBMITTED,
    )
    .reduce((sum, row) => sum.plus(of(row.amount)), zero);
  const next = plan.installments.find(
    (row) => row.status === InstallmentStatus.DUE,
  );

  return {
    id: plan.id,
    order_id: plan.orderId,
    order_number: plan.order?.number ?? null,
    status: plan.status.toLowerCase(),
    total: amount(of(plan.totalAmount)),
    down_payment: amount(of(plan.downPaymentAmount)),
    financed: amount(of(plan.financedAmount)),
    paid_installments: amount(paid),
    outstanding: amount(outstanding),
    installment_count: plan.installmentCount,
    interval_days: plan.intervalDays,
    next_installment_id: next?.id ?? null,
    next_due_at: next?.dueAt?.toISOString() ?? null,
    activated_at: plan.activatedAt?.toISOString() ?? null,
    completed_at: plan.completedAt?.toISOString() ?? null,
    created_at: plan.createdAt.toISOString(),
    installments: plan.installments.map((row) => ({
      id: row.id,
      sequence: row.sequence,
      amount: amount(of(row.amount)),
      status: row.status.toLowerCase(),
      due_at: row.dueAt?.toISOString() ?? null,
      overdue:
        row.status === InstallmentStatus.DUE &&
        row.dueAt != null &&
        daysPastDue(row.dueAt, now) > 0,
      method: row.method?.toLowerCase() ?? null,
      reference: row.reference,
      rejection_reason: row.rejectionReason,
      paid_at: row.paidAt?.toISOString() ?? null,
    })),
  };
}
