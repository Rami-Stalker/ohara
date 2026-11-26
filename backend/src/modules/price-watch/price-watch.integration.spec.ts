import assert from 'node:assert/strict';
import test from 'node:test';
import { Currency, PrismaClient, UserRole } from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { PriceWatchService } from './price-watch.service';

/**
 * «سجل السعر» against real Postgres: the daily row, the history summary and
 * an alert ringing once. Rolled back.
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
test.after(async () => prisma.$disconnect());

function asPrisma(tx: Tx): PrismaService {
  return new Proxy(tx as unknown as Record<string, unknown>, {
    get(target, prop, receiver) {
      if (prop === '$transaction') return async (fn: (t: Tx) => unknown) => fn(tx);
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
}

function dbTest(name: string, body: (tx: Tx, watch: PriceWatchService, notices: string[]) => Promise<void>) {
  test(name, async (t) => {
    if (!reachable) return t.skip('no database reachable');
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          const notices: string[] = [];
          const watch = new PriceWatchService(
            asPrisma(tx),
            { toSyp: async () => { throw new Error('no USD in this test'); } } as never,
            { dispatch: async (_: string, dto: { body: string }) => { notices.push(dto.body); } } as never,
          );
          try {
            await body(tx, watch, notices);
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

async function listing(tx: Tx, price: string) {
  const seller = await tx.user.create({
    data: { name: 'seller', username: `pw_${uniq('s')}`, passwordHash: 'x', role: UserRole.SELLER },
  });
  const category = await tx.category.findFirstOrThrow({ select: { id: true } });
  const product = await tx.product.create({
    data: {
      title: 'فستان سهرة',
      slug: `pw-${uniq('p')}`,
      description: 'A product for the price-history spec.',
      categoryId: category.id,
      status: 'ACTIVE',
    },
  });
  const offer = await tx.sellerOffer.create({
    data: {
      productId: product.id,
      sellerId: seller.id,
      currency: Currency.SYP,
      price,
      stock: 3,
      status: 'ACTIVE',
    },
  });
  return { product, offer };
}

dbTest('a day keeps its lowest and highest across samples', async (tx, watch) => {
  const { product, offer } = await listing(tx, '300000');
  const now = new Date('2026-11-26T10:00:00Z');
  await watch.record([product.id], now);
  await tx.sellerOffer.update({ where: { id: offer.id }, data: { price: '250000' } });
  await watch.record([product.id], new Date('2026-11-26T12:00:00Z'));
  await tx.sellerOffer.update({ where: { id: offer.id }, data: { price: '280000' } });
  await watch.record([product.id], new Date('2026-11-26T14:00:00Z'));

  const [row] = await tx.productPriceDaily.findMany({ where: { productId: product.id } });
  assert.equal(Number(row.lowSyp), 250_000);
  assert.equal(Number(row.highSyp), 300_000);
  assert.equal(Number(row.lastSyp), 280_000);
});

dbTest('an offer with nothing left to sell is not a price', async (tx, watch) => {
  const { product, offer } = await listing(tx, '300000');
  await tx.sellerOffer.update({ where: { id: offer.id }, data: { stock: 0 } });
  const prices = await watch.currentLowSyp([product.id]);
  assert.equal(prices.has(product.id), false);
});

dbTest('the history reports the current price and offers targets under it', async (tx, watch) => {
  const { product } = await listing(tx, '250000');
  const history = await watch.history(product.id, 30);
  assert.equal(history.current?.amount, '250000.0000');
  assert.ok(history.suggested_targets.length > 0);
  assert.ok(history.suggested_targets.every((m) => Number(m!.amount) < 250_000));
});

dbTest('an alert must sit below the price, rings once, and can be re-armed', async (tx, watch, notices) => {
  const { product, offer } = await listing(tx, '300000');
  const buyer = await tx.user.create({
    data: { name: 'buyer', username: `pw_${uniq('b')}`, passwordHash: 'x', role: UserRole.CUSTOMER },
  });
  await assert.rejects(watch.setAlert(buyer.id, product.id, 300_000), /أقل/);
  await watch.setAlert(buyer.id, product.id, 260_000);

  await tx.sellerOffer.update({ where: { id: offer.id }, data: { price: '255000' } });
  await watch.record([product.id]);
  await watch.record([product.id]);
  assert.equal(notices.length, 1);
  const [alert] = await watch.listAlerts(buyer.id);
  assert.equal(alert.triggered, true);

  // Re-arming with a lower price arms it again.
  const again = await watch.setAlert(buyer.id, product.id, 200_000);
  assert.equal(again.triggered, false);
  await watch.removeAlert(buyer.id, product.id);
  assert.deepEqual(await watch.listAlerts(buyer.id), []);
});
