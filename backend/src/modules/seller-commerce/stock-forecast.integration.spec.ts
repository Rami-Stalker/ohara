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
import { StockForecastService } from './stock-forecast.service';

/** Stock read against how fast it sells, against real Postgres. Rolled back. */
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

interface World {
  tx: Tx;
  forecast: StockForecastService;
  told: Array<{ userId: string; title: string; body: string }>;
}

function dbTest(name: string, body: (world: World) => Promise<void>) {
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
            const told: World['told'] = [];
            await body({
              tx,
              told,
              forecast: new StockForecastService(tx as unknown as PrismaService, {
                notifyAccount: async (n: World['told'][number]) => {
                  told.push(n);
                },
              } as unknown as NotificationsService),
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

let seq = 0;
const uniq = () => `${Date.now()}${(seq += 1)}${Math.floor(Math.random() * 1e6)}`;

async function shop(tx: Tx) {
  const u = uniq();
  const seller = await tx.user.create({
    data: {
      name: 'بوتيك',
      username: `sf_s_${u}`,
      phone: `+9639${String(Math.floor(10000000 + Math.random() * 89999999))}`,
      passwordHash: 'x',
      role: UserRole.SELLER,
    },
  });
  const category = await tx.category.create({
    data: { slug: `sf-cat-${u}`, nameAr: 'فئة', nameEn: 'Cat' },
  });
  return { seller, category };
}

async function listing(
  tx: Tx,
  ids: { sellerId: string; categoryId: string },
  stock: number,
  handlingDays = 2,
) {
  const product = await tx.product.create({
    data: {
      slug: `sf-p-${uniq()}`,
      title: `قطعة ${stock}`,
      description: 'وصف',
      categoryId: ids.categoryId,
      status: ProductStatus.ACTIVE,
      offers: {
        create: {
          sellerId: ids.sellerId,
          currency: Currency.SYP,
          price: '100000',
          stock,
          handlingDays,
          status: stock === 0 ? OfferStatus.OUT_OF_STOCK : OfferStatus.ACTIVE,
          isActive: true,
        },
      },
    },
    include: { offers: true },
  });
  return { product, offer: product.offers[0] };
}

/** [units] sold in the last few days, in one order. */
async function sell(
  tx: Tx,
  ids: { sellerId: string; productId: string; offerId: string },
  units: number,
  status: SellerOrderStatus = SellerOrderStatus.DELIVERED,
) {
  await tx.order.create({
    data: {
      number: `ORD-${uniq()}`,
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
      sellerOrders: {
        create: {
          number: `SO-${uniq()}`,
          sellerId: ids.sellerId,
          status,
          currency: Currency.SYP,
          itemsSubtotal: '100000',
          shippingCost: '0',
          commissionBase: '100000',
          commissionAmount: '10000',
          sellerNet: '90000',
          items: {
            create: {
              productId: ids.productId,
              offerId: ids.offerId,
              titleSnapshot: 'قطعة',
              sellerSnapshot: 'بائعة',
              currency: Currency.SYP,
              unitPrice: '100000',
              quantity: units,
              lineTotal: '100000',
            },
          },
        },
      },
    },
  });
}

dbTest('thirty left at eight a day is urgent; nine left of a slow seller is not', async ({ tx, forecast }) => {
  const { seller, category } = await shop(tx);
  const ids = { sellerId: seller.id, categoryId: category.id };

  const fast = await listing(tx, ids, 30);
  await sell(tx, { sellerId: seller.id, productId: fast.product.id, offerId: fast.offer.id }, 224);
  const slow = await listing(tx, ids, 9);
  await sell(tx, { sellerId: seller.id, productId: slow.product.id, offerId: slow.offer.id }, 1);

  const risks = await forecast.atRisk(seller.id, 10);
  const ids_ = risks.map((risk) => risk.offerId);
  // 224 in 28 days is 8 a day: 30 lasts under four days, inside her
  // two days of preparation plus five to restock.
  assert.ok(ids_.includes(fast.offer.id), 'the fast seller is at risk');
  const fastRisk = risks.find((risk) => risk.offerId === fast.offer.id)!;
  assert.ok(Math.abs((fastRisk.daysLeft ?? 0) - 3.75) < 0.01);
  // 9 at one a month lasts most of a year. The old rule called it urgent.
  assert.equal(ids_.includes(slow.offer.id), false);
});

dbTest('cancelled orders are not demand', async ({ tx, forecast }) => {
  const { seller, category } = await shop(tx);
  const item = await listing(tx, { sellerId: seller.id, categoryId: category.id }, 20);
  await sell(
    tx,
    { sellerId: seller.id, productId: item.product.id, offerId: item.offer.id },
    500,
    SellerOrderStatus.CANCELLED_BY_CUSTOMER,
  );
  const risks = await forecast.atRisk(seller.id, 10);
  assert.equal(risks.some((risk) => risk.offerId === item.offer.id), false);
});

dbTest('she is told once, not every morning', async ({ tx, forecast, told }) => {
  const { seller, category } = await shop(tx);
  const gone = await listing(tx, { sellerId: seller.id, categoryId: category.id }, 0);
  await sell(tx, { sellerId: seller.id, productId: gone.product.id, offerId: gone.offer.id }, 6);

  const now = new Date();
  await forecast.alertDue(now);
  const mine = () => told.filter((notice) => notice.userId === seller.id);
  assert.equal(mine().length, 1);
  assert.match(mine()[0].body, /خلص/);

  // Tomorrow: still sold out, still told nothing new.
  await forecast.alertDue(new Date(now.getTime() + 24 * 60 * 60_000));
  assert.equal(mine().length, 1);
  // Four days on, it is worth saying again.
  await forecast.alertDue(new Date(now.getTime() + 4 * 24 * 60 * 60_000));
  assert.equal(mine().length, 2);
});
