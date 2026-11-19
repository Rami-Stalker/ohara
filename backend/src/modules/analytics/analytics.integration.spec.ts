import assert from 'node:assert/strict';
import test from 'node:test';
import {
  Currency,
  OfferStatus,
  PaymentMethodType,
  PaymentStatus,
  Prisma,
  PrismaClient,
  SellerOrderStatus as S,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { AnalyticsService } from './analytics.service';

/**
 * The analytics reports, against real Postgres, with every figure worked out
 * by hand from the fixture below.
 *
 * The reports aggregate in SQL, so what they must agree with is not the code
 * but arithmetic a person can check on paper. The fixture is small for that
 * reason and dense for the other: it puts orders on either side of midnight in
 * Damascus, a parcel with two lines (whose subtotal must not be counted
 * twice), a product that has since been deleted, a guest, two currencies, a
 * customer whose second order lands three minutes past the seven-day mark,
 * and two sign-ups an hour apart that fall in different months in Damascus.
 *
 * Everything runs in 1992 inside a rolled-back transaction, so no seeded row
 * falls in the window and nothing is left behind.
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
      if (prop === '$transaction') return async (fn: (inner: Tx) => unknown) => fn(tx);
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
}

interface World {
  analytics: AnalyticsService;
  sellerA: string;
  p1: string;
  p2: string;
}

const WINDOW = { start_date: '1992-01-01T00:00:00Z', end_date: '1992-06-30T23:59:59Z' };
const ADMIN = { id: 'admin', role: UserRole.SUPER_ADMIN };
const syp = (amount: string) => ({ amount: `${amount}.0000`, currency: Currency.SYP });
const usd = (amount: string) => ({ amount, currency: Currency.USD });

let seq = 0;
const uniq = () => `${Date.now()}${(seq += 1)}${Math.floor(Math.random() * 1e6)}`;

async function plant(tx: Tx): Promise<World> {
  const user = (role: UserRole, createdAt: string, name: string) =>
    tx.user.create({
      data: {
        name,
        role,
        username: `an_${uniq()}`,
        phone: `+9639${Math.floor(10_000_000 + Math.random() * 89_999_999)}`,
        passwordHash: 'x',
        createdAt: new Date(createdAt),
      },
    });
  const sellerA = await user(UserRole.SELLER, '1991-06-01T00:00:00Z', 'Atelier A');
  const sellerB = await user(UserRole.SELLER, '1991-06-01T00:00:00Z', 'Atelier B');
  // 23:30 on 31 January in Damascus (UTC+2 in winter) …
  const c1 = await user(UserRole.CUSTOMER, '1992-01-31T21:30:00Z', 'c1');
  // … and 00:30 on 1 February.
  const c2 = await user(UserRole.CUSTOMER, '1992-01-31T22:30:00Z', 'c2');

  const products = await tx.product.findMany({
    where: { offers: { some: { status: OfferStatus.ACTIVE } } },
    orderBy: { createdAt: 'asc' },
    take: 2,
    select: { id: true, title: true },
  });
  assert.equal(products.length, 2, 'the seeded shop has no two live products');
  const [p1, p2] = products;

  type Line = { product: typeof p1 | null; qty: number; price: number };
  const order = async (
    customerId: string | null,
    at: string,
    parcels: Array<{ seller: string; status: S; currency?: Currency; lines: Line[] }>,
    paid = false,
  ) => {
    const tag = uniq();
    const placed = await tx.order.create({
      data: {
        number: `AN-${tag}`,
        userId: customerId,
        currency: Currency.SYP,
        fxRate: '1',
        itemsSubtotal: 0,
        grandTotal: 0,
        recipientName: 'x',
        recipientPhone: '+963900000000',
        governorate: 'دمشق',
        city: 'دمشق',
        addressLine: 'x',
        createdAt: new Date(at),
        ...(paid
          ? {
              payment: {
                create: {
                  method: PaymentMethodType.COD,
                  status: PaymentStatus.PAID,
                  currency: Currency.SYP,
                  amount: 0,
                },
              },
            }
          : {}),
      },
    });
    for (const [index, parcel] of parcels.entries()) {
      const currency = parcel.currency ?? Currency.SYP;
      const subtotal = parcel.lines.reduce((sum, line) => sum + line.qty * line.price, 0);
      await tx.sellerOrder.create({
        data: {
          orderId: placed.id,
          number: `AN-${tag}-${index}`,
          sellerId: parcel.seller,
          status: parcel.status,
          currency,
          itemsSubtotal: subtotal,
          commissionBase: subtotal,
          commissionAmount: 0,
          sellerNet: subtotal,
          createdAt: new Date(at),
          items: {
            create: parcel.lines.map((line) => ({
              productId: line.product?.id ?? null,
              titleSnapshot: line.product?.title ?? 'فستان محذوف',
              sellerSnapshot: 'x',
              currency,
              unitPrice: line.price,
              quantity: line.qty,
              lineTotal: new Prisma.Decimal(line.qty * line.price),
            })),
          },
        },
      });
    }
  };

  // O1 — 23:59 on 3 Feb in Damascus. A's parcel has two lines (5,500); B's
  // has one (900).
  await order(c1.id, '1992-02-03T21:59:00Z', [
    { seller: sellerA.id, status: S.DELIVERED, lines: [{ product: p1, qty: 3, price: 1000 }, { product: p2, qty: 1, price: 2500 }] },
    { seller: sellerB.id, status: S.DELIVERED, lines: [{ product: p1, qty: 1, price: 900 }] },
  ], true);
  // O2 — two minutes later, which is already 4 Feb there. Cancelled.
  await order(c1.id, '1992-02-03T22:01:00Z', [
    { seller: sellerA.id, status: S.CANCELLED_BY_CUSTOMER, lines: [{ product: p2, qty: 2, price: 2500 }] },
  ]);
  // O3 — seven days and three minutes after O1, in dollars.
  await order(c1.id, '1992-02-10T22:02:00Z', [
    { seller: sellerB.id, status: S.PREPARING, currency: Currency.USD, lines: [{ product: p2, qty: 4, price: 12.5 }] },
  ]);
  // O4 — A's parcel refunded; B sold a product that has since been deleted.
  await order(c2.id, '1992-02-05T10:00:00Z', [
    { seller: sellerA.id, status: S.REFUNDED, lines: [{ product: p1, qty: 2, price: 1000 }] },
    { seller: sellerB.id, status: S.DELIVERED, lines: [{ product: null, qty: 5, price: 300 }] },
  ]);
  // O5 — a guest.
  await order(null, '1992-02-21T12:00:00Z', [
    { seller: sellerB.id, status: S.DELIVERED, lines: [{ product: p2, qty: 2, price: 2500 }] },
  ], true);

  return { analytics: new AnalyticsService(asPrisma(tx)), sellerA: sellerA.id, p1: p1.id, p2: p2.id };
}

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
            await body(await plant(tx));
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

dbTest('sales count orders once, book revenue on the day it was in Damascus', async ({ analytics }) => {
  const sales = await analytics.sales(WINDOW as never, ADMIN);

  assert.equal(sales.total_orders, 5);
  // O2 was cancelled; every other order earned something.
  assert.equal(sales.paid_orders, 4);
  // 6,400 + 1,500 + 5,000 SYP over three orders; 50 USD over one.
  assert.deepEqual(sales.average_order_value, [syp('4300'), usd('50.0000')]);
  assert.deepEqual(
    sales.by_status.map((row) => [row.status, row.count]),
    [['delivered', 4], ['cancelled_by_customer', 1], ['refunded', 1], ['preparing', 1]],
  );

  const day = (date: string) => sales.series.find((row) => row.date === date);
  assert.deepEqual(day('1992-02-03'), { date: '1992-02-03', orders: 1, revenue: [syp('6400')] });
  assert.deepEqual(day('1992-02-04'), { date: '1992-02-04', orders: 1, revenue: [] }, 'O2 is 4 Feb in Damascus');
  assert.deepEqual(day('1992-02-11'), { date: '1992-02-11', orders: 1, revenue: [usd('50.0000')] });
  assert.deepEqual(day('1992-02-12'), { date: '1992-02-12', orders: 0, revenue: [] }, 'quiet days are zeros, not gaps');
  // Every day in the window, as Damascus counts them: 30 June 23:59 UTC is
  // already 1 July there, and 1992 is a leap year — 183 days.
  assert.equal(sales.series.length, 183, 'one row for every day in the window');
});

dbTest('a parcel with two lines is one subtotal, not two', async ({ analytics }) => {
  const sellers = await analytics.sellerPerformance(WINDOW as never, ADMIN);
  assert.deepEqual(
    sellers.map((row) => [row.seller, row.units, row.revenue]),
    [
      // O1, O3, O4 and O5: 1 + 4 + 5 + 2 units.
      ['Atelier B', 12, [syp('7400'), usd('50.0000')]],
      // O1 only — its refunded and cancelled parcels earned nothing.
      ['Atelier A', 4, [syp('5500')]],
    ],
  );
});

dbTest('best sellers count realised units, and keep a deleted product', async ({ analytics, p1, p2 }) => {
  const products = await analytics.productPerformance(WINDOW as never, ADMIN);
  assert.deepEqual(
    products.map((row) => [row.product_id, row.units, row.revenue]),
    [
      [p2, 7, [syp('7500'), usd('50.0000')]],
      ['', 5, [syp('1500')]],
      [p1, 4, [syp('3900')]],
    ],
  );
  assert.equal(products[1].title, 'فستان محذوف', 'the snapshot names what was sold');
});

dbTest('customers: guests are left out, and a second order makes a repeat', async ({ analytics }) => {
  const customers = await analytics.customerAnalytics(WINDOW as never, ADMIN);
  assert.equal(customers.active_customers, 2);
  assert.equal(customers.repeat_customers, 1);
  assert.equal(customers.repeat_rate, 50);
  assert.equal(customers.new_customers, 2);
  // 7,900 SYP and 50 USD of realised spend over two customers.
  assert.deepEqual(customers.average_customer_value, [syp('3950'), usd('25.0000')]);
});

dbTest('retention counts from her first order, to the minute', async ({ analytics }) => {
  const retention = await analytics.retention(WINDOW as never, ADMIN);
  assert.deepEqual(retention, {
    customers: 2,
    retained_7d: 1,
    retained_30d: 0,
    retention_7d_rate: 50,
    retention_30d_rate: 0,
  });
});

dbTest('a cohort is the month she joined in Damascus', async ({ analytics }) => {
  const cohorts = await analytics.cohorts(WINDOW as never, ADMIN);
  assert.deepEqual(cohorts, [
    { cohort: '1992-01', customers: 1, orders: 3, orders_per_customer: 3 },
    { cohort: '1992-02', customers: 1, orders: 1, orders_per_customer: 1 },
  ]);
});

dbTest('a seller sees her own parcels, and a product filter narrows to it', async ({ analytics, sellerA, p1 }) => {
  const asSeller = { id: sellerA, role: UserRole.SELLER };
  const sales = await analytics.sales(WINDOW as never, asSeller);
  // O1, O2 and O4 carry one of her parcels; only O1's earned.
  assert.equal(sales.total_orders, 3);
  assert.equal(sales.paid_orders, 1);

  const products = await analytics.productPerformance(WINDOW as never, asSeller);
  assert.deepEqual(products.map((row) => row.units), [3, 1]);

  const narrowed = await analytics.productPerformance(
    { ...WINDOW, product_id: p1 } as never,
    ADMIN,
  );
  assert.deepEqual(narrowed.map((row) => [row.product_id, row.units]), [[p1, 4]]);
});

dbTest('a window with nothing in it reports zeros, not errors', async ({ analytics }) => {
  const empty = { start_date: '1990-01-01T00:00:00Z', end_date: '1990-01-02T00:00:00Z' };
  const sales = await analytics.sales(empty as never, ADMIN);
  assert.equal(sales.total_orders, 0);
  assert.deepEqual(sales.average_order_value, []);
  assert.deepEqual(await analytics.productPerformance(empty as never, ADMIN), []);
  assert.deepEqual(await analytics.cohorts(empty as never, ADMIN), []);
  assert.equal((await analytics.retention(empty as never, ADMIN)).customers, 0);
});
