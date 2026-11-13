import assert from 'node:assert/strict';
import test from 'node:test';
import {
  Currency,
  OfferStatus,
  PrismaClient,
  ProductStatus,
  SellerOrderStatus,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';
import { PrepAlertsService } from './prep-alerts.service';
import { prepareBy, prepStateOf } from './prep-deadline';

/** A parcel's preparation deadline, and the notice before it passes. */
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

const HOUR = 60 * 60_000;
const DAY = 24 * HOUR;

test('the slowest piece sets the promise, counted from when she took the order', () => {
  const created = new Date('2026-11-10T08:00:00Z');
  const confirmed = new Date('2026-11-10T12:00:00Z');
  const parcel = {
    createdAt: created,
    confirmedAt: confirmed,
    items: [{ offer: { handlingDays: 1 } }, { offer: { handlingDays: 3 } }, { offer: null }],
  };
  assert.equal(prepareBy(parcel).getTime(), confirmed.getTime() + 3 * DAY);
  // Before she confirms, from when it arrived.
  assert.equal(
    prepareBy({ ...parcel, confirmedAt: null }).getTime(),
    created.getTime() + 3 * DAY,
  );
});

test('due soon within half a day, late after, and nothing once it has left her', () => {
  const deadline = new Date('2026-11-13T12:00:00Z');
  const at = (iso: string) => new Date(iso);
  const preparing = { status: SellerOrderStatus.PREPARING };
  assert.equal(prepStateOf(preparing, deadline, at('2026-11-12T12:00:00Z')), 'on_time');
  assert.equal(prepStateOf(preparing, deadline, at('2026-11-13T02:00:00Z')), 'due_soon');
  assert.equal(prepStateOf(preparing, deadline, at('2026-11-13T13:00:00Z')), 'late');
  assert.equal(
    prepStateOf({ status: SellerOrderStatus.READY_TO_SHIP }, deadline, at('2026-11-14T00:00:00Z')),
    null,
  );
});

test('she is told once about each parcel due, and not about the ones with time', async (t) => {
  if (!reachable) {
    t.skip('no database reachable');
    return;
  }
  let failure: unknown;
  try {
    await prisma.$transaction(
      async (tx: Tx) => {
        try {
          const told: Array<{ userId: string; title: string }> = [];
          const alerts = new PrepAlertsService(tx as unknown as PrismaService, {
            notifyAccount: async (n: { userId: string; title: string }) => {
              told.push(n);
            },
          } as unknown as NotificationsService);

          const u = `${Date.now()}${Math.floor(Math.random() * 1e6)}`;
          const seller = await tx.user.create({
            data: {
              name: 'بوتيك',
              username: `prep_${u}`,
              phone: `+9639${String(Math.floor(10000000 + Math.random() * 89999999))}`,
              passwordHash: 'x',
              role: UserRole.SELLER,
            },
          });
          const category = await tx.category.create({
            data: { slug: `prep-cat-${u}`, nameAr: 'فئة', nameEn: 'Cat' },
          });
          const product = await tx.product.create({
            data: {
              slug: `prep-p-${u}`,
              title: 'فستان',
              description: 'وصف',
              categoryId: category.id,
              status: ProductStatus.ACTIVE,
              offers: {
                create: {
                  sellerId: seller.id,
                  currency: Currency.SYP,
                  price: '100000',
                  stock: 5,
                  handlingDays: 2,
                  status: OfferStatus.ACTIVE,
                  isActive: true,
                },
              },
            },
            include: { offers: true },
          });
          const now = new Date();
          const parcel = async (createdAgo: number, n: string) =>
            tx.order.create({
              data: {
                number: `ORD-${u}-${n}`,
                currency: Currency.SYP,
                fxRate: '13000',
                itemsSubtotal: '100000',
                shippingTotal: '0',
                grandTotal: '100000',
                recipientName: 'ريم',
                recipientPhone: '+963900000000',
                governorate: 'دمشق',
                city: 'دمشق',
                addressLine: 'المزة',
                createdAt: new Date(now.getTime() - createdAgo),
                sellerOrders: {
                  create: {
                    number: `SO-${u}-${n}`,
                    sellerId: seller.id,
                    status: SellerOrderStatus.PREPARING,
                    currency: Currency.SYP,
                    itemsSubtotal: '100000',
                    shippingCost: '0',
                    commissionBase: '100000',
                    commissionAmount: '10000',
                    sellerNet: '90000',
                    createdAt: new Date(now.getTime() - createdAgo),
                    items: {
                      create: {
                        productId: product.id,
                        offerId: product.offers[0].id,
                        titleSnapshot: 'فستان',
                        sellerSnapshot: 'بائعة',
                        currency: Currency.SYP,
                        unitPrice: '100000',
                        quantity: 1,
                        lineTotal: '100000',
                      },
                    },
                  },
                },
              },
            });
          await parcel(2 * DAY + HOUR, 'late'); // two days promised, past
          await parcel(2 * DAY - 6 * HOUR, 'soon'); // six hours left
          await parcel(HOUR, 'fresh'); // nearly two days left

          await alerts.alertDue(now);
          const mine = told.filter((n) => n.userId === seller.id);
          assert.equal(mine.length, 1);
          assert.match(mine[0].title, /متأخر/);
          const alerted = await tx.sellerOrder.findMany({
            where: { sellerId: seller.id, prepAlertedAt: { not: null } },
            select: { number: true },
          });
          assert.deepEqual(
            alerted.map((row) => row.number).sort(),
            [`SO-${u}-late`, `SO-${u}-soon`],
          );

          // The next hour: nothing new to say.
          await alerts.alertDue(new Date(now.getTime() + HOUR));
          assert.equal(told.filter((n) => n.userId === seller.id).length, 1);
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
