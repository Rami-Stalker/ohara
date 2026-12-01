import assert from 'node:assert/strict';
import test from 'node:test';
import {
  Currency,
  FulfilmentMode,
  OrderStatus,
  PrismaClient,
  SellerOrderStatus,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { ProductQuestionsService } from './product-questions.service';

/**
 * «أسئلة وأجوبة» against real Postgres: who may answer, the order answers are
 * shown in, «مفيد», and moderation. Rolled back.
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

function dbTest(name: string, body: (tx: Tx, qa: ProductQuestionsService, notices: string[]) => Promise<void>) {
  test(name, async (t) => {
    if (!reachable) return t.skip('no database reachable');
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          const notices: string[] = [];
          const qa = new ProductQuestionsService(asPrisma(tx), {
            dispatch: async (_: string, dto: { title: string }) => {
              notices.push(dto.title);
            },
          } as never);
          try {
            await body(tx, qa, notices);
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
    data: { name: `qa-${uniq('n')}`, username: `qa_${uniq('u')}`, passwordHash: 'x', role },
  });

async function listing(tx: Tx) {
  const seller = await person(tx, UserRole.SELLER);
  const category = await tx.category.findFirstOrThrow({ select: { id: true } });
  const product = await tx.product.create({
    data: {
      title: 'فستان صيفي',
      slug: `qa-${uniq('p')}`,
      description: 'x',
      categoryId: category.id,
      status: 'ACTIVE',
    },
  });
  await tx.sellerOffer.create({
    data: {
      productId: product.id,
      sellerId: seller.id,
      currency: Currency.SYP,
      price: '100000',
      stock: 5,
      status: 'ACTIVE',
    },
  });
  return { seller, product };
}

/** A woman who received the product. */
async function buyer(tx: Tx, productId: string, sellerId: string) {
  const user = await person(tx);
  const order = await tx.order.create({
    data: {
      number: `ORD-${uniq('o').slice(-12)}`,
      userId: user.id,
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
      fulfilmentMode: FulfilmentMode.PLATFORM_COURIER,
      currency: Currency.SYP,
      itemsSubtotal: '100000',
      commissionBase: '100000',
      commissionAmount: '10000',
      sellerNet: '90000',
      items: {
        create: {
          productId,
          titleSnapshot: 'فستان صيفي',
          sellerSnapshot: 'x',
          currency: Currency.SYP,
          unitPrice: '100000',
          quantity: 1,
          lineTotal: '100000',
        },
      },
    },
  });
  return user;
}

dbTest('the boutique and a buyer may answer; a stranger may not', async (tx, qa, notices) => {
  const { seller, product } = await listing(tx);
  const asker = await person(tx);
  const owner = await buyer(tx, product.id, seller.id);
  const stranger = await person(tx);

  const question = await qa.ask(asker.id, product.id, 'هل القماش شفاف؟');
  assert.ok(notices.some((t) => t.includes('سؤال جديد')));

  await qa.answer(owner.id, question.id, 'لا، مبطّن ومريح');
  const after = await qa.answer(seller.id, question.id, 'مبطّن بالكامل');
  // The boutique's answer leads, whatever order they came in.
  assert.deepEqual(after.answers.map((a) => a.author_kind), ['seller', 'buyer']);
  assert.ok(notices.some((t) => t.includes('البائعة جاوبت')));

  await assert.rejects(
    qa.answer(stranger.id, question.id, 'أعتقد لا'),
    (error: { response?: { code?: string } }) => error.response?.code === 'NOT_ALLOWED_TO_ANSWER',
  );

  const page = await qa.list(product.id, owner.id);
  assert.equal(page.can_answer, true);
  assert.equal((await qa.list(product.id, stranger.id)).can_answer, false);
  assert.equal(page.questions[0].answers.length, 2);
});

dbTest('contact details are refused in questions and answers', async (tx, qa) => {
  const { seller, product } = await listing(tx);
  const asker = await person(tx);
  await assert.rejects(
    qa.ask(asker.id, product.id, 'ابعتيلي على 0933123456'),
    (error: { response?: { code?: string } }) => error.response?.code === 'CONTACT_DETAILS_NOT_ALLOWED',
  );
  const question = await qa.ask(asker.id, product.id, 'شو المقاسات المتوفرة؟');
  await assert.rejects(
    qa.answer(seller.id, question.id, 'كلميني واتس'),
    (error: { response?: { code?: string } }) => error.response?.code === 'CONTACT_DETAILS_NOT_ALLOWED',
  );
});

dbTest('«مفيد» toggles, never on her own answer', async (tx, qa) => {
  const { seller, product } = await listing(tx);
  const asker = await person(tx);
  const question = await qa.ask(asker.id, product.id, 'هل المقاس مضبوط؟');
  const answered = await qa.answer(seller.id, question.id, 'مضبوط تماماً');
  const answerId = answered.answers[0].id;

  assert.equal((await qa.toggleHelpful(asker.id, answerId)).helpful, true);
  let page = await qa.list(product.id, asker.id);
  assert.equal(page.questions[0].answers[0].helpful_count, 1);
  assert.equal(page.questions[0].answers[0].marked_helpful, true);
  assert.equal((await qa.toggleHelpful(asker.id, answerId)).helpful, false);
  page = await qa.list(product.id, asker.id);
  assert.equal(page.questions[0].answers[0].helpful_count, 0);
  await assert.rejects(qa.toggleHelpful(seller.id, answerId), /own answer/);
});

dbTest('a withdrawn or moderated question is gone for everyone', async (tx, qa) => {
  const { seller, product } = await listing(tx);
  const asker = await person(tx);
  const other = await person(tx);
  const first = await qa.ask(asker.id, product.id, 'سؤال أول للاختبار');
  const second = await qa.ask(asker.id, product.id, 'سؤال تاني للاختبار');
  const answered = await qa.answer(seller.id, second.id, 'جواب');

  await assert.rejects(qa.remove(other.id, first.id), /not found/i);
  await qa.remove(asker.id, first.id);
  await qa.hide('answer', answered.answers[0].id);

  const page = await qa.list(product.id, undefined);
  assert.equal(page.total, 1);
  assert.equal(page.questions[0].answers.length, 0);
});
