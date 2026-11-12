import assert from 'node:assert/strict';
import test from 'node:test';
import { PrismaClient, UserRole } from '@prisma/client';

import { AuthUser } from '../../common/decorators/current-user.decorator';
import { PrismaService } from '../../prisma/prisma.service';
import { AdminSearchService } from './admin-search.service';

/** The console's one search box, against real Postgres. Rolled back. */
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

function dbTest(name: string, body: (tx: Tx, search: AdminSearchService) => Promise<void>) {
  test(name, async (t) => {
    if (!reachable) {
      t.skip('no database reachable');
      return;
    }
    let failure: unknown;
    try {
      await prisma.$transaction(async (tx) => {
        try {
          await body(tx, new AdminSearchService(tx as unknown as PrismaService));
        } catch (error) {
          failure = error;
        }
        throw new Rollback();
      });
    } catch (error) {
      if (!(error instanceof Rollback)) throw error;
    }
    if (failure) throw failure;
  });
}

let seq = 0;
async function staff(tx: Tx, role: UserRole): Promise<AuthUser> {
  seq += 1;
  const user = await tx.user.create({
    data: {
      name: `srch-${role}-${seq}`,
      username: `srch_${Date.now()}_${seq}`,
      phone: `+9639${Math.floor(10000000 + Math.random() * 89999999)}`,
      passwordHash: 'x',
      role,
    },
  });
  return { id: user.id, phone: user.phone, role };
}

dbTest('a number typed the way people say it finds the account and her ticket', async (tx, search) => {
  const root = await staff(tx, UserRole.SUPER_ADMIN);
  const local = String(Math.floor(10000000 + Math.random() * 89999999));
  const customer = await tx.user.create({
    data: {
      name: 'srch customer',
      username: `srch_c_${Date.now()}`,
      phone: `+9639${local}`,
      passwordHash: 'x',
    },
  });
  const ticket = await tx.supportTicket.create({
    data: { userId: customer.id, subject: 'طلبي ما وصل' },
  });

  // «09…» with a space, as it is read out on the phone.
  const typed = `09${local.slice(0, 2)} ${local.slice(2)}`;
  const { hits } = await search.search(root, typed);

  const user = hits.find((h) => h.section === 'users' && h.id === customer.id);
  const support = hits.find((h) => h.section === 'support' && h.id === ticket.id);
  assert.ok(user, 'the account was not found by its number');
  assert.ok(support, 'her ticket was not found by her number');
  // The ticket opens on her number, not on a subject a hundred others share.
  assert.equal(support.query, customer.phone);
});

dbTest('a seat finds only what it may open', async (tx, search) => {
  const agent = await staff(tx, UserRole.SUPPORT);
  const marker = `srchmark${Date.now()}`;
  await tx.user.create({
    data: {
      name: marker,
      username: `${marker}_u`,
      phone: `+9639${Math.floor(10000000 + Math.random() * 89999999)}`,
      passwordHash: 'x',
    },
  });

  const { hits } = await search.search(agent, marker);
  // Support holds no `user:manage`, so the users list is not hers to search.
  assert.equal(hits.some((h) => h.section === 'users'), false);
  assert.equal(hits.some((h) => h.section === 'products'), false);
});

dbTest('a letter or two asks nothing of the database', async (tx, search) => {
  const root = await staff(tx, UserRole.SUPER_ADMIN);
  assert.deepEqual((await search.search(root, ' a ')).hits, []);
});
