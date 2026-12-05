import {
  BadRequestException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import {
  Currency,
  DeliveryFailureReason,
  DisputeStatus,
  Installment,
  InstallmentPlan,
  InstallmentPlanStatus,
  InstallmentStatus,
  JournalEntryType,
  LedgerAccountCode,
  LedgerDirection,
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  OrderStatus,
  PaymentMethodType,
  Prisma,
  ShipmentStatus,
} from '@prisma/client';
import { Money } from '../../common/money';
import { PaymentRail, railOf } from '../../common/payments/payment-rails';
import { PrismaService } from '../../prisma/prisma.service';
import { LedgerService, PostingLine } from '../ledger/ledger.service';
import { WalletService } from '../ledger/wallet.service';
import { NotificationsService } from '../notifications/notifications.service';
import { ExchangeRateService } from '../pricing/exchange-rate.service';
import {
  DEFAULT_AFTER_DAYS,
  Eligibility,
  INELIGIBLE_COPY,
  INSTALLMENT_COUNTS,
  InstallmentCount,
  InstallmentFacts,
  MIN_ORDER_USD,
  PlanQuote,
  TIER_TERMS,
  absorbFromEnd,
  assessEligibility,
  daysPastDue,
  dueDates,
  quoteAll,
  quotePlan,
  reminderDue,
} from './installment-plan';

type Tx = Prisma.TransactionClient;

export type PlanWithInstallments = InstallmentPlan & {
  installments: Installment[];
  order?: { number: string } | null;
};

/** Statuses an instalment still counts as owed in. */
const UNPAID: readonly InstallmentStatus[] = [
  InstallmentStatus.DUE,
  InstallmentStatus.SUBMITTED,
];

/** Plans that still hold a claim on her — they block a third. */
const OPEN_PLANS: readonly InstallmentPlanStatus[] = [
  InstallmentPlanStatus.AWAITING_DOWN_PAYMENT,
  InstallmentPlanStatus.ACTIVE,
];

/** The rails an instalment itself can be paid on. */
const INSTALLMENT_RAILS: readonly PaymentMethodType[] = [
  PaymentMethodType.PLATFORM_WALLET,
  PaymentMethodType.BANK_TRANSFER,
  PaymentMethodType.HAWALA,
];

export interface InstallmentQuote {
  readonly eligible: boolean;
  readonly reason: string | null;
  readonly reasonCode: string | null;
  readonly tier: string | null;
  readonly plans: readonly PlanQuote[];
  /** Set when she qualifies but this basket is above her ceiling. */
  readonly maxTotal: Money | null;
}

/**
 * «قسّطيها» — a down payment at checkout, the rest in monthly instalments,
 * without interest or fees.
 *
 * ## How the money is booked
 *
 * The order's `Payment` is the down payment and nothing more, so every
 * existing rail, confirmation path and refund rule applies to it unchanged.
 * When it clears (`activate`, called from `CheckoutService.confirm` in the same
 * transaction) the platform advances the rest:
 *
 *     Dr CUSTOMER_INSTALLMENT_RECEIVABLE (her)   financed
 *     Cr <the account the payment rail settles through>   financed
 *
 * which is precisely the shape the order would have had if she had paid the
 * whole total on that rail — so settlement, commission and the seller's payout
 * run exactly as for any prepaid order. The seller is never exposed to the
 * instalments. Each instalment then discharges the receivable:
 *
 *     Dr PLATFORM_CASH (transfer) or CUSTOMER_WALLET (wallet)
 *     Cr CUSTOMER_INSTALLMENT_RECEIVABLE (her)
 *
 * A cancellation or a return first forgives what she still owes and refunds
 * only the remainder (`divertRefund`), so she is never refunded money she has
 * not paid yet.
 *
 * ## What is deliberately absent
 *
 * Interest, late fees and automatic debits. A late instalment earns reminders,
 * then a default that stops further plans and hands collection to a person.
 */
@Injectable()
export class InstallmentsService {
  private readonly logger = new Logger(InstallmentsService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly ledger: LedgerService,
    private readonly wallets: WalletService,
    private readonly notifications: NotificationsService,
    private readonly rates: ExchangeRateService,
  ) {}

  // ── Eligibility and quotes ──────────────────────────────────────────────

  /** What the eligibility rules read about her, in one round-trip. */
  async facts(userId: string | null): Promise<InstallmentFacts> {
    if (!userId) {
      return {
        isGuest: true,
        phoneVerified: false,
        accountAgeDays: 0,
        deliveredParcels: 0,
        refusedParcels: 0,
        openDisputes: 0,
        openPlans: 0,
        hasDefaulted: false,
        hasOverdue: false,
        latePayments: 0,
      };
    }
    const now = new Date();
    const yearAgo = new Date(now.getTime() - 365 * 86_400_000);
    const parcels = (where: Prisma.ShipmentWhereInput) =>
      this.prisma.shipment.count({
        where: {
          ...where,
          createdAt: { gte: yearAgo },
          sellerOrder: { order: { userId } },
        },
      });

    const [
      user,
      delivered,
      refused,
      openDisputes,
      openPlans,
      defaulted,
      overdue,
      late,
    ] = await Promise.all([
      this.prisma.user.findUnique({
        where: { id: userId },
        select: { createdAt: true, phoneVerifiedAt: true },
      }),
      parcels({ status: ShipmentStatus.DELIVERED, failureReason: null }),
      parcels({ failureReason: DeliveryFailureReason.CUSTOMER_REFUSED }),
      this.prisma.dispute.count({
        where: {
          sellerOrder: { order: { userId } },
          status: {
            in: [
              DisputeStatus.OPEN,
              DisputeStatus.UNDER_REVIEW,
              DisputeStatus.ESCALATED,
              DisputeStatus.APPEALED,
            ],
          },
        },
      }),
      this.prisma.installmentPlan.count({
        where: { userId, status: { in: [...OPEN_PLANS] } },
      }),
      this.prisma.installmentPlan.count({
        where: { userId, status: InstallmentPlanStatus.DEFAULTED },
      }),
      this.prisma.installment.count({
        where: {
          plan: { userId, status: InstallmentPlanStatus.ACTIVE },
          status: { in: [...UNPAID] },
          dueAt: { lt: now },
        },
      }),
      this.prisma.$queryRaw<{ count: bigint }[]>`
        SELECT COUNT(*)::bigint AS count
          FROM installments i
          JOIN installment_plans p ON p.id = i.plan_id
         WHERE p.user_id = ${userId}::uuid
           AND i.status = 'PAID'
           AND i.paid_at > i.due_at + interval '1 day'`,
    ]);

    return {
      isGuest: false,
      phoneVerified: user?.phoneVerifiedAt != null,
      accountAgeDays: user
        ? Math.floor((now.getTime() - user.createdAt.getTime()) / 86_400_000)
        : 0,
      deliveredParcels: delivered,
      refusedParcels: refused,
      openDisputes,
      openPlans,
      hasDefaulted: defaulted > 0,
      hasOverdue: overdue > 0,
      latePayments: Number(late[0]?.count ?? 0),
    };
  }

  async eligibility(userId: string | null): Promise<Eligibility> {
    return assessEligibility(await this.facts(userId));
  }

  /**
   * What she would be offered for this total — the checkout's option and the
   * product page's «أو قسّطيها على 3 دفعات».
   */
  async quote(userId: string | null, total: Money): Promise<InstallmentQuote> {
    const eligibility = await this.eligibility(userId);
    if (!eligibility.eligible) {
      return {
        eligible: false,
        reason: INELIGIBLE_COPY[eligibility.reason],
        reasonCode: eligibility.reason,
        tier: null,
        plans: [],
        maxTotal: null,
      };
    }
    const terms = TIER_TERMS[eligibility.tier];
    const usd = await this.toUsd(total);
    const maxTotal = await this.fromUsd(terms.maxOrderUsd, total.currency);
    if (usd.toUnsafeNumber() > terms.maxOrderUsd) {
      return {
        eligible: false,
        reason: `التقسيط متاح للطلبات حتى ${maxTotal.toString()}.`,
        reasonCode: 'ABOVE_LIMIT',
        tier: eligibility.tier,
        plans: [],
        maxTotal,
      };
    }
    if (usd.toUnsafeNumber() < MIN_ORDER_USD) {
      return {
        eligible: false,
        reason: 'المبلغ صغير على التقسيط.',
        reasonCode: 'BELOW_MINIMUM',
        tier: eligibility.tier,
        plans: [],
        maxTotal,
      };
    }
    return {
      eligible: true,
      reason: null,
      reasonCode: null,
      tier: eligibility.tier,
      plans: quoteAll(total, terms),
      maxTotal,
    };
  }

  /**
   * Checkout's gate: the plan she picked, re-derived from today's facts.
   *
   * Never trusts a figure from the phone — the quote she saw may be an hour
   * old, and the order total is recomputed by checkout anyway.
   */
  async prepareForCheckout(input: {
    userId: string | null;
    total: Money;
    count: number;
    method: PaymentMethodType;
  }): Promise<PlanQuote> {
    if (!input.userId) {
      throw new BadRequestException({
        code: 'INSTALLMENTS_REQUIRE_ACCOUNT',
        message: INELIGIBLE_COPY.GUEST,
      });
    }
    if (!(INSTALLMENT_COUNTS as readonly number[]).includes(input.count)) {
      throw new BadRequestException('Unsupported instalment count');
    }
    if (railOf(input.method) === PaymentRail.CASH) {
      // The down payment is what makes delivery safe; collected at the door
      // it would arrive with the goods it was meant to protect.
      throw new BadRequestException({
        code: 'INSTALLMENTS_NEED_PREPAYMENT',
        message: 'الدفعة الأولى بتندفع قبل الشحن — اختاري المحفظة أو حوالة.',
      });
    }
    const quote = await this.quote(input.userId, input.total);
    const plan = quote.plans.find((candidate) => candidate.count === input.count);
    if (!quote.eligible || !plan) {
      throw new BadRequestException({
        code: quote.reasonCode ?? 'INSTALLMENTS_UNAVAILABLE',
        message: quote.reason ?? 'التقسيط غير متاح لهذا الطلب.',
      });
    }
    return plan;
  }

  /** Written in checkout's transaction, beside the order it splits. */
  async createPlan(
    tx: Tx,
    input: { orderId: string; userId: string; quote: PlanQuote },
  ): Promise<InstallmentPlan> {
    const { quote } = input;
    return tx.installmentPlan.create({
      data: {
        orderId: input.orderId,
        userId: input.userId,
        currency: quote.total.currency,
        totalAmount: quote.total.toPrisma(),
        downPaymentAmount: quote.downPayment.toPrisma(),
        financedAmount: quote.financed.toPrisma(),
        installmentCount: quote.count,
        intervalDays: quote.intervalDays,
        installments: {
          create: quote.installments.map((amount, index) => ({
            sequence: index + 1,
            amount: amount.toPrisma(),
          })),
        },
      },
    });
  }

  // ── Activation ──────────────────────────────────────────────────────────

  /**
   * The down payment cleared: book the advance and start the clock.
   *
   * Called from `CheckoutService.confirm` inside its transaction, so an order
   * can never be confirmed with its plan left waiting, nor a plan activated for
   * an order that did not go ahead. A no-op for an order without a plan, and
   * for a plan already activated — confirmation is itself idempotent.
   */
  async activate(tx: Tx, orderId: string, now = new Date()): Promise<void> {
    const plan = await tx.installmentPlan.findUnique({
      where: { orderId },
      include: {
        installments: { orderBy: { sequence: 'asc' } },
        order: {
          select: { number: true, payment: { select: { method: true } } },
        },
      },
    });
    if (!plan || plan.status !== InstallmentPlanStatus.AWAITING_DOWN_PAYMENT) {
      return;
    }
    const claimed = await tx.installmentPlan.updateMany({
      where: { id: plan.id, status: InstallmentPlanStatus.AWAITING_DOWN_PAYMENT },
      data: { status: InstallmentPlanStatus.ACTIVE, activatedAt: now },
    });
    if (claimed.count === 0) return;

    const dates = dueDates(now, plan.installments.length, plan.intervalDays);
    for (const [index, installment] of plan.installments.entries()) {
      await tx.installment.update({
        where: { id: installment.id },
        data: { dueAt: dates[index] },
      });
    }

    const financed = Money.of(plan.financedAmount, plan.currency);
    const method = plan.order.payment?.method ?? PaymentMethodType.PLATFORM_WALLET;
    await this.ledger.post(
      {
        type: JournalEntryType.INSTALLMENT_FINANCED,
        reference: `installment-financed:${plan.id}`,
        description: `Instalment advance — ${plan.order.number}`,
        orderId,
        lines: [
          {
            account: {
              code: LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
              ownerId: plan.userId,
            },
            direction: LedgerDirection.DEBIT,
            amount: financed,
            memo: `${plan.installmentCount} instalments owed`,
          },
          {
            account: { code: this.settlementAccountFor(method) },
            direction: LedgerDirection.CREDIT,
            amount: financed,
            memo: 'Advanced so the order settles as fully prepaid',
          },
        ],
        metadata: { plan_id: plan.id } as Prisma.InputJsonValue,
      },
      tx,
    );
  }

  /**
   * The account settlement will debit for this rail — the same one
   * `CommissionsService.collectionAccount` names, so the advance and the
   * settlement meet in one place and cancel.
   */
  private settlementAccountFor(method: PaymentMethodType): LedgerAccountCode {
    const rail = railOf(method);
    if (rail === PaymentRail.ONLINE || rail === PaymentRail.MANUAL) {
      return LedgerAccountCode.GATEWAY_RECEIVABLE;
    }
    return LedgerAccountCode.PLATFORM_CASH;
  }

  // ── Reading ─────────────────────────────────────────────────────────────

  async list(userId: string): Promise<PlanWithInstallments[]> {
    return this.prisma.installmentPlan.findMany({
      where: { userId },
      include: {
        installments: { orderBy: { sequence: 'asc' } },
        order: { select: { number: true } },
      },
      orderBy: { createdAt: 'desc' },
      take: 50,
    });
  }

  async detail(userId: string, planId: string): Promise<PlanWithInstallments> {
    const plan = await this.prisma.installmentPlan.findUnique({
      where: { id: planId },
      include: {
        installments: { orderBy: { sequence: 'asc' } },
        order: { select: { number: true } },
      },
    });
    if (!plan || plan.userId !== userId) {
      throw new NotFoundException('Instalment plan not found');
    }
    return plan;
  }

  async forOrder(orderId: string): Promise<PlanWithInstallments | null> {
    return this.prisma.installmentPlan.findUnique({
      where: { orderId },
      include: {
        installments: { orderBy: { sequence: 'asc' } },
        order: { select: { number: true } },
      },
    });
  }

  // ── Paying ──────────────────────────────────────────────────────────────

  /**
   * Pays one instalment.
   *
   * From the wallet it settles on the spot. By transfer or hawala she sends
   * the reference and finance matches it, exactly as for an order payment —
   * until then the instalment reads «قيد المراجعة» and is not overdue.
   */
  async pay(
    userId: string,
    installmentId: string,
    input: { method: PaymentMethodType; reference?: string },
  ): Promise<PlanWithInstallments> {
    const installment = await this.prisma.installment.findUnique({
      where: { id: installmentId },
      include: { plan: { include: { order: { select: { number: true } } } } },
    });
    if (!installment || installment.plan.userId !== userId) {
      throw new NotFoundException('Instalment not found');
    }
    if (installment.plan.status !== InstallmentPlanStatus.ACTIVE &&
        installment.plan.status !== InstallmentPlanStatus.DEFAULTED) {
      throw new BadRequestException('This plan is not collecting payments');
    }
    if (installment.status === InstallmentStatus.PAID ||
        installment.status === InstallmentStatus.WAIVED) {
      throw new BadRequestException({
        code: 'INSTALLMENT_SETTLED',
        message: 'هذا القسط مدفوع.',
      });
    }
    if (!INSTALLMENT_RAILS.includes(input.method)) {
      throw new BadRequestException({
        code: 'INSTALLMENT_RAIL_UNSUPPORTED',
        message: 'ادفعي القسط من المحفظة أو بحوالة بنكية أو حوالة.',
      });
    }

    if (input.method === PaymentMethodType.PLATFORM_WALLET) {
      // Checked first so she is told plainly; the spend below re-checks under
      // the wallet's row lock, which is the real guard.
      const amount = Money.of(installment.amount, installment.plan.currency);
      const available = await this.wallets.balanceOf(userId, amount.currency);
      if (available.lessThan(amount)) {
        throw new BadRequestException({
          code: 'INSUFFICIENT_WALLET_BALANCE',
          message: 'رصيد محفظتكِ ما بيكفي لهذا القسط.',
        });
      }
      await this.prisma.$transaction(async (tx) => {
        const claimed = await tx.installment.updateMany({
          where: { id: installmentId, status: { in: [...UNPAID] } },
          data: {
            status: InstallmentStatus.PAID,
            method: PaymentMethodType.PLATFORM_WALLET,
            reference: null,
            paidAt: new Date(),
            rejectionReason: null,
          },
        });
        if (claimed.count === 0) {
          throw new BadRequestException('This instalment was just paid');
        }
        await this.wallets.spend(
          {
            userId,
            amount,
            reason: `القسط ${installment.sequence} — الطلب ${installment.plan.order.number}`,
            orderId: installment.plan.orderId,
            reference: `installment-paid:${installmentId}`,
            fundedBy: {
              code: LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
              ownerId: userId,
            },
          },
          tx,
        );
        await this.closeIfSettled(tx, installment.planId);
      });
      await this.notify(userId, installment.planId, {
        title: 'وصلنا قسطكِ 💳',
        body: `انخصم القسط ${installment.sequence} من محفظتكِ. شكراً لالتزامكِ!`,
      });
    } else {
      const reference = input.reference?.trim();
      if (!reference) {
        throw new BadRequestException('Send the transfer reference');
      }
      try {
        const claimed = await this.prisma.installment.updateMany({
          where: { id: installmentId, status: InstallmentStatus.DUE },
          data: {
            status: InstallmentStatus.SUBMITTED,
            method: input.method,
            reference,
            submittedAt: new Date(),
            rejectionReason: null,
          },
        });
        if (claimed.count === 0) {
          throw new BadRequestException({
            code: 'INSTALLMENT_UNDER_REVIEW',
            message: 'الحوالة السابقة لهذا القسط قيد المراجعة.',
          });
        }
      } catch (error) {
        if (
          error instanceof Prisma.PrismaClientKnownRequestError &&
          error.code === 'P2002'
        ) {
          throw new BadRequestException({
            code: 'REFERENCE_ALREADY_USED',
            message: 'رقم الحوالة مستخدم من قبل.',
          });
        }
        throw error;
      }
    }

    return this.detail(userId, installment.planId);
  }

  // ── Finance ─────────────────────────────────────────────────────────────

  async pendingTransfers() {
    const rows = await this.prisma.installment.findMany({
      where: { status: InstallmentStatus.SUBMITTED },
      include: {
        plan: {
          select: {
            id: true,
            currency: true,
            userId: true,
            order: {
              select: { number: true, recipientName: true, recipientPhone: true },
            },
          },
        },
      },
      orderBy: { submittedAt: 'asc' },
      take: 200,
    });
    return rows;
  }

  async confirmTransfer(actorId: string, installmentId: string, note?: string) {
    const installment = await this.prisma.installment.findUnique({
      where: { id: installmentId },
      include: { plan: { include: { order: { select: { number: true } } } } },
    });
    if (!installment) throw new NotFoundException('Instalment not found');
    if (installment.status === InstallmentStatus.PAID) return installment;
    if (installment.status !== InstallmentStatus.SUBMITTED) {
      throw new BadRequestException('No transfer is waiting on this instalment');
    }
    const amount = Money.of(installment.amount, installment.plan.currency);

    await this.prisma.$transaction(async (tx) => {
      const claimed = await tx.installment.updateMany({
        where: { id: installmentId, status: InstallmentStatus.SUBMITTED },
        data: {
          status: InstallmentStatus.PAID,
          paidAt: new Date(),
          reviewedById: actorId,
        },
      });
      if (claimed.count === 0) return;
      await this.ledger.post(
        {
          type: JournalEntryType.INSTALLMENT_COLLECTED,
          reference: `installment-paid:${installmentId}`,
          description: `Instalment ${installment.sequence} — ${installment.plan.order.number}`,
          orderId: installment.plan.orderId,
          createdById: actorId,
          lines: [
            {
              account: { code: LedgerAccountCode.PLATFORM_CASH },
              direction: LedgerDirection.DEBIT,
              amount,
              memo: note?.trim() || `Transfer ${installment.reference ?? ''}`.trim(),
            },
            {
              account: {
                code: LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
                ownerId: installment.plan.userId,
              },
              direction: LedgerDirection.CREDIT,
              amount,
            },
          ],
          metadata: {
            installment_id: installmentId,
            method: installment.method,
            reference: installment.reference,
          } as Prisma.InputJsonValue,
        },
        tx,
      );
      await this.closeIfSettled(tx, installment.planId);
    });

    await this.notify(installment.plan.userId, installment.planId, {
      title: 'وصلتنا حوالتكِ ✅',
      body: `تم تأكيد القسط ${installment.sequence} للطلب ${installment.plan.order.number}.`,
    });
    return this.prisma.installment.findUniqueOrThrow({ where: { id: installmentId } });
  }

  async rejectTransfer(actorId: string, installmentId: string, reason: string) {
    const trimmed = reason.trim();
    if (!trimmed) throw new BadRequestException('Give the customer a reason');
    const installment = await this.prisma.installment.findUnique({
      where: { id: installmentId },
      include: { plan: { select: { userId: true } } },
    });
    if (!installment) throw new NotFoundException('Instalment not found');
    const claimed = await this.prisma.installment.updateMany({
      where: { id: installmentId, status: InstallmentStatus.SUBMITTED },
      data: {
        status: InstallmentStatus.DUE,
        // Cleared so she can resend the right one; the unique index on
        // (method, reference) would otherwise refuse her correction.
        reference: null,
        method: null,
        submittedAt: null,
        rejectionReason: trimmed,
        reviewedById: actorId,
      },
    });
    if (claimed.count === 0) {
      throw new BadRequestException('No transfer is waiting on this instalment');
    }
    await this.notify(installment.plan.userId, installment.planId, {
      title: 'ما قدرنا نطابق حوالة القسط',
      body: trimmed,
    });
    return this.prisma.installment.findUniqueOrThrow({ where: { id: installmentId } });
  }

  async adminPlans(status?: InstallmentPlanStatus) {
    return this.prisma.installmentPlan.findMany({
      where: status ? { status } : undefined,
      include: {
        installments: { orderBy: { sequence: 'asc' } },
        order: { select: { number: true } },
        user: { select: { id: true, name: true, phone: true } },
      },
      orderBy: { updatedAt: 'desc' },
      take: 200,
    });
  }

  // ── Refunds ─────────────────────────────────────────────────────────────

  /**
   * Turns part of a refund into forgiveness of what she still owes.
   *
   * A cancelled or returned parcel on an instalment order is refunded in two
   * parts: whatever she has not paid yet is simply no longer owed, and only
   * the rest is real money back to her wallet. Without this she would be
   * refunded the full parcel to her wallet while still owing the instalments
   * for it.
   *
   * `lines` is the refund entry the caller is about to post, with one credit
   * to her wallet; the returned lines move the forgiven part of that credit
   * onto her receivable. Idempotent with the entry: re-running for a
   * reference already posted relieves nothing twice.
   */
  async divertRefund(
    tx: Tx,
    input: {
      orderId: string;
      customerId: string;
      reference: string;
      refund: Money;
      lines: readonly PostingLine[];
    },
  ): Promise<{ lines: PostingLine[]; walletCredit: Money }> {
    const unchanged = { lines: [...input.lines], walletCredit: input.refund };
    const plan = await tx.installmentPlan.findUnique({
      where: { orderId: input.orderId },
      include: { installments: { orderBy: { sequence: 'asc' } } },
    });
    if (
      !plan ||
      (plan.status !== InstallmentPlanStatus.ACTIVE &&
        plan.status !== InstallmentPlanStatus.DEFAULTED)
    ) {
      return unchanged;
    }
    const replay = await tx.journalEntry.findUnique({
      where: { reference: input.reference },
      select: { id: true },
    });
    if (replay) return unchanged;

    const currency = plan.currency;
    const refund = input.refund;
    if (refund.currency !== currency) return unchanged;

    const open = plan.installments.filter((row) => UNPAID.includes(row.status));
    const { amounts } = absorbFromEnd(
      open.map((row) => Money.of(row.amount, currency)),
      refund,
    );
    let absorbed = Money.zero(currency);
    for (const [index, row] of open.entries()) {
      const before = Money.of(row.amount, currency);
      const after = amounts[index];
      if (after.equals(before)) continue;
      absorbed = absorbed.plus(before.minus(after));
      await tx.installment.update({
        where: { id: row.id },
        data: after.isZero()
          ? {
              status: InstallmentStatus.WAIVED,
              amount: after.toPrisma(),
              // A pending transfer for an instalment that no longer exists is
              // finance's to return by hand; the reference stays for that.
            }
          : { amount: after.toPrisma() },
      });
    }
    if (absorbed.isZero()) return unchanged;

    await this.closeIfSettled(tx, plan.id);

    const walletCredit = refund.minus(absorbed);
    const lines: PostingLine[] = [];
    for (const line of input.lines) {
      const isWalletCredit =
        line.account.code === LedgerAccountCode.CUSTOMER_WALLET &&
        line.account.ownerId === input.customerId &&
        line.direction === LedgerDirection.CREDIT;
      if (!isWalletCredit) {
        lines.push(line);
        continue;
      }
      const remaining = line.amount.minus(absorbed);
      if (remaining.greaterThan(Money.zero(currency))) {
        lines.push({ ...line, amount: remaining });
      }
    }
    lines.push({
      account: {
        code: LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
        ownerId: input.customerId,
      },
      direction: LedgerDirection.CREDIT,
      amount: absorbed,
      memo: 'Unpaid instalments forgiven for goods not kept',
    });
    return { lines, walletCredit };
  }

  // ── The daily sweep ─────────────────────────────────────────────────────

  /**
   * Cancels plans whose order never went ahead, sends due reminders, and
   * defaults plans past the grace period. Idempotent: every step is guarded
   * by the state it moves away from.
   */
  async sweep(now = new Date()): Promise<{
    cancelled: number;
    reminded: number;
    defaulted: number;
  }> {
    const dead = await this.prisma.installmentPlan.updateMany({
      where: {
        status: InstallmentPlanStatus.AWAITING_DOWN_PAYMENT,
        order: { status: { in: [OrderStatus.CANCELLED] } },
      },
      data: { status: InstallmentPlanStatus.CANCELLED, cancelledAt: now },
    });

    let reminded = 0;
    let defaulted = 0;
    const open = await this.prisma.installment.findMany({
      where: {
        status: InstallmentStatus.DUE,
        dueAt: { not: null, lte: new Date(now.getTime() + 3 * 86_400_000) },
        plan: { status: InstallmentPlanStatus.ACTIVE },
      },
      include: {
        plan: {
          select: {
            id: true,
            userId: true,
            currency: true,
            order: { select: { number: true } },
          },
        },
      },
      take: 1000,
    });

    for (const row of open) {
      const days = daysPastDue(row.dueAt!, now);
      if (days > DEFAULT_AFTER_DAYS) {
        const moved = await this.prisma.installmentPlan.updateMany({
          where: { id: row.planId, status: InstallmentPlanStatus.ACTIVE },
          data: { status: InstallmentPlanStatus.DEFAULTED, defaultedAt: now },
        });
        if (moved.count > 0) {
          defaulted += 1;
          await this.notify(row.plan.userId, row.planId, {
            title: 'خطة التقسيط متوقفة',
            body: `القسط ${row.sequence} للطلب ${row.plan.order.number} متأخر أكثر من ${DEFAULT_AFTER_DAYS} يوم. سدّديه أو تواصلي مع الدعم حتى نرجّع التقسيط لحسابكِ.`,
          });
        }
        continue;
      }
      const mark = reminderDue(days, row.lastReminderDay);
      if (mark === null) continue;
      const claimed = await this.prisma.installment.updateMany({
        where: {
          id: row.id,
          OR: [{ lastReminderDay: null }, { lastReminderDay: { lt: mark } }],
        },
        data: { lastReminderDay: mark },
      });
      if (claimed.count === 0) continue;
      reminded += 1;
      await this.notify(row.plan.userId, row.planId, reminderCopy(
        mark,
        row.sequence,
        Money.of(row.amount, row.plan.currency),
        row.plan.order.number,
      ));
    }

    return { cancelled: dead.count, reminded, defaulted };
  }

  // ── Internals ───────────────────────────────────────────────────────────

  /** Completes the plan once nothing is left owing. */
  private async closeIfSettled(tx: Tx, planId: string): Promise<void> {
    const owing = await tx.installment.count({
      where: { planId, status: { in: [...UNPAID] } },
    });
    if (owing > 0) return;
    await tx.installmentPlan.updateMany({
      where: {
        id: planId,
        status: {
          in: [InstallmentPlanStatus.ACTIVE, InstallmentPlanStatus.DEFAULTED],
        },
      },
      data: { status: InstallmentPlanStatus.COMPLETED, completedAt: new Date() },
    });
  }

  private async toUsd(amount: Money): Promise<Money> {
    if (amount.currency === Currency.USD) return amount;
    const rate = await this.rates.current(amount.currency, Currency.USD);
    return this.rates.convert(amount, Currency.USD, rate);
  }

  private async fromUsd(usd: number, currency: Currency): Promise<Money> {
    const amount = Money.of(usd, Currency.USD);
    if (currency === Currency.USD) return amount;
    const rate = await this.rates.current(Currency.USD, currency);
    return this.rates.convert(amount, currency, rate).roundForCurrency();
  }

  private async notify(
    userId: string,
    planId: string,
    message: { title: string; body: string },
  ): Promise<void> {
    try {
      await this.notifications.dispatch(userId, {
        user_ids: [userId],
        channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
        type: NotificationType.payment,
        title: message.title,
        body: message.body,
        payload: {
          installment_plan_id: planId,
          deepLink: `reem://installments/${planId}`,
        },
        category: NotificationCategory.TRANSACTIONAL,
      });
    } catch (error) {
      this.logger.warn(`Instalment notice failed: ${(error as Error).message}`);
    }
  }
}

/** The reminder for a mark, in the app's voice. */
export function reminderCopy(
  mark: number,
  sequence: number,
  amount: Money,
  orderNumber: string,
): { title: string; body: string } {
  const what = `القسط ${sequence} (${amount.toString()}) للطلب ${orderNumber}`;
  if (mark < 0) {
    return {
      title: 'قسطكِ بعد يومين ⏰',
      body: `${what} بيستحق بعد يومين. ادفعيه من المحفظة بضغطة.`,
    };
  }
  if (mark === 0) {
    return { title: 'اليوم موعد قسطكِ', body: `${what} مستحق اليوم.` };
  }
  return {
    title: 'قسطكِ متأخر',
    body: `${what} متأخر ${mark} أيام. سدّديه حتى يبقى التقسيط متاحاً لكِ.`,
  };
}

