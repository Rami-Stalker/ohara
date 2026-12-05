import assert from 'node:assert/strict';
import test from 'node:test';
import {
  Currency,
  FulfilmentMode,
  GiftClaimStatus,
  OrderStatus,
  PrismaClient,
  SellerOrderStatus,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../../prisma/prisma.service';
import { GIFT_PENDING_ADDRESS } from './gift-claim';
import { GiftClaimsService } from './gift-claims.service';

/**
 * «هدية برابط» against real Postgres: the recipient's claim, the phone check,
 * and the guard that keeps an unclaimed gift in the shop. Rolled back.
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

function dbTest(name: string, body: (tx: Tx, gifts: GiftClaimsService, notices: string[]) => Promise<void>) {
  test(name, async (t) => {
    if (!reachable) return t.skip('no database reachable');
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          const notices: string[] = [];
          const gifts = new GiftClaimsService(
            asPrisma(tx),
            { dispatch: async (_: string, dto: { title: string }) => { notices.push(dto.title); } } as never,
            { get: () => 'https://ohara.example' } as never,
          );
          try {
            await body(tx, gifts, notices);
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

async function giftOrder(tx: Tx, gifts: GiftClaimsService) {
  const buyer = await tx.user.create({
    data: { name: 'buyer', username: `g_${uniq('b')}`, passwordHash: 'x', role: UserRole.CUSTOMER },
  });
  const seller = await tx.user.create({
    data: { name: 'seller', username: `g_${uniq('s')}`, passwordHash: 'x', role: UserRole.SELLER },
  });
  const order = await tx.order.create({
    data: {
      number: `ORD-${uniq('o').slice(-12)}`,
      userId: buyer.id,
      status: OrderStatus.CONFIRMED,
      currency: Currency.SYP,
      fxRate: '13000',
      itemsSubtotal: '500000',
      discountTotal: '0',
      shippingTotal: '0',
      grandTotal: '500000',
      recipientName: 'لينا',
      recipientPhone: '+963933111222',
      governorate: 'دمشق',
      city: 'دمشق',
      addressLine: GIFT_PENDING_ADDRESS,
      isGift: true,
      giftFrom: 'ريم',
      giftMessage: 'كل عام وأنتِ بخير',
    },
  });
  const parcel = await tx.sellerOrder.create({
    data: {
      orderId: order.id,
      number: `${order.number}-1`,
      sellerId: seller.id,
      status: SellerOrderStatus.PREPARING,
      fulfilmentMode: FulfilmentMode.PLATFORM_COURIER,
      currency: Currency.SYP,
      itemsSubtotal: '500000',
      commissionBase: '500000',
      commissionAmount: '50000',
      sellerNet: '450000',
      items: {
        create: {
          titleSnapshot: 'عطر',
          sellerSnapshot: 'بائعة',
          currency: Currency.SYP,
          unitPrice: '500000',
          quantity: 1,
          lineTotal: '500000',
        },
      },
    },
  });
  const claim = await gifts.createInCheckout(tx, {
    orderId: order.id,
    recipientName: 'لينا الأحمد',
    recipientPhone: '+963933111222',
  });
  return { buyer, order, parcel, claim };
}

dbTest('the recipient sees who it is from and what is inside, never the price', async (tx, gifts) => {
  const { claim } = await giftOrder(tx, gifts);
  const preview = await gifts.preview(claim.token);
  assert.equal(preview.status, 'pending');
  assert.equal(preview.recipient_first_name, 'لينا');
  assert.equal(preview.from_name, 'ريم');
  assert.equal(preview.items[0].title, 'عطر');
  assert.ok(!JSON.stringify(preview).includes('500000'));
  await assert.rejects(gifts.preview('not-a-real-token-at-all'), /not found/i);
});

dbTest('a wrong phone is refused; the right one writes the address once', async (tx, gifts, notices) => {
  const { claim, order } = await giftOrder(tx, gifts);
  const address = { city: 'المزة', address_line: 'جانب الجامع، بناء 4' };
  await assert.rejects(
    gifts.claim(claim.token, { phone: '0933111999', ...address }),
    (error: { response?: { code?: string } }) => error.response?.code === 'GIFT_PHONE_MISMATCH',
  );
  await gifts.claim(claim.token, { phone: '0933 111 222', ...address });
  const updated = await tx.order.findUniqueOrThrow({ where: { id: order.id } });
  assert.equal(updated.addressLine, 'جانب الجامع، بناء 4');
  assert.equal(updated.city, 'المزة');
  assert.equal(notices.length, 1);
  await assert.rejects(
    gifts.claim(claim.token, { phone: '0933111222', ...address }),
    (error: { response?: { code?: string } }) => error.response?.code === 'GIFT_ALREADY_CLAIMED',
  );
});

dbTest('an unclaimed gift cannot leave the shop', async (tx, gifts) => {
  const { order, claim } = await giftOrder(tx, gifts);
  await assert.rejects(
    GiftClaimsService.assertAddressKnown(tx, order.id),
    (error: { response?: { code?: string } }) => error.response?.code === 'GIFT_AWAITING_ADDRESS',
  );
  await gifts.claim(claim.token, { phone: '+963933111222', city: 'دمشق', address_line: 'المالكي' });
  await GiftClaimsService.assertAddressKnown(tx, order.id);
});

dbTest('past the deadline the link reads expired before the sweep runs', async (tx, gifts) => {
  const { claim } = await giftOrder(tx, gifts);
  await tx.giftClaim.update({
    where: { id: claim.id },
    data: { expiresAt: new Date(Date.now() - 1000) },
  });
  assert.equal((await gifts.preview(claim.token)).status, 'expired');
  await assert.rejects(
    gifts.claim(claim.token, { phone: '+963933111222', city: 'دمشق', address_line: 'x y z' }),
    (error: { response?: { code?: string } }) => error.response?.code === 'GIFT_EXPIRED',
  );
  assert.ok(await gifts.markExpired(claim.id));
  const row = await tx.giftClaim.findUniqueOrThrow({ where: { id: claim.id } });
  assert.equal(row.status, GiftClaimStatus.EXPIRED);
});
