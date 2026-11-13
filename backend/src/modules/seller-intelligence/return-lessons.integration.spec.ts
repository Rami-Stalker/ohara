import assert from 'node:assert/strict';
import test from 'node:test';
import {
  Currency,
  PrismaClient,
  ProductStatus,
  ReturnReason,
  ReviewFit,
  ReviewStatus,
  SellerOrderStatus,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { fixFor, ReturnLessonsService } from './advisor/return-lessons.service';

/** Her returns, read as fixes to her listings. Rolled back. */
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

test('the reviews decide which way a size problem runs, when most agree', () => {
  assert.equal(
    fixFor(ReturnReason.SIZE_ISSUE, { small: 5, trueToSize: 1, large: 0 }),
    'size_runs_small',
  );
  assert.equal(
    fixFor(ReturnReason.SIZE_ISSUE, { small: 2, trueToSize: 2, large: 2 }),
    'size_guidance',
  );
  assert.equal(fixFor(ReturnReason.SIZE_ISSUE, null), 'size_guidance');
  assert.equal(fixFor(ReturnReason.DAMAGED_IN_TRANSIT, null), 'packaging');
});

test('a reason that recurs becomes a lesson; a change of mind does not', async (t) => {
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
          const user = (role: UserRole, tag: string) =>
            tx.user.create({
              data: {
                name: tag,
                username: `rl_${tag}_${u}`,
                phone: `+9639${String(Math.floor(10000000 + Math.random() * 89999999))}`,
                passwordHash: 'x',
                role,
              },
            });
          const seller = await user(UserRole.SELLER, 's');
          const buyer = await user(UserRole.CUSTOMER, 'b');
          const category = await tx.category.create({
            data: { slug: `rl-cat-${u}`, nameAr: 'فئة', nameEn: 'Cat' },
          });
          const product = (title: string) =>
            tx.product.create({
              data: {
                slug: `rl-${title}-${u}`,
                title,
                description: 'وصف',
                categoryId: category.id,
                status: ProductStatus.ACTIVE,
              },
            });
          const dress = await product('dress');
          const scarf = await product('scarf');

          let n = 0;
          /** A delivered sale of one piece, optionally returned for [reason]. */
          const sale = async (productId: string, reason?: ReturnReason) => {
            n += 1;
            const order = await tx.order.create({
              data: {
                number: `ORD-${u}-${n}`,
                userId: buyer.id,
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
                    number: `SO-${u}-${n}`,
                    sellerId: seller.id,
                    status: SellerOrderStatus.DELIVERED,
                    currency: Currency.SYP,
                    itemsSubtotal: '100000',
                    shippingCost: '0',
                    commissionBase: '100000',
                    commissionAmount: '10000',
                    sellerNet: '90000',
                    items: {
                      create: {
                        productId,
                        titleSnapshot: 'قطعة',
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
              include: { sellerOrders: { include: { items: true } } },
            });
            if (!reason) return;
            const parcel = order.sellerOrders[0];
            await tx.returnRequest.create({
              data: {
                number: `RET-${u}-${n}`,
                sellerOrderId: parcel.id,
                requestedById: buyer.id,
                reason,
                currency: Currency.SYP,
                windowClosesAt: new Date(Date.now() + 7 * 86_400_000),
                items: { create: { orderItemId: parcel.items[0].id, quantity: 1 } },
              },
            });
          };

          // The dress: ten sold, three back for size. The scarf: two back
          // because she changed her mind.
          for (let i = 0; i < 7; i += 1) await sale(dress.id);
          for (let i = 0; i < 3; i += 1) await sale(dress.id, ReturnReason.SIZE_ISSUE);
          for (let i = 0; i < 2; i += 1) await sale(scarf.id, ReturnReason.CHANGED_MIND);
          // Reviews agree the dress runs small.
          for (const fit of [ReviewFit.RUNS_SMALL, ReviewFit.RUNS_SMALL, ReviewFit.TRUE_TO_SIZE]) {
            const reviewer = await user(UserRole.CUSTOMER, `r${Math.random().toString(36).slice(2, 7)}`);
            await tx.productReview.create({
              data: {
                productId: dress.id,
                userId: reviewer.id,
                rating: 3,
                status: ReviewStatus.APPROVED,
                fit,
              },
            });
          }

          const lessons = await new ReturnLessonsService(
            tx as unknown as PrismaService,
          ).lessons(seller.id);

          assert.equal(lessons.length, 1, 'only the dress is a lesson');
          const [lesson] = lessons;
          assert.equal(lesson.productId, dress.id);
          assert.equal(lesson.reason, ReturnReason.SIZE_ISSUE);
          assert.equal(lesson.returned, 3);
          assert.equal(lesson.sold, 10);
          assert.equal(lesson.fix, 'size_runs_small');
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
