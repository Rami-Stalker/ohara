import assert from 'node:assert/strict';
import test from 'node:test';
import {
  Currency,
  FulfilmentMode,
  InstallmentPlanStatus,
  InstallmentStatus,
  LedgerAccountCode,
  OrderStatus,
  PaymentMethodType,
  PaymentStatus,
  PrismaClient,
  ReturnCostBearer,
  ReturnReason,
  ReturnStatus,
  SellerOrderStatus,
  UserRole,
  WalletTransactionSource,
} from '@prisma/client';

import { Money } from '../../common/money';
import { PrismaService } from '../../prisma/prisma.service';
import { CommissionsService } from '../commissions/commissions.service';
import { CustomerRefundsService } from '../finance/customer-refunds.service';
import { FinancialAuditService } from '../finance/financial-audit.service';
import { LoyaltyService } from '../finance/loyalty.service';
import { ReconciliationService } from '../finance/reconciliation.service';
import { LedgerService } from '../ledger/ledger.service';
import { WalletService } from '../ledger/wallet.service';
import { InventoryReservationService } from '../orders/workflow/inventory-reservation.service';
import { SellerOrderWorkflowService } from '../orders/workflow/seller-order-workflow.service';
import { ReturnRefundsService } from '../returns/return-refunds.service';
import { InstallmentTier, TIER_TERMS, quotePlan } from './installment-plan';
import { InstallmentsService } from './installments.service';

/**
 * «قسّطيها» end to end against real Postgres: the advance, the instalments,
 * and the two ways a sale comes undone. The question every case asks is the
 * same — does the customer end up having paid exactly for what she kept, and
 * do the books still agree. Everything runs in a transaction rolled back.
 */
const prisma = new PrismaClient();

class Rollback extends Error {}
type Tx = Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

let reachable = false;

test.before(async () => {
  try {
    await prisma.$queryRaw`SELECT 1`;
    reachable = true;
  } catch {
    reachable = false;
  }
});

test.after(async () => {
  await prisma.$disconnect();
});

function asPrisma(tx: Tx): PrismaService {
  return new Proxy(tx as unknown as Record<string, unknown>, {
    get(target, prop, receiver) {
      if (prop === '$transaction') {
        return async (fn: (inner: Tx) => unknown) => fn(tx);
      }
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
}

const audit = {
  record: async () => {},
  recordBalanceChange: async () => {},
} as unknown as FinancialAuditService;

/** Notifications are fire-and-forget; recorded here so a case can read them. */
function recordingNotifications() {
  const sent: { title: string; body: string }[] = [];
  return {
    sent,
    service: {
      dispatch: async (_actor: string, dto: { title: string; body: string }) => {
        sent.push({ title: dto.title, body: dto.body });
      },
    },
  };
}

function build(tx: Tx) {
  const db = asPrisma(tx);
  const ledger = new LedgerService(db);
  const wallets = new WalletService(db, ledger);
  const loyalty = new LoyaltyService(db, ledger, wallets);
  const commissions = new CommissionsService(db, ledger, loyalty, audit);
  const notifications = recordingNotifications();
  const installments = new InstallmentsService(
    db,
    ledger,
    wallets,
    notifications.service as never,
    {} as never,
  );
  const workflow = new SellerOrderWorkflowService(
    db,
    new InventoryReservationService(db),
  );
  const customerRefunds = new CustomerRefundsService(
    db,
    ledger,
    wallets,
    workflow,
    audit,
    installments,
  );
  const returns = new ReturnRefundsService(
    db,
    ledger,
    wallets,
    commissions,
    audit,
    customerRefunds,
    installments,
  );
  const reconciliation = new ReconciliationService(db, ledger);
  return {
    tx,
    ledger,
    wallets,
    commissions,
    installments,
    customerRefunds,
    returns,
    reconciliation,
    notices: notifications.sent,
  };
}

type World = ReturnType<typeof build>;

function dbTest(name: string, body: (world: World) => Promise<void>): void {
  test(name, async (t) => {
    if (!reachable) {
      t.skip('no database reachable');
      return;
    }
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          try {
            await body(build(tx));
          } catch (error) {
            failure = error;
          }
          throw new Rollback();
        },
        { timeout: 60_000 },
      );
    } catch (error) {
      if (!(error instanceof Rollback)) throw error;
    }
    if (failure) throw failure;
  });
}

let seq = 0;
const uniq = (tag: string) => `${Date.now()}${(seq += 1)}${tag}`;
const syp = (value: string | number) => Money.of(value, Currency.SYP);

async function makeUser(tx: Tx, tag: string, role: UserRole = UserRole.CUSTOMER) {
  return tx.user.create({
    data: {
      name: `inst-${tag}`,
      username: `inst_${uniq(tag)}`,
      phone: `+9639${Math.floor(10_000_000 + Math.random() * 89_999_999)}`,
      passwordHash: 'x',
      role,
    },
  });
}

const balance = (world: World, code: LedgerAccountCode, ownerId?: string) =>
  world.ledger.balanceOf({ code, ownerId }, Currency.SYP, world.tx);

async function assertBooksSound(world: World) {
  const report = await world.reconciliation.run(Currency.SYP, world.tx);
  const real = report.findings.filter(
    (finding) => finding.kind !== 'NEGATIVE_LIABILITY',
  );
  assert.deepEqual(real, [], 'the books must still balance and agree');
}

/**
 * A 1,000,000 SYP order split 400,000 now and 3 × 200,000, the down payment
 * spent from her wallet, confirmed and activated exactly as checkout does it.
 */
async function placeInstalmentOrder(world: World) {
  const { tx } = world;
  const seller = await makeUser(tx, 'sel', UserRole.SELLER);
  const customer = await makeUser(tx, 'cus');
  const total = syp(1_000_000);
  const quote = quotePlan(total, 3, TIER_TERMS[InstallmentTier.STANDARD])!;

  // She tops her wallet up with enough for the down payment and one
  // instalment.
  await world.wallets.credit(
    {
      userId: customer.id,
      amount: syp(600_000),
      source: WalletTransactionSource.CUSTOMER_TOPUP,
      reason: 'top-up',
      reference: `topup:${uniq('t')}`,
    },
    tx,
  );

  const order = await tx.order.create({
    data: {
      number: `ORD-${uniq('o').slice(-12)}`,
      userId: customer.id,
      status: OrderStatus.CONFIRMED,
      currency: Currency.SYP,
      fxRate: '13000',
      itemsSubtotal: total.toPrisma(),
      discountTotal: '0',
      shippingTotal: '0',
      grandTotal: total.toPrisma(),
      recipientName: 'ريم',
      recipientPhone: '+963900000000',
      governorate: 'دمشق',
      city: 'دمشق',
      addressLine: 'المزة',
      payment: {
        create: {
          method: PaymentMethodType.PLATFORM_WALLET,
          status: PaymentStatus.PAID,
          currency: Currency.SYP,
          amount: quote.downPayment.toPrisma(),
          capturedAmount: quote.downPayment.toPrisma(),
        },
      },
    },
  });
  await world.wallets.spend(
    {
      userId: customer.id,
      amount: quote.downPayment,
      reason: 'down payment',
      orderId: order.id,
      reference: `order-payment:${order.id}`,
    },
    tx,
  );

  const sellerOrder = await tx.sellerOrder.create({
    data: {
      orderId: order.id,
      number: `${order.number}-1`,
      sellerId: seller.id,
      status: SellerOrderStatus.AWAITING_SELLER_CONFIRMATION,
      fulfilmentMode: FulfilmentMode.PLATFORM_COURIER,
      currency: Currency.SYP,
      itemsSubtotal: total.toPrisma(),
      discountTotal: '0',
      shippingCost: '0',
      commissionBase: total.toPrisma(),
      commissionAmount: '100000',
      sellerNet: '900000',
      items: {
        create: {
          titleSnapshot: 'فستان سهرة',
          sellerSnapshot: 'بائعة',
          currency: Currency.SYP,
          unitPrice: total.toPrisma(),
          quantity: 1,
          lineTotal: total.toPrisma(),
        },
      },
    },
    include: { items: true },
  });

  await world.installments.createPlan(tx, {
    orderId: order.id,
    userId: customer.id,
    quote,
  });
  await world.installments.activate(tx, order.id);

  const plan = await tx.installmentPlan.findUniqueOrThrow({
    where: { orderId: order.id },
    include: { installments: { orderBy: { sequence: 'asc' } } },
  });
  return { seller, customer, order, sellerOrder, plan, quote };
}

async function deliverAndSettle(world: World, sellerOrderId: string) {
  await world.tx.sellerOrder.update({
    where: { id: sellerOrderId },
    data: { status: SellerOrderStatus.DELIVERED, deliveredAt: new Date() },
  });
  await world.commissions.settleSellerOrder(sellerOrderId);
}

// ── The advance ─────────────────────────────────────────────────────────────

dbTest('activation books the advance and starts the monthly clock', async (world) => {
  const { customer, plan } = await placeInstalmentOrder(world);

  assert.equal(plan.status, InstallmentPlanStatus.ACTIVE);
  assert.ok(plan.activatedAt);
  assert.deepEqual(
    plan.installments.map((row) => Money.of(row.amount, Currency.SYP).toUnsafeNumber()),
    [200_000, 200_000, 200_000],
  );
  const firstDue = plan.installments[0].dueAt!.getTime() - plan.activatedAt!.getTime();
  assert.equal(Math.round(firstDue / 86_400_000), 30);

  const owed = await balance(
    world,
    LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
    customer.id,
  );
  assert.equal(owed.toUnsafeNumber(), 600_000);
  await assertBooksSound(world);
});

dbTest('activating twice books the advance once', async (world) => {
  const { customer, order } = await placeInstalmentOrder(world);
  await world.installments.activate(world.tx, order.id);
  const owed = await balance(
    world,
    LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
    customer.id,
  );
  assert.equal(owed.toUnsafeNumber(), 600_000);
});

dbTest('the seller settles as for any prepaid order', async (world) => {
  const { seller, sellerOrder } = await placeInstalmentOrder(world);
  await deliverAndSettle(world, sellerOrder.id);

  const escrow = await balance(world, LedgerAccountCode.SELLER_ESCROW, seller.id);
  assert.equal(escrow.toUnsafeNumber(), 900_000);
  // The cash the wallet spend and the advance took out is put back by the
  // settlement: nothing is left dangling in platform cash for this order.
  await assertBooksSound(world);
});

// ── Paying ──────────────────────────────────────────────────────────────────

dbTest('instalments paid by wallet and by transfer discharge the debt', async (world) => {
  const { customer, plan, sellerOrder } = await placeInstalmentOrder(world);
  await deliverAndSettle(world, sellerOrder.id);
  const [first, second, third] = plan.installments;

  await world.installments.pay(customer.id, first.id, {
    method: PaymentMethodType.PLATFORM_WALLET,
  });
  await world.installments.pay(customer.id, second.id, {
    method: PaymentMethodType.BANK_TRANSFER,
    reference: `TRX-${uniq('r')}`,
  });

  let owed = await balance(
    world,
    LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
    customer.id,
  );
  // The transfer is only a claim until finance matches it.
  assert.equal(owed.toUnsafeNumber(), 400_000);

  const admin = await makeUser(world.tx, 'fin', UserRole.FINANCE_ADMIN);
  await world.installments.confirmTransfer(admin.id, second.id);
  owed = await balance(
    world,
    LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
    customer.id,
  );
  assert.equal(owed.toUnsafeNumber(), 200_000);

  // The wallet is empty now; the last instalment cannot overdraw it.
  await assert.rejects(
    world.installments.pay(customer.id, third.id, {
      method: PaymentMethodType.PLATFORM_WALLET,
    }),
  );
  const unchanged = await world.tx.installment.findUniqueOrThrow({
    where: { id: third.id },
  });
  assert.equal(unchanged.status, InstallmentStatus.DUE);

  await world.installments.pay(customer.id, third.id, {
    method: PaymentMethodType.HAWALA,
    reference: `HW-${uniq('h')}`,
  });
  await world.installments.confirmTransfer(admin.id, third.id);

  const done = await world.tx.installmentPlan.findUniqueOrThrow({
    where: { id: plan.id },
  });
  assert.equal(done.status, InstallmentPlanStatus.COMPLETED);
  owed = await balance(
    world,
    LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
    customer.id,
  );
  assert.ok(owed.isZero());
  await assertBooksSound(world);
});

dbTest('a rejected transfer reopens the instalment with the reason', async (world) => {
  const { customer, plan } = await placeInstalmentOrder(world);
  const admin = await makeUser(world.tx, 'fin', UserRole.FINANCE_ADMIN);
  const reference = `TRX-${uniq('r')}`;
  await world.installments.pay(customer.id, plan.installments[0].id, {
    method: PaymentMethodType.BANK_TRANSFER,
    reference,
  });
  await world.installments.rejectTransfer(
    admin.id,
    plan.installments[0].id,
    'رقم الحوالة غير موجود',
  );
  const row = await world.tx.installment.findUniqueOrThrow({
    where: { id: plan.installments[0].id },
  });
  assert.equal(row.status, InstallmentStatus.DUE);
  assert.equal(row.rejectionReason, 'رقم الحوالة غير موجود');
  // She can resend the corrected reference — even the same one.
  await world.installments.pay(customer.id, row.id, {
    method: PaymentMethodType.BANK_TRANSFER,
    reference,
  });
});

dbTest('nobody pays another customer’s instalment', async (world) => {
  const { plan } = await placeInstalmentOrder(world);
  const stranger = await makeUser(world.tx, 'str');
  await assert.rejects(
    world.installments.pay(stranger.id, plan.installments[0].id, {
      method: PaymentMethodType.PLATFORM_WALLET,
    }),
    /not found/i,
  );
});

// ── Coming undone ───────────────────────────────────────────────────────────

dbTest('a cancellation forgives the instalments and refunds only the down payment', async (world) => {
  const { customer, plan, sellerOrder } = await placeInstalmentOrder(world);
  const walletBefore = await world.wallets.balanceOf(customer.id, Currency.SYP);

  await world.tx.sellerOrder.update({
    where: { id: sellerOrder.id },
    data: { status: SellerOrderStatus.CANCELLED_BY_CUSTOMER },
  });
  const { refunded } = await world.customerRefunds.refundUndeliveredParcel(
    sellerOrder.id,
    null,
  );
  assert.equal(refunded.toUnsafeNumber(), 1_000_000);

  const walletAfter = await world.wallets.balanceOf(customer.id, Currency.SYP);
  // She paid 400,000; that is what comes back — not the full million.
  assert.equal(walletAfter.minus(walletBefore).toUnsafeNumber(), 400_000);

  const owed = await balance(
    world,
    LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
    customer.id,
  );
  assert.ok(owed.isZero());
  const after = await world.tx.installmentPlan.findUniqueOrThrow({
    where: { id: plan.id },
    include: { installments: true },
  });
  assert.equal(after.status, InstallmentPlanStatus.COMPLETED);
  assert.ok(after.installments.every((row) => row.status === InstallmentStatus.WAIVED));
  await assertBooksSound(world);
});

dbTest('a return after one instalment refunds exactly what she paid', async (world) => {
  const { customer, plan, sellerOrder } = await placeInstalmentOrder(world);
  await deliverAndSettle(world, sellerOrder.id);
  await world.installments.pay(customer.id, plan.installments[0].id, {
    method: PaymentMethodType.PLATFORM_WALLET,
  });
  const walletBefore = await world.wallets.balanceOf(customer.id, Currency.SYP);

  const request = await world.tx.returnRequest.create({
    data: {
      number: `RET-${uniq('r').slice(-12)}`,
      sellerOrderId: sellerOrder.id,
      requestedById: customer.id,
      reason: ReturnReason.DEFECTIVE,
      status: ReturnStatus.RECEIVED,
      shippingBorneBy: ReturnCostBearer.SELLER,
      currency: Currency.SYP,
      windowClosesAt: new Date(Date.now() + 86_400_000),
      items: { create: { orderItemId: sellerOrder.items[0].id, quantity: 1 } },
    },
  });
  const breakdown = await world.returns.settle(request.id, null, world.tx);
  assert.equal(breakdown.customerRefund.toUnsafeNumber(), 1_000_000);

  const walletAfter = await world.wallets.balanceOf(customer.id, Currency.SYP);
  // 400,000 down + 200,000 first instalment = 600,000 paid, 600,000 back.
  assert.equal(walletAfter.minus(walletBefore).toUnsafeNumber(), 600_000);
  const owed = await balance(
    world,
    LedgerAccountCode.CUSTOMER_INSTALLMENT_RECEIVABLE,
    customer.id,
  );
  assert.ok(owed.isZero());
  await assertBooksSound(world);
});

// ── The sweep ───────────────────────────────────────────────────────────────

dbTest('the sweep reminds once per mark and defaults after the grace period', async (world) => {
  const { plan } = await placeInstalmentOrder(world);
  const due = plan.installments[0].dueAt!;
  const day = 86_400_000;

  await world.installments.sweep(new Date(due.getTime() - 2 * day + 1000));
  await world.installments.sweep(new Date(due.getTime() - 2 * day + 2000));
  const twoDaysBefore = world.notices.filter((notice) =>
    notice.title.includes('بعد يومين'),
  );
  assert.equal(twoDaysBefore.length, 1);

  await world.installments.sweep(new Date(due.getTime() + 15 * day + 1000));
  const defaulted = await world.tx.installmentPlan.findUniqueOrThrow({
    where: { id: plan.id },
  });
  assert.equal(defaulted.status, InstallmentPlanStatus.DEFAULTED);
});

dbTest('a guest is told to sign in, without touching exchange rates', async (world) => {
  const quote = await world.installments.quote(null, syp(500_000));
  assert.equal(quote.eligible, false);
  assert.equal(quote.reasonCode, 'GUEST');
});
