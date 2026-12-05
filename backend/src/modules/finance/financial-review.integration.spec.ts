import assert from 'node:assert/strict';
import test from 'node:test';
import {
  CommissionStatus,
  CourierKind,
  Currency,
  FulfilmentMode,
  JournalEntryType,
  LedgerAccountCode,
  LedgerDirection,
  OrderStatus,
  PaymentMethodType,
  PaymentStatus,
  PayoutMethod,
  PrismaClient,
  ReturnCostBearer,
  ReturnReason,
  ReturnStatus,
  SellerOrderStatus,
  UserRole,
} from '@prisma/client';

import { InstallmentsService } from '../installments/installments.service';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { Money } from '../../common/money';
import { PrismaService } from '../../prisma/prisma.service';
import { CommissionsService } from '../commissions/commissions.service';
import { LedgerService } from '../ledger/ledger.service';
import { WalletService } from '../ledger/wallet.service';
import { InventoryReservationService } from '../orders/workflow/inventory-reservation.service';
import { SellerOrderWorkflowService } from '../orders/workflow/seller-order-workflow.service';
import { ReturnRefundsService } from '../returns/return-refunds.service';
import { CourierSettlementService } from './courier-settlement.service';
import { CustomerRefundsService } from './customer-refunds.service';
import { DisputesService } from './disputes.service';
import { FinancialAuditService } from './financial-audit.service';
import { LoyaltyService } from './loyalty.service';
import { ReconciliationService } from './reconciliation.service';
import { SellerEarningsService } from './seller-earnings.service';
import { SellerPayoutAccountService } from './seller-payout-account.service';
import { SellerPayoutsService } from './seller-payouts.service';

/**
 * The financial review's regressions, end to end against real Postgres.
 *
 * Each case is a defect that balanced — the entries added up, so nothing
 * failed — while money ended up in the wrong place: a coupon refund that took
 * from the wrong party, a sale resurrected after its refund, a freeze any
 * stranger could place, a seller's delivery fees nobody could ever withdraw,
 * a carrier bill nobody could ever pay. Everything runs in a transaction that
 * is rolled back.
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

function build(tx: Tx) {
  const db = asPrisma(tx);
  const ledger = new LedgerService(db);
  const wallets = new WalletService(db, ledger);
  const loyalty = new LoyaltyService(db, ledger, wallets);
  const commissions = new CommissionsService(db, ledger, loyalty, audit);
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
    new InstallmentsService(db, ledger, wallets, {} as never, {} as never),
  );
  const refunds = new ReturnRefundsService(
    db,
    ledger,
    wallets,
    commissions,
    audit,
    customerRefunds,
    new InstallmentsService(db, ledger, wallets, {} as never, {} as never),
  );
  const installments = new InstallmentsService(
    db,
    ledger,
    wallets,
    {} as never,
    {} as never,
  );
  const disputes = new DisputesService(db, ledger, wallets, audit, installments);
  const payoutAccounts = {
    get: async () => ({ method: 'sham_cash', masked: '••12' }),
    destinationFor: async () => ({
      method: PayoutMethod.SHAM_CASH,
      label: 'شام كاش ••12',
      sealed: 'sealed',
    }),
  } as unknown as SellerPayoutAccountService;
  const payouts = new SellerPayoutsService(db, audit, payoutAccounts);
  const earnings = new SellerEarningsService(db, ledger);
  const couriers = new CourierSettlementService(db, ledger, audit);
  const reconciliation = new ReconciliationService(db, ledger);
  return {
    tx,
    ledger,
    commissions,
    refunds,
    disputes,
    payouts,
    earnings,
    couriers,
    reconciliation,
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
const syp = (value: string) => Money.of(value, Currency.SYP);

async function makeUser(tx: Tx, tag: string, role: UserRole = UserRole.CUSTOMER) {
  return tx.user.create({
    data: {
      name: `fr-${tag}`,
      username: `fr_${uniq(tag)}`,
      phone: `+9639${Math.floor(10_000_000 + Math.random() * 89_999_999)}`,
      passwordHash: 'x',
      role,
    },
  });
}

const asAuth = (user: { id: string; role: UserRole }) =>
  ({ id: user.id, role: user.role }) as AuthUser;

interface ParcelShape {
  subtotal: string;
  discount?: string;
  shipping?: string;
  commissionBase: string;
  sellerNet: string;
  method?: PaymentMethodType;
  fulfilmentMode?: FulfilmentMode;
  quantity?: number;
}

/** A delivered parcel, not yet settled. */
async function makeParcel(world: World, shape: ParcelShape) {
  const { tx } = world;
  const seller = await makeUser(tx, 'sel', UserRole.SELLER);
  const customer = await makeUser(tx, 'cus');
  const discount = shape.discount ?? '0';
  const shipping = shape.shipping ?? '0';
  const paid = syp(shape.subtotal).minus(syp(discount)).plus(syp(shipping));
  const quantity = shape.quantity ?? 1;

  const order = await tx.order.create({
    data: {
      number: `ORD-${uniq('o').slice(-12)}`,
      userId: customer.id,
      status: OrderStatus.DELIVERED,
      currency: Currency.SYP,
      fxRate: '13000',
      itemsSubtotal: shape.subtotal,
      discountTotal: discount,
      shippingTotal: shipping,
      grandTotal: paid.toPrisma(),
      recipientName: 'ريم',
      recipientPhone: '+963900000000',
      governorate: 'دمشق',
      city: 'دمشق',
      addressLine: 'المزة',
      payment: {
        create: {
          method: shape.method ?? PaymentMethodType.SHAM_CASH,
          status: PaymentStatus.PAID,
          currency: Currency.SYP,
          amount: paid.toPrisma(),
        },
      },
    },
  });

  const sellerOrder = await tx.sellerOrder.create({
    data: {
      orderId: order.id,
      number: `${order.number}-1`,
      sellerId: seller.id,
      status: SellerOrderStatus.DELIVERED,
      fulfilmentMode: shape.fulfilmentMode ?? FulfilmentMode.PLATFORM_COURIER,
      currency: Currency.SYP,
      itemsSubtotal: shape.subtotal,
      discountTotal: discount,
      shippingCost: shipping,
      commissionBase: shape.commissionBase,
      commissionAmount: syp(shape.commissionBase)
        .minus(syp(shape.sellerNet))
        .toPrisma(),
      sellerNet: shape.sellerNet,
      deliveredAt: new Date(),
      items: {
        create: {
          titleSnapshot: 'فستان',
          sellerSnapshot: 'بائعة',
          currency: Currency.SYP,
          unitPrice: syp(shape.subtotal).dividedBy(quantity).toPrisma(),
          quantity,
          lineTotal: shape.subtotal,
        },
      },
    },
    include: { items: true },
  });

  return { seller, customer, order, sellerOrder, item: sellerOrder.items[0] };
}

async function returnUnits(
  world: World,
  parcel: Awaited<ReturnType<typeof makeParcel>>,
  quantity: number,
) {
  const request = await world.tx.returnRequest.create({
    data: {
      number: `RET-${uniq('r').slice(-12)}`,
      sellerOrderId: parcel.sellerOrder.id,
      requestedById: parcel.customer.id,
      reason: ReturnReason.CHANGED_MIND,
      status: ReturnStatus.RECEIVED,
      shippingBorneBy: ReturnCostBearer.PLATFORM,
      currency: Currency.SYP,
      windowClosesAt: new Date(Date.now() + 86_400_000),
      items: { create: { orderItemId: parcel.item.id, quantity } },
    },
  });
  return world.refunds.settle(request.id, null, world.tx);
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

// ── Returns with a coupon ───────────────────────────────────────────────

dbTest(
  'a full return of a seller-funded coupon sale mirrors the settlement exactly',
  async (world) => {
    // List 100,000, seller's own coupon 20,000: she sold for 80,000 and paid
    // 10% commission on it. The platform earned 8,000 — and must give back
    // 8,000, not the 28,000 the old «list price − net» weight handed back.
    const parcel = await makeParcel(world, {
      subtotal: '100000',
      discount: '20000',
      commissionBase: '80000',
      sellerNet: '72000',
    });
    await world.commissions.settleSellerOrder(parcel.sellerOrder.id);

    const revenueBefore = await balance(world, LedgerAccountCode.COMMISSION_REVENUE);
    const breakdown = await returnUnits(world, parcel, 1);

    assert.equal(breakdown.customerRefund.amount.toString(), '80000');
    assert.equal(breakdown.sellerShare.amount.toString(), '72000');
    assert.equal(breakdown.platformShare.amount.toString(), '8000');
    assert.ok(breakdown.promotionShare.isZero());

    const escrow = await balance(world, LedgerAccountCode.SELLER_ESCROW, parcel.seller.id);
    assert.ok(escrow.isZero(), `escrow should be empty, is ${escrow.toString()}`);
    const revenueAfter = await balance(world, LedgerAccountCode.COMMISSION_REVENUE);
    assert.equal(revenueBefore.minus(revenueAfter).amount.toString(), '8000');
    await assertBooksSound(world);
  },
);

dbTest(
  'a full return of a platform-funded coupon sale reverses the promotion expense too',
  async (world) => {
    // List 100,000, platform coupon 20,000: she was owed on the full price
    // (net 90,000), the platform booked 20,000 of marketing and 10,000 of
    // commission. The customer paid 80,000 and gets 80,000 back.
    const parcel = await makeParcel(world, {
      subtotal: '100000',
      discount: '20000',
      commissionBase: '100000',
      sellerNet: '90000',
    });
    await world.commissions.settleSellerOrder(parcel.sellerOrder.id);
    const promoBefore = await balance(
      world,
      LedgerAccountCode.PLATFORM_PROMOTION_EXPENSE,
    );

    const breakdown = await returnUnits(world, parcel, 1);

    assert.equal(breakdown.customerRefund.amount.toString(), '80000');
    assert.equal(breakdown.sellerShare.amount.toString(), '90000');
    assert.equal(breakdown.platformShare.amount.toString(), '10000');
    assert.equal(breakdown.promotionShare.amount.toString(), '20000');

    // Nothing of a fully returned sale is left in her escrow to be released
    // to her later.
    const escrow = await balance(world, LedgerAccountCode.SELLER_ESCROW, parcel.seller.id);
    assert.ok(escrow.isZero(), `escrow should be empty, is ${escrow.toString()}`);
    const promoAfter = await balance(
      world,
      LedgerAccountCode.PLATFORM_PROMOTION_EXPENSE,
    );
    assert.equal(promoBefore.minus(promoAfter).amount.toString(), '20000');
    await assertBooksSound(world);
  },
);

dbTest(
  'a partial return with a platform-funded coupon splits in the settlement proportion',
  async (world) => {
    const parcel = await makeParcel(world, {
      subtotal: '100000',
      discount: '20000',
      commissionBase: '100000',
      sellerNet: '90000',
      quantity: 4,
    });
    await world.commissions.settleSellerOrder(parcel.sellerOrder.id);

    // One unit of four: a quarter of everything.
    const breakdown = await returnUnits(world, parcel, 1);
    assert.equal(breakdown.customerRefund.amount.toString(), '20000');
    assert.equal(breakdown.promotionShare.amount.toString(), '5000');
    assert.equal(breakdown.sellerShare.amount.toString(), '22500');
    assert.equal(breakdown.platformShare.amount.toString(), '2500');

    const escrow = await balance(world, LedgerAccountCode.SELLER_ESCROW, parcel.seller.id);
    assert.equal(escrow.amount.toString(), '67500');
    await assertBooksSound(world);
  },
);

// ── Settlement ──────────────────────────────────────────────────────────

dbTest('re-settling a parcel never brings a reversed sale back to life', async (world) => {
  const parcel = await makeParcel(world, {
    subtotal: '100000',
    commissionBase: '100000',
    sellerNet: '90000',
  });
  await world.commissions.settleSellerOrder(parcel.sellerOrder.id);
  await world.commissions.reverseSellerOrder(parcel.sellerOrder.id, 'Return');

  // The escrow sweep, or an operator, settles it again.
  await world.commissions.settleSellerOrder(parcel.sellerOrder.id);

  const row = await world.tx.commissionLedger.findUniqueOrThrow({
    where: { sellerOrderId: parcel.sellerOrder.id },
  });
  assert.equal(row.status, CommissionStatus.REVERSED);
  // …and settling twice still books the sale once.
  const entries = await world.tx.journalEntry.count({
    where: { reference: `settle:${parcel.sellerOrder.id}` },
  });
  assert.equal(entries, 1);
  const feed = await world.tx.financialLedgerEntry.count({
    where: { orderId: parcel.order.id },
  });
  assert.equal(feed, 3, 'revenue + commission once, and the refund');
});

// ── Disputes ────────────────────────────────────────────────────────────

dbTest('a stranger cannot freeze a seller\'s money by opening a dispute', async (world) => {
  const parcel = await makeParcel(world, {
    subtotal: '100000',
    commissionBase: '100000',
    sellerNet: '90000',
  });
  await world.commissions.settleSellerOrder(parcel.sellerOrder.id);
  const stranger = await makeUser(world.tx, 'str');

  await assert.rejects(
    world.disputes.openFor(asAuth(stranger), {
      sellerOrderId: parcel.sellerOrder.id,
      subject: 'ليس طلبي',
    }),
    /not found/i,
  );
  const escrow = await balance(world, LedgerAccountCode.SELLER_ESCROW, parcel.seller.id);
  assert.equal(escrow.amount.toString(), '90000');

  // The buyer herself can.
  const dispute = await world.disputes.openFor(asAuth(parcel.customer), {
    sellerOrderId: parcel.sellerOrder.id,
    subject: 'القطعة معيبة',
  });
  assert.equal(dispute.frozenAmount.toString(), '90000');
});

dbTest('nothing can be frozen on a parcel that has not settled', async (world) => {
  const parcel = await makeParcel(world, {
    subtotal: '100000',
    commissionBase: '100000',
    sellerNet: '90000',
  });
  await assert.rejects(
    world.disputes.open({
      sellerOrderId: parcel.sellerOrder.id,
      openedById: parcel.customer.id,
      subject: 'قبل التسليم',
    }),
    (error: unknown) =>
      JSON.stringify((error as { response?: unknown }).response).includes(
        'DISPUTE_BEFORE_SETTLEMENT',
      ),
  );
});

dbTest('a freeze after a partial refund holds only what is still the seller\'s', async (world) => {
  const parcel = await makeParcel(world, {
    subtotal: '100000',
    commissionBase: '100000',
    sellerNet: '90000',
    quantity: 2,
  });
  await world.commissions.settleSellerOrder(parcel.sellerOrder.id);
  await returnUnits(world, parcel, 1); // 45,000 of her net goes back

  const dispute = await world.disputes.open({
    sellerOrderId: parcel.sellerOrder.id,
    openedById: parcel.customer.id,
    subject: 'القطعة الثانية',
  });
  assert.equal(dispute.frozenAmount.toString(), '45000');
  const escrow = await balance(world, LedgerAccountCode.SELLER_ESCROW, parcel.seller.id);
  assert.ok(escrow.isZero(), `escrow must not go negative, is ${escrow.toString()}`);
});

// ── Payouts ─────────────────────────────────────────────────────────────

dbTest(
  'a seller who delivered herself can withdraw the delivery fee as well as the sale',
  async (world) => {
    const parcel = await makeParcel(world, {
      subtotal: '100000',
      shipping: '5000',
      commissionBase: '100000',
      sellerNet: '90000',
      fulfilmentMode: FulfilmentMode.SELLER_SHIPS,
    });
    await world.commissions.settleSellerOrder(parcel.sellerOrder.id);
    await world.tx.sellerOrder.update({
      where: { id: parcel.sellerOrder.id },
      data: { escrowReleaseAt: new Date(Date.now() - 1000) },
    });
    await world.commissions.releaseDueEscrow();

    const availability = await world.payouts.availability(parcel.seller.id);
    assert.equal(availability.claimable.amount, '95000.0000');

    const payout = await world.payouts.request(parcel.seller.id);
    assert.equal(payout.net.amount, '95000.0000');

    // The request is not counted twice on her statement.
    const statement = await world.earnings.summaryFor(
      parcel.seller.id,
      Currency.SYP,
      world.tx,
    );
    assert.equal(statement.available_for_payout.amount, '0.0000');
    assert.equal(statement.in_payout_requests.amount, '95000.0000');
    assert.equal(statement.payable_balance.amount, '95000.0000');
  },
);

// ── Carriers ────────────────────────────────────────────────────────────

async function carrierOwed(world: World, fee: string, cash = '0') {
  const courier = await world.tx.courier.create({
    data: {
      kind: CourierKind.THIRD_PARTY,
      displayName: `ناقل ${uniq('c')}`,
      phone: `+9639${Math.floor(10_000_000 + Math.random() * 89_999_999)}`,
    },
  });
  const lines = [
    {
      account: { code: LedgerAccountCode.SHIPPING_EXPENSE },
      direction: LedgerDirection.DEBIT,
      amount: syp(fee),
    },
    {
      account: { code: LedgerAccountCode.COURIER_PAYABLE, ownerId: courier.id },
      direction: LedgerDirection.CREDIT,
      amount: syp(fee),
    },
  ];
  await world.ledger.post(
    {
      type: JournalEntryType.DELIVERY_COST_ACCRUED,
      reference: `test-accrual:${courier.id}`,
      description: 'accrued',
      lines,
    },
    world.tx,
  );
  if (cash !== '0') {
    await world.ledger.post(
      {
        type: JournalEntryType.COMMISSION_EARNED,
        reference: `test-collect:${courier.id}`,
        description: 'collected',
        lines: [
          {
            account: {
              code: LedgerAccountCode.COURIER_CASH_IN_TRANSIT,
              ownerId: courier.id,
            },
            direction: LedgerDirection.DEBIT,
            amount: syp(cash),
          },
          {
            account: { code: LedgerAccountCode.SHIPPING_REVENUE },
            direction: LedgerDirection.CREDIT,
            amount: syp(cash),
          },
        ],
      },
      world.tx,
    );
  }
  return courier;
}

dbTest('a carrier can be paid what it is owed, and not a pound more', async (world) => {
  const courier = await carrierOwed(world, '30000');
  const admin = await makeUser(world.tx, 'adm', UserRole.FINANCE_ADMIN);

  await assert.rejects(
    world.couriers.payCarrier(
      {
        courierId: courier.id,
        amount: syp('30001'),
        method: 'cash',
        reference: 'BANK-1',
        paidById: admin.id,
      },
      world.tx,
    ),
    (error: unknown) =>
      JSON.stringify((error as { response?: unknown }).response).includes(
        'CARRIER_OVERPAYMENT',
      ),
  );

  const paid = await world.couriers.payCarrier(
    {
      courierId: courier.id,
      amount: syp('30000'),
      method: 'cash',
      reference: 'BANK-1',
      paidById: admin.id,
    },
    world.tx,
  );
  // A retried request with the same reference pays nothing more.
  const again = await world.couriers.payCarrier(
    {
      courierId: courier.id,
      amount: syp('30000'),
      method: 'cash',
      reference: 'BANK-1',
      paidById: admin.id,
    },
    world.tx,
  );
  assert.equal(again.entry_id, paid.entry_id);

  const owed = await balance(world, LedgerAccountCode.COURIER_PAYABLE, courier.id);
  assert.ok(owed.isZero());
  await assertBooksSound(world);
});

dbTest('a carrier may keep its fee out of the cash it collected for us', async (world) => {
  const courier = await carrierOwed(world, '30000', '20000');
  const admin = await makeUser(world.tx, 'adm', UserRole.FINANCE_ADMIN);

  await assert.rejects(
    world.couriers.payCarrier(
      {
        courierId: courier.id,
        amount: syp('30000'),
        method: 'offset',
        reference: 'NET-1',
        paidById: admin.id,
      },
      world.tx,
    ),
    (error: unknown) =>
      JSON.stringify((error as { response?: unknown }).response).includes(
        'CARRIER_OFFSET_EXCEEDS_CASH',
      ),
  );

  await world.couriers.payCarrier(
    {
      courierId: courier.id,
      amount: syp('20000'),
      method: 'offset',
      reference: 'NET-1',
      paidById: admin.id,
    },
    world.tx,
  );
  const cash = await balance(
    world,
    LedgerAccountCode.COURIER_CASH_IN_TRANSIT,
    courier.id,
  );
  assert.ok(cash.isZero());
  const [row] = (await world.couriers.payables(Currency.SYP, world.tx)).filter(
    (entry) => entry.courier_id === courier.id,
  );
  assert.equal(row.fees_owed.amount, '10000.0000');
});
