import assert from 'node:assert/strict';
import test from 'node:test';
import { PrismaClient, UserRole } from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { QUICK_REPLY_LIMIT, QuickRepliesService } from './quick-replies.service';

/** A shop's ready replies: hers alone, capped, most used first. Rolled back. */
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
test.after(() => prisma.$disconnect());
class Rollback extends Error {}
type Tx = Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

/** Nested transactions flattened onto the one the test rolls back. */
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

test('ready replies stay with their shop, capped, most used first', async (t) => {
  if (!reachable) {
    t.skip('no database reachable');
    return;
  }
  let failure: unknown;
  try {
    await prisma.$transaction(
      async (tx: Tx) => {
        try {
          const u = `${Date.now()}${Math.floor(Math.random() * 1e6)}`;
          const seller = (tag: string) =>
            tx.user.create({
              data: {
                name: tag,
                username: `qr_${tag}_${u}`,
                phone: `+9639${String(Math.floor(10000000 + Math.random() * 89999999))}`,
                passwordHash: 'x',
                role: UserRole.SELLER,
              },
            });
          const [mine, rival] = await Promise.all([seller('me'), seller('r')]);
          const service = new QuickRepliesService(asPrisma(tx));

          const stock = await service.create(mine.id, {
            title: '  متوفر  ',
            body: 'أهلين {الاسم}، القطعة متوفرة',
          });
          assert.equal(stock.title, 'متوفر', 'trimmed');
          const delivery = await service.create(mine.id, {
            title: 'التوصيل',
            body: 'التوصيل ٢-٣ أيام',
          });

          // Used twice, it rises above the one made first.
          await service.markUsed(mine.id, delivery.id);
          await service.markUsed(mine.id, delivery.id);
          const listed = await service.list(mine.id);
          assert.deepEqual(
            listed.map((r) => r.id),
            [delivery.id, stock.id],
          );

          // Another shop can neither see nor touch them.
          assert.equal((await service.list(rival.id)).length, 0);
          await assert.rejects(
            () => service.update(rival.id, stock.id, { body: 'x' }),
            /not found/i,
          );
          await assert.rejects(() => service.remove(rival.id, stock.id), /not found/i);
          await assert.rejects(() => service.markUsed(rival.id, stock.id), /not found/i);

          // Blank once trimmed is refused.
          await assert.rejects(
            () => service.update(mine.id, stock.id, { body: '   ' }),
            /فاضيين/,
          );

          const edited = await service.update(mine.id, stock.id, {
            body: 'متوفرة بكل المقاسات',
          });
          assert.equal(edited.body, 'متوفرة بكل المقاسات');
          assert.equal(edited.title, 'متوفر');

          // The cap holds.
          await tx.sellerQuickReply.createMany({
            data: Array.from({ length: QUICK_REPLY_LIMIT - 2 }, (_, i) => ({
              sellerId: mine.id,
              title: `رد ${i}`,
              body: 'نص',
            })),
          });
          await assert.rejects(
            () => service.create(mine.id, { title: 'زيادة', body: 'نص' }),
            /أقصى عدد/,
          );

          await service.remove(mine.id, stock.id);
          assert.equal(
            await tx.sellerQuickReply.count({ where: { sellerId: mine.id } }),
            QUICK_REPLY_LIMIT - 1,
          );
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
