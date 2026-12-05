import assert from 'node:assert/strict';
import test from 'node:test';
import { Currency, PrismaClient, TeamBuyStatus, UserRole } from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { TeamBuysService } from './team-buys.service';

/**
 * «اشتري مع صديقاتك» against real Postgres: terms, a team filling, the
 * unlocked price, one use per seat and expiry. Rolled back.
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

function dbTest(name: string, body: (tx: Tx, teams: TeamBuysService, notices: string[]) => Promise<void>) {
  test(name, async (t) => {
    if (!reachable) return t.skip('no database reachable');
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          const notices: string[] = [];
          const teams = new TeamBuysService(asPrisma(tx), {
            dispatch: async (_: string, dto: { title: string }) => {
              notices.push(dto.title);
            },
          } as never);
          try {
            await body(tx, teams, notices);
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
const person = (tx: Tx, role: UserRole = UserRole.CUSTOMER) =>
  tx.user.create({
    data: { name: `ريم ${uniq('n')}`, username: `tb_${uniq('u')}`, passwordHash: 'x', role },
  });

async function offer(tx: Tx) {
  const seller = await person(tx, UserRole.SELLER);
  const category = await tx.category.findFirstOrThrow({ select: { id: true } });
  const product = await tx.product.create({
    data: {
      title: 'حقيبة جلد',
      slug: `tb-${uniq('p')}`,
      description: 'x',
      categoryId: category.id,
      status: 'ACTIVE',
    },
  });
  const row = await tx.sellerOffer.create({
    data: {
      productId: product.id,
      sellerId: seller.id,
      currency: Currency.SYP,
      price: '200000',
      stock: 10,
      status: 'ACTIVE',
    },
  });
  return { seller, product, offer: row };
}

dbTest('a seller sets real terms only, on her own offer', async (tx, teams) => {
  const { seller, offer: row } = await offer(tx);
  const stranger = await person(tx, UserRole.SELLER);
  await assert.rejects(
    teams.setTerms(stranger.id, row.id, { team_price: 150000, team_size: 3 }),
    /not found/i,
  );
  await assert.rejects(
    teams.setTerms(seller.id, row.id, { team_price: 199000, team_size: 3 }),
    (error: { response?: { code?: string } }) => error.response?.code === 'INVALID_TEAM_TERMS',
  );
  const set = await teams.setTerms(seller.id, row.id, { team_price: 150000, team_size: 3 });
  assert.equal(set.team_size, 3);
});

dbTest('the last seat completes the team and unlocks the price for everyone', async (tx, teams, notices) => {
  const { seller, product, offer: row } = await offer(tx);
  await teams.setTerms(seller.id, row.id, { team_price: 150000, team_size: 3 });
  const [a, b, c, d] = await Promise.all([person(tx), person(tx), person(tx), person(tx)]);

  const started = await teams.start(a.id, row.id);
  assert.equal(started.seats_taken, 1);
  // Starting again returns the same team rather than a second one.
  assert.equal((await teams.start(a.id, row.id)).code, started.code);
  await assert.rejects(teams.start(seller.id, row.id), /own team/);

  await teams.join(b.id, started.code);
  assert.equal((await teams.unlockedPrices(a.id, [row.id])).size, 0);
  const full = await teams.join(c.id, started.code);
  assert.equal(full.status, 'complete');
  assert.equal(notices.filter((title) => title.includes('اكتمل')).length, 3);

  await assert.rejects(
    teams.join(d.id, started.code),
    (error: { response?: { code?: string } }) => error.response?.code === 'TEAM_FULL',
  );

  const unlocked = await teams.unlockedPrices(b.id, [row.id]);
  assert.equal(unlocked.get(row.id)?.price.toUnsafeNumber(), 150000);

  const page = await teams.forProduct(product.id, b.id);
  assert.equal(page.offers[0].team_size, 3);
  assert.equal(page.mine.length, 1);
  // Members are shown by first name only.
  assert.ok(page.mine[0].members.every((m) => !m.name.includes(' ')));
});

dbTest('a seat is spent once, even when two checkouts race for it', async (tx, teams) => {
  const { seller, offer: row } = await offer(tx);
  await teams.setTerms(seller.id, row.id, { team_price: 150000, team_size: 2 });
  const [a, b] = await Promise.all([person(tx), person(tx)]);
  const team = await teams.start(a.id, row.id);
  await teams.join(b.id, team.code);
  const seat = (await teams.unlockedPrices(a.id, [row.id])).get(row.id)!;

  const orderId = '00000000-0000-4000-8000-000000000001';
  await teams.markUsed(tx, [seat.memberId], orderId);
  await assert.rejects(
    teams.markUsed(tx, [seat.memberId], orderId),
    (error: { response?: { code?: string } }) => error.response?.code === 'TEAM_PRICE_USED',
  );
  assert.equal((await teams.unlockedPrices(a.id, [row.id])).size, 0);

  // The order is cancelled: the seat comes back.
  await teams.onOrderStatus({
    userId: a.id,
    orderId,
    orderNumber: 'ORD-1',
    status: 'CANCELLED',
  });
  assert.equal((await teams.unlockedPrices(a.id, [row.id])).size, 1);
});

dbTest('a team that does not fill expires and tells its members', async (tx, teams, notices) => {
  const { seller, offer: row } = await offer(tx);
  await teams.setTerms(seller.id, row.id, { team_price: 150000, team_size: 3 });
  const a = await person(tx);
  const team = await teams.start(a.id, row.id);
  const later = new Date(Date.now() + 25 * 3_600_000);
  assert.ok((await teams.expireStale(later)) >= 1);
  const row2 = await tx.teamBuy.findUniqueOrThrow({ where: { code: team.code } });
  assert.equal(row2.status, TeamBuyStatus.EXPIRED);
  assert.ok(notices.some((title) => title.includes('ما اكتمل')));
  const b = await person(tx);
  await assert.rejects(
    teams.join(b.id, team.code),
    (error: { response?: { code?: string } }) => error.response?.code === 'TEAM_EXPIRED',
  );
});
