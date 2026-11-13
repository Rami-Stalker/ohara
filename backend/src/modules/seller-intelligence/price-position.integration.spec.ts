import assert from 'node:assert/strict';
import test from 'node:test';
import {
  Currency,
  OfferStatus,
  PrismaClient,
  ProductStatus,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { PricePositionService } from './advisor/price-position.service';

/** Her listings against rivals on the same catalogue piece. Rolled back. */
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

test('each listing is placed against live rivals, in her own currency', async (t) => {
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
                username: `pp_${tag}_${u}`,
                phone: `+9639${String(Math.floor(10000000 + Math.random() * 89999999))}`,
                passwordHash: 'x',
                role: UserRole.SELLER,
              },
            });
          const [me, a, b] = await Promise.all([
            seller('me'),
            seller('a'),
            seller('b'),
          ]);
          const category = await tx.category.create({
            data: { slug: `pp-cat-${u}`, nameAr: 'فئة', nameEn: 'Cat' },
          });
          const product = (title: string) =>
            tx.product.create({
              data: {
                slug: `pp-${title}-${u}`,
                title,
                description: 'وصف',
                categoryId: category.id,
                status: ProductStatus.ACTIVE,
              },
            });
          const offer = (
            productId: string,
            sellerId: string,
            priceSyp: number,
            extra: { currency?: Currency; price?: number; stock?: number } = {},
          ) =>
            tx.sellerOffer.create({
              data: {
                productId,
                sellerId,
                currency: extra.currency ?? Currency.SYP,
                price: extra.price ?? priceSyp,
                priceSyp,
                stock: extra.stock ?? 5,
                status: OfferStatus.ACTIVE,
              },
            });

          // Dear: she is at 120k, rivals at 100k and 110k.
          const dress = await product('dress');
          const dear = await offer(dress.id, me.id, 120_000);
          await offer(dress.id, a.id, 100_000);
          await offer(dress.id, b.id, 110_000);

          // Far below: she prices in dollars at 5 ($1 = 10,000), the only
          // rival at 80k. She could charge $7.76 and still be cheapest.
          const scarf = await product('scarf');
          const cheap = await offer(scarf.id, me.id, 50_000, {
            currency: Currency.USD,
            price: 5,
          });
          await offer(scarf.id, a.id, 80_000);

          // Already cheapest, by a small margin.
          const bag = await product('bag');
          await offer(bag.id, me.id, 95_000);
          await offer(bag.id, b.id, 100_000);

          // A rival with nothing on the shelf is not competition.
          const belt = await product('belt');
          await offer(belt.id, me.id, 100_000);
          await offer(belt.id, a.id, 10_000, { stock: 0 });

          // Nobody else sells it.
          const ring = await product('ring');
          await offer(ring.id, me.id, 30_000);

          const standings = await new PricePositionService(
            tx as unknown as PrismaService,
          ).standings(me.id);

          assert.deepEqual(
            standings.map((s) => s.position),
            ['above', 'room_to_raise', 'cheapest'],
            'dearest first; the belt and ring have no live rival',
          );
          const [first, second, third] = standings;

          assert.equal(first.offerId, dear.id);
          assert.equal(first.rivals, 2);
          assert.equal(first.cheaperRivals, 2);
          assert.equal(first.gapPercent, 20);
          assert.equal(first.rivalLow.toFixed(), '100000');
          assert.equal(first.suggestedPrice, null);

          assert.equal(second.offerId, cheap.id);
          assert.equal(second.currency, Currency.USD);
          assert.equal(second.gapPercent, -37.5);
          assert.equal(second.rivalLow.toFixed(), '8');
          assert.equal(second.suggestedPrice?.toFixed(), '7.76');

          assert.equal(third.productId, bag.id);
          assert.equal(third.cheaperRivals, 0);
          assert.equal(third.gapPercent, -5);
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
