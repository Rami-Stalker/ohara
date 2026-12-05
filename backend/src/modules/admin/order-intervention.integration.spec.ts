import assert from 'node:assert/strict';
import test from 'node:test';
import {
  PaymentMethodType,
  PaymentStatus,
  PrismaClient,
  SellerOrderStatus,
  UserRole,
} from '@prisma/client';

import { InstallmentsService } from '../installments/installments.service';
import { PrismaService } from '../../prisma/prisma.service';
import { AuditService } from '../auth/audit.service';
import { CustomerRefundsService } from '../finance/customer-refunds.service';
import { FinancialAuditService } from '../finance/financial-audit.service';
import { LedgerService } from '../ledger/ledger.service';
import { WalletService } from '../ledger/wallet.service';
import { NotificationsService } from '../notifications/notifications.service';
import { InventoryReservationService } from '../orders/workflow/inventory-reservation.service';
import { SellerOrderWorkflowService } from '../orders/workflow/seller-order-workflow.service';
import { OrderInterventionService } from './order-intervention.service';

/**
 * Support stepping into an order, against real Postgres and the seeded shop.
 * Each case is rolled back.
 */
const prisma = new PrismaClient();
let reachable = false;

test.before(async () => {
  try {
    await prisma.$queryRaw`SELECT 1`;
    reachable = true;
  } catch {
    reachable = false;
  }
});

class Rollback extends Error {}
type Tx = Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

function asPrisma(tx: Tx): PrismaService {
  return new Proxy(tx as unknown as Record<string, unknown>, {
    get(target, prop, receiver) {
      if (prop === '$transaction') {
        return async (fn: unknown) => {
          if (Array.isArray(fn)) return Promise.all(fn);
          return (fn as (inner: Tx) => unknown)(tx);
        };
      }
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
}

interface World {
  db: PrismaService;
  service: OrderInterventionService;
  told: string[];
  actorId: string;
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
            const db = asPrisma(tx);
            const ledger = new LedgerService(db);
            const wallets = new WalletService(db, ledger);
            const workflow = new SellerOrderWorkflowService(
              db,
              new InventoryReservationService(db),
            );
            const refunds = new CustomerRefundsService(
              db,
              ledger,
              wallets,
              workflow,
              new FinancialAuditService(new AuditService(db)),
              new InstallmentsService(db, ledger, wallets, {} as never, {} as never),
            );
            const told: string[] = [];
            const actor = await tx.user.create({
              data: {
                name: 'ops',
                username: `ops_${Date.now()}_${Math.floor(Math.random() * 1e6)}`,
                phone: `+9639${Math.floor(10000000 + Math.random() * 89999999)}`,
                passwordHash: 'x',
                role: UserRole.OPERATIONS_ADMIN,
              },
            });
            await body({
              db,
              told,
              actorId: actor.id,
              service: new OrderInterventionService(
                db,
                workflow,
                refunds,
                new AuditService(db),
                {
                  notifyAccount: async (n: { userId: string }) => {
                    told.push(n.userId);
                  },
                } as unknown as NotificationsService,
              ),
            });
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

/**
 * An order whose every parcel sits in [status], paid or not.
 *
 * "Paid" means paid in advance. A cash-on-delivery order marked paid but
 * never settled has nothing on the books to give back — the refund service
 * deliberately leaves it for reconciliation — so it cannot stand in for one
 * whose money is waiting. The pick is ordered: "the first match" without an
 * order drifted from row to row as other runs updated the table, and landed
 * on exactly that cash order.
 */
async function anOrderAllIn(
  db: PrismaService,
  status: SellerOrderStatus,
  paid: boolean,
) {
  const order = await db.order.findFirst({
    where: {
      sellerOrders: { some: { status }, every: { status } },
      payment: paid
        ? {
            status: PaymentStatus.PAID,
            method: {
              notIn: [PaymentMethodType.COD, PaymentMethodType.COURIER_COLLECT],
            },
          }
        : { status: { not: PaymentStatus.PAID } },
    },
    orderBy: { createdAt: 'asc' },
    select: { id: true, sellerOrders: { select: { id: true, sellerId: true } } },
  });
  assert.ok(order, `the seeded shop has no ${paid ? 'paid' : 'unpaid'} order all ${status}`);
  return order;
}

const REASON = 'البائعة ما عندها القطعة وطلبت الزبونة الإلغاء';

dbTest('support cancels an unshipped order: parcels end, the seller is told', async (w) => {
  const order = await anOrderAllIn(w.db, SellerOrderStatus.PREPARING, false);

  const result = await w.service.cancel(w.actorId, order.id, {
    reason: REASON,
    on_behalf: 'customer',
  });

  assert.equal(result.cancelled, order.sellerOrders.length);
  for (const parcel of result.seller_orders) {
    assert.equal(parcel.status, 'cancelled_by_customer');
  }
  // Every boutique whose parcel it was hears about it.
  assert.deepEqual(
    [...new Set(w.told)].sort(),
    [...new Set(order.sellerOrders.map((p) => p.sellerId))].sort(),
  );
  // And the timeline names support, with the reason.
  const event = await w.db.orderEvent.findFirst({
    where: { sellerOrderId: order.sellerOrders[0].id, actorId: w.actorId },
  });
  assert.ok(event);
  assert.equal(event.description, REASON);
  const entry = await w.db.auditLog.findFirst({
    where: { actorId: w.actorId, action: 'order_cancelled_by_support' },
  });
  assert.ok(entry);
});

dbTest('a paid, half-shipped order: what has not left is cancelled and refunded, the rest rides on', async (w) => {
  const order = await w.db.order.findFirst({
    where: {
      payment: { status: PaymentStatus.PAID, method: { not: 'COD' } },
      AND: [
        { sellerOrders: { some: { status: SellerOrderStatus.PREPARING } } },
        { sellerOrders: { some: { status: SellerOrderStatus.IN_TRANSIT } } },
      ],
    },
    select: { id: true, sellerOrders: { select: { id: true, status: true } } },
  });
  assert.ok(order, 'the seeded shop has no prepaid order half on the road');
  const preparing = order.sellerOrders
    .filter((p) => p.status === SellerOrderStatus.PREPARING)
    .map((p) => p.id);

  const result = await w.service.cancel(w.actorId, order.id, {
    reason: REASON,
    on_behalf: 'seller',
  });

  assert.equal(result.cancelled, preparing.length);
  assert.equal(result.refund_failed, 0);
  for (const parcel of result.seller_orders) {
    // Cancelled and walked through to refunded, never left halfway; the
    // parcel already on the road is not touched.
    assert.equal(
      parcel.status,
      preparing.includes(parcel.id) ? 'refunded' : 'in_transit',
    );
  }
  // The order as a whole is partially cancelled, not cancelled.
  assert.notEqual(result.status, 'cancelled');
});

dbTest('a shipped order cannot be cancelled from the console', async (w) => {
  const order = await anOrderAllIn(w.db, SellerOrderStatus.IN_TRANSIT, true);
  await assert.rejects(
    () => w.service.cancel(w.actorId, order.id, { reason: REASON, on_behalf: 'customer' }),
    /can be cancelled any more/,
  );
  const after = await w.db.sellerOrder.findMany({
    where: { orderId: order.id },
    select: { status: true },
  });
  assert.ok(after.every((p) => p.status === SellerOrderStatus.IN_TRANSIT));
  assert.equal(w.told.length, 0);
});

dbTest('a stuck refund is finished on demand, and only once', async (w) => {
  const order = await anOrderAllIn(w.db, SellerOrderStatus.REFUND_PENDING, true);

  const first = await w.service.refund(w.actorId, order.id);
  assert.equal(first.refund_failed, 0);
  assert.ok(first.seller_orders.every((p) => p.status === 'refunded'));

  // Pressing again finds nothing owed rather than paying twice.
  await assert.rejects(
    () => w.service.refund(w.actorId, order.id),
    /waiting on a refund/,
  );
});

dbTest('an unpaid order has nothing to refund', async (w) => {
  const order = await anOrderAllIn(w.db, SellerOrderStatus.CANCELLED_BY_SELLER, false);
  await assert.rejects(
    () => w.service.refund(w.actorId, order.id),
    /never paid/,
  );
});
