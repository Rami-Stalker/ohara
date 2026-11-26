import assert from 'node:assert/strict';
import test from 'node:test';
import { Currency, PrismaClient, UserRole } from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { ProductMatcher } from '../search/product-matcher.service';
import { SearchService } from '../search/search.service';
import { SynonymsService } from '../search/synonyms.service';
import { SavedSearchesService } from './saved-searches.service';

/**
 * «بحث محفوظ» against real Postgres: the real search matcher, a new listing,
 * one digest per day. Rolled back.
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

function dbTest(
  name: string,
  body: (tx: Tx, saved: SavedSearchesService, notices: { title: string; body: string }[]) => Promise<void>,
) {
  test(name, async (t) => {
    if (!reachable) return t.skip('no database reachable');
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          const db = asPrisma(tx);
          const notices: { title: string; body: string }[] = [];
          const search = new SearchService(
            db,
            { recordSearch: () => {} } as never,
            new ProductMatcher(db, new SynonymsService(db)),
            {} as never,
            { catalogFilter: async () => ({}) } as never,
          );
          const saved = new SavedSearchesService(db, search, {
            dispatch: async (_: string, dto: { title: string; body: string }) => {
              notices.push(dto);
            },
          } as never);
          try {
            await body(tx, saved, notices);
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

async function shopper(tx: Tx) {
  return tx.user.create({
    data: { name: 'shopper', username: `ss_${uniq('u')}`, passwordHash: 'x', role: UserRole.CUSTOMER },
  });
}

/** A live listing whose rolled-up price lets the price filter see it. */
async function list(tx: Tx, title: string, price: number) {
  const seller = await tx.user.create({
    data: { name: 'seller', username: `ss_${uniq('s')}`, passwordHash: 'x', role: UserRole.SELLER },
  });
  const category = await tx.category.findFirstOrThrow({ select: { id: true } });
  const product = await tx.product.create({
    data: {
      title,
      slug: `ss-${uniq('p')}`,
      description: title,
      categoryId: category.id,
      status: 'ACTIVE',
      offersCount: 1,
      minPriceSyp: price,
      maxPriceSyp: price,
    },
  });
  await tx.sellerOffer.create({
    data: {
      productId: product.id,
      sellerId: seller.id,
      currency: Currency.SYP,
      price,
      priceSyp: price,
      stock: 2,
      status: 'ACTIVE',
    },
  });
  return product;
}

dbTest('a saved search needs words or filters, and is not saved twice', async (tx, saved) => {
  const user = await shopper(tx);
  await assert.rejects(saved.create(user.id, {}), /words or filters/);
  const first = await saved.create(user.id, { q: 'فستان', filters: { max_price: 500000 } });
  const again = await saved.create(user.id, { q: 'فستان', filters: { max_price: 500000 } });
  assert.equal(first.id, again.id);
  assert.equal((await saved.list(user.id)).length, 1);
});

dbTest('a filters-only search counts new listings inside its price range', async (tx, saved, notices) => {
  const user = await shopper(tx);
  const marker = uniq('m');
  const search = await saved.create(user.id, {
    filters: { min_price: 123_400, max_price: 123_600 },
  });
  // Push the digest window back so the listings below are "new".
  await tx.savedSearch.update({
    where: { id: search.id },
    data: {
      lastNotifiedAt: new Date(Date.now() - 48 * 3_600_000),
      lastOpenedAt: new Date(Date.now() - 48 * 3_600_000),
    },
  });
  await list(tx, `قطعة داخل النطاق ${marker}`, 123_500);
  await list(tx, `قطعة خارج النطاق ${marker}`, 900_000);

  const [row] = await saved.list(user.id);
  assert.equal(row.new_count, 1);

  assert.equal(await saved.sendDigests(), 1);
  assert.equal(notices.length, 1);
  assert.match(notices[0].body, /داخل النطاق/);
  // Once a day: an immediate second pass sends nothing.
  assert.equal(await saved.sendDigests(), 0);

  await saved.opened(user.id, search.id);
  assert.equal((await saved.list(user.id))[0].new_count, 0);
});

dbTest('a muted search is listed but never digests', async (tx, saved, notices) => {
  const user = await shopper(tx);
  const search = await saved.create(user.id, { filters: { min_price: 777_000, max_price: 777_100 } });
  await saved.update(user.id, search.id, { notify: false });
  await tx.savedSearch.update({
    where: { id: search.id },
    data: { lastNotifiedAt: new Date(Date.now() - 48 * 3_600_000) },
  });
  await list(tx, `قطعة ${uniq('x')}`, 777_050);
  assert.equal(await saved.sendDigests(), 0);
  assert.equal(notices.length, 0);
});

dbTest('nobody reads or deletes another woman’s search', async (tx, saved) => {
  const owner = await shopper(tx);
  const stranger = await shopper(tx);
  const search = await saved.create(owner.id, { q: 'شنطة' });
  await assert.rejects(saved.update(stranger.id, search.id, { notify: false }), /not found/i);
  await saved.remove(stranger.id, search.id);
  assert.equal((await saved.list(owner.id)).length, 1);
});
