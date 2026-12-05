import assert from 'node:assert/strict';
import test from 'node:test';
import {
  Currency,
  FulfilmentMode,
  OrderStatus,
  PrismaClient,
  ReviewStatus,
  SellerOrderStatus,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { ReviewSummaryService } from '../review-summary/review-summary.service';
import { SmartShoppingService } from './smart-shopping.service';

/**
 * Feature 8 against real Postgres: the review summary cache, «أكملي الإطلالة»
 * from real co-purchases, and «خلص عندكِ؟». Rolled back.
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
      if (prop === '$transaction') {
        return async (arg: unknown) =>
          typeof arg === 'function'
            ? (arg as (t: Tx) => unknown)(tx)
            : Promise.all(arg as Promise<unknown>[]);
      }
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
}

interface World {
  tx: Tx;
  smart: SmartShoppingService;
  summaries: ReviewSummaryService;
  notices: string[];
}

function dbTest(name: string, body: (world: World) => Promise<void>) {
  test(name, async (t) => {
    if (!reachable) return t.skip('no database reachable');
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          const db = asPrisma(tx);
          const notices: string[] = [];
          const smart = new SmartShoppingService(db, {
            dispatch: async (_: string, dto: { title: string }) => {
              notices.push(dto.title);
            },
          } as never);
          const summaries = new ReviewSummaryService(db, { get: () => undefined } as never);
          try {
            await body({ tx, smart, summaries, notices });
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
    data: { name: `sm-${uniq('n')}`, username: `sm_${uniq('u')}`, passwordHash: 'x', role },
  });

async function listing(tx: Tx, sellerId: string, categorySlug?: string) {
  const category = categorySlug
    ? await tx.category.findFirstOrThrow({ where: { slug: categorySlug }, select: { id: true } })
    : await tx.category.create({
        data: { nameAr: 'قسم', nameEn: 'Dept', slug: `cat-${uniq('c')}` },
        select: { id: true },
      });
  const product = await tx.product.create({
    data: {
      title: `قطعة ${uniq('t')}`,
      slug: `sm-${uniq('p')}`,
      description: 'x',
      categoryId: category.id,
      status: 'ACTIVE',
    },
  });
  const offer = await tx.sellerOffer.create({
    data: {
      productId: product.id,
      sellerId,
      currency: Currency.SYP,
      price: '100000',
      stock: 5,
      status: 'ACTIVE',
    },
  });
  return { product, offer };
}

async function deliveredOrder(
  tx: Tx,
  userId: string,
  sellerId: string,
  lines: { productId: string; offerId: string; title: string }[],
  deliveredAt = new Date(),
) {
  const order = await tx.order.create({
    data: {
      number: `ORD-${uniq('o').slice(-12)}`,
      userId,
      status: OrderStatus.DELIVERED,
      currency: Currency.SYP,
      fxRate: '13000',
      itemsSubtotal: '100000',
      discountTotal: '0',
      shippingTotal: '0',
      grandTotal: '100000',
      recipientName: 'x',
      recipientPhone: '+963900000000',
      governorate: 'دمشق',
      city: 'دمشق',
      addressLine: 'x',
    },
  });
  await tx.sellerOrder.create({
    data: {
      orderId: order.id,
      number: `${order.number}-1`,
      sellerId,
      status: SellerOrderStatus.DELIVERED,
      deliveredAt,
      fulfilmentMode: FulfilmentMode.PLATFORM_COURIER,
      currency: Currency.SYP,
      itemsSubtotal: '100000',
      commissionBase: '100000',
      commissionAmount: '10000',
      sellerNet: '90000',
      items: {
        create: lines.map((line) => ({
          productId: line.productId,
          offerId: line.offerId,
          titleSnapshot: line.title,
          sellerSnapshot: 'x',
          currency: Currency.SYP,
          unitPrice: '100000',
          quantity: 1,
          lineTotal: '100000',
        })),
      },
    },
  });
  return order;
}

dbTest('the review summary appears at three reviews and follows new ones', async ({ tx, summaries }) => {
  const seller = await person(tx, UserRole.SELLER);
  const { product } = await listing(tx, seller.id);
  const review = async (rating: number, body: string, fit: 'RUNS_SMALL' | 'TRUE_TO_SIZE') => {
    const user = await person(tx);
    await tx.productReview.create({
      data: { productId: product.id, userId: user.id, rating, body, fit, status: ReviewStatus.APPROVED },
    });
  };
  await review(5, 'الخامة ممتازة', 'RUNS_SMALL');
  await review(4, 'القماش رائع', 'RUNS_SMALL');
  assert.equal(await summaries.forProduct(product.id), null);
  await review(5, 'حلو كتير', 'RUNS_SMALL');
  const first = await summaries.forProduct(product.id);
  assert.equal(first?.reviews_count, 3);
  assert.equal(first?.generated_by, 'rules');
  assert.match(first!.summary, /المقاس صغير/);
  assert.ok(first!.praised.some((p) => p.key === 'quality'));
  await review(5, 'ممتاز', 'TRUE_TO_SIZE');
  assert.equal((await summaries.forProduct(product.id))?.reviews_count, 4);
});

dbTest('the rest of the look comes from what was bought together, never the same department', async ({ tx, smart }) => {
  const seller = await person(tx, UserRole.SELLER);
  const dress = await listing(tx, seller.id);
  const bag = await listing(tx, seller.id);
  const shoes = await listing(tx, seller.id);
  const buyer = await person(tx);
  await deliveredOrder(tx, buyer.id, seller.id, [
    { productId: dress.product.id, offerId: dress.offer.id, title: 'فستان' },
    { productId: bag.product.id, offerId: bag.offer.id, title: 'شنطة' },
  ]);
  const look = await smart.completeTheLook(dress.product.id, 4);
  const ids = look.products.map((p) => (p as { id: string }).id);
  assert.equal(ids[0], bag.product.id);
  assert.ok(ids.includes(shoes.product.id), 'the boutique fills the rest');
  assert.ok(!ids.includes(dress.product.id));
});

dbTest('a beauty product delivered six weeks ago earns one reminder', async ({ tx, smart, notices }) => {
  const seller = await person(tx, UserRole.SELLER);
  const serum = await listing(tx, seller.id, 'beauty');
  const buyer = await person(tx);
  await deliveredOrder(
    tx,
    buyer.id,
    seller.id,
    [{ productId: serum.product.id, offerId: serum.offer.id, title: 'سيروم' }],
    new Date(Date.now() - 50 * 86_400_000),
  );
  assert.ok((await smart.sendReplenishReminders()) >= 1);
  assert.ok(notices.includes('خلص عندكِ؟'));
  const before = notices.length;
  await smart.sendReplenishReminders();
  assert.equal(notices.length, before);
});
