import assert from 'node:assert/strict';
import test from 'node:test';
import { Currency, PrismaClient, UserRole } from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { LiveService } from './live.service';
import { LiveJoin, LiveVideoProvider } from './video/live-video.provider';

/**
 * «بث مباشر» against real Postgres, with a recording video provider:
 * scheduling, the live-only code's lifetime, reminders, comments and the
 * sweep. Rolled back.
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
          typeof arg === 'function' ? (arg as (t: Tx) => unknown)(tx) : Promise.all(arg as unknown[]);
      }
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
}

class FakeVideo implements LiveVideoProvider {
  readonly name = 'fake';
  enabled = true;
  closed: string[] = [];
  joins: { identity: string; canPublish: boolean }[] = [];
  join(input: { room: string; identity: string; canPublish: boolean }): LiveJoin {
    this.joins.push({ identity: input.identity, canPublish: input.canPublish });
    return { provider: 'fake', url: 'wss://x', token: 't', room: input.room, canPublish: input.canPublish };
  }
  async closeRoom(room: string) {
    this.closed.push(room);
  }
}

function dbTest(
  name: string,
  body: (tx: Tx, live: LiveService, notices: { title: string; users: string[] }[], video: FakeVideo) => Promise<void>,
) {
  test(name, async (t) => {
    if (!reachable) return t.skip('no database reachable');
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          const notices: { title: string; users: string[] }[] = [];
          const video = new FakeVideo();
          const live = new LiveService(
            asPrisma(tx),
            {
              dispatch: async (_: string, dto: { title: string; user_ids: string[] }) => {
                notices.push({ title: dto.title, users: dto.user_ids });
              },
            } as never,
            video,
          );
          try {
            await body(tx, live, notices, video);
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
    data: { name: `ريم ${uniq('n')}`, username: `lv_${uniq('u')}`, passwordHash: 'x', role },
  });

async function offer(tx: Tx) {
  const seller = await person(tx, UserRole.SELLER);
  const category = await tx.category.findFirstOrThrow({ select: { id: true } });
  const product = await tx.product.create({
    data: {
      title: 'حقيبة جلد',
      slug: `lv-${uniq('p')}`,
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


const hourFromNow = () => new Date(Date.now() + 3_600_000).toISOString();

dbTest('a boutique shows only her own live listings, with a sane discount', async (tx, live) => {
  const { seller, offer: row } = await offer(tx);
  const other = await offer(tx);
  await assert.rejects(
    live.create(seller.id, { title: 'تشكيلة الشتاء', offer_ids: [other.offer.id] }),
    /own live listings/,
  );
  await assert.rejects(
    live.create(seller.id, { title: 'تشكيلة الشتاء', offer_ids: [row.id], live_discount_percent: 90 }),
    /live discount/,
  );
  const stream = await live.create(seller.id, {
    title: 'تشكيلة الشتاء',
    offer_ids: [row.id],
    scheduled_at: hourFromNow(),
    live_discount_percent: 15,
  });
  assert.equal(stream.status, 'scheduled');
  assert.equal(stream.products.length, 1);
  assert.equal(stream.is_mine, true);
  // She sees her code; a shopper does not, until the stream is on.
  assert.equal(stream.live_offer?.discount_percent, 15);
  assert.equal(stream.live_offer?.active, false);
  assert.equal((await live.detail(stream.id)).live_offer, null);
});

dbTest('going live wakes the code, tells reminder holders and followers once, and only the owner may', async (tx, live, notices, video) => {
  const { seller, offer: row } = await offer(tx);
  const [fan, follower, stranger] = await Promise.all([person(tx), person(tx), person(tx, UserRole.SELLER)]);
  await tx.follow.create({ data: { followerId: follower.id, followingId: seller.id } });
  const stream = await live.create(seller.id, {
    title: 'قطع جديدة',
    offer_ids: [row.id],
    scheduled_at: hourFromNow(),
    live_discount_percent: 20,
  });
  assert.deepEqual(await live.toggleReminder(fan.id, stream.id), { reminded: true });
  assert.equal((await live.feed(fan.id)).find((s) => s.id === stream.id)?.reminded, true);

  await assert.rejects(live.start(stranger.id, stream.id), /Not your stream/);
  const host = await live.start(seller.id, stream.id);
  assert.equal(host.canPublish, true);
  assert.equal(notices.length, 1);
  assert.deepEqual(new Set(notices[0].users), new Set([fan.id, follower.id]));

  const on = await live.detail(stream.id, fan.id);
  assert.equal(on.status, 'live');
  assert.equal(on.live_offer?.active, true);
  const coupon = await tx.coupon.findUniqueOrThrow({ where: { code: on.live_offer!.code } });
  assert.equal(coupon.isActive, true);
  assert.equal(coupon.fundedBySeller, true);
  assert.equal(coupon.sellerId, seller.id);
  assert.ok(coupon.expiresAt! > new Date());

  // A second start is a reconnect: no second announcement.
  await live.start(seller.id, stream.id);
  assert.equal(notices.length, 1);

  const viewer = await live.watch(stream.id, { id: fan.id, name: 'ريم' });
  assert.equal(viewer.canPublish, false);
  const guest = await live.watch(stream.id, {});
  assert.equal(guest.canPublish, false);
  assert.match(video.joins.at(-1)!.identity, /^guest-/);
});

dbTest('ending the stream kills the code and closes the room', async (tx, live, _n, video) => {
  const { seller, offer: row } = await offer(tx);
  const stream = await live.create(seller.id, { title: 'بث سريع', offer_ids: [row.id], live_discount_percent: 10 });
  await live.start(seller.id, stream.id);
  const code = (await live.detail(stream.id)).live_offer!.code;
  const ended = await live.end(seller.id, stream.id);
  assert.equal(ended.status, 'ended');
  const coupon = await tx.coupon.findUniqueOrThrow({ where: { code } });
  assert.equal(coupon.isActive, false);
  assert.equal(video.closed.length, 1);
  assert.equal((await live.detail(stream.id)).live_offer, null);
  await assert.rejects(live.watch(stream.id, {}), (e: { response?: { code?: string } }) => e.response?.code === 'NOT_LIVE');
});

dbTest('without a video provider a stream can be prepared but not started', async (tx, live, _n, video) => {
  const { seller, offer: row } = await offer(tx);
  const stream = await live.create(seller.id, { title: 'لاحقًا', offer_ids: [row.id] });
  video.enabled = false;
  assert.equal((await live.detail(stream.id)).video_available, false);
  await assert.rejects(
    live.start(seller.id, stream.id),
    (e: { response?: { code?: string } }) => e.response?.code === 'LIVE_NOT_CONFIGURED',
  );
});

dbTest('comments: live only, no contact details, hidden by the boutique, read after a cursor', async (tx, live) => {
  const { seller, offer: row } = await offer(tx);
  const fan = await person(tx);
  const stream = await live.create(seller.id, { title: 'أسئلة؟', offer_ids: [row.id] });
  await assert.rejects(live.comment(fan.id, stream.id, 'مرحبا'), (e: { response?: { code?: string } }) => e.response?.code === 'NOT_LIVE');
  await live.start(seller.id, stream.id);
  await assert.rejects(
    live.comment(fan.id, stream.id, 'كلميني واتس 0933123456'),
    (e: { response?: { code?: string } }) => e.response?.code === 'CONTACT_DETAILS_NOT_ALLOWED',
  );
  const first = await live.comment(fan.id, stream.id, 'كم سعر الفستان الأحمر؟');
  const second = await live.comment(fan.id, stream.id, 'في مقاس M؟');
  assert.equal((await live.comments(stream.id)).length, 2);
  assert.deepEqual((await live.comments(stream.id, first.created_at)).map((c) => c.id), [second.id]);

  await assert.rejects(live.hideComment(fan.id, stream.id, first.id), /Not your stream/);
  await live.hideComment(seller.id, stream.id, first.id);
  assert.deepEqual((await live.comments(stream.id)).map((c) => c.id), [second.id]);
});

dbTest('pinning puts one piece on top', async (tx, live) => {
  const { seller, offer: a } = await offer(tx);
  const product = await tx.product.findUniqueOrThrow({ where: { id: a.productId } });
  const b = await tx.sellerOffer.create({
    data: {
      productId: (await tx.product.create({
        data: { title: 'شال', slug: `lv-${uniq('p')}`, description: 'x', categoryId: product.categoryId, status: 'ACTIVE' },
      })).id,
      sellerId: seller.id,
      currency: Currency.SYP,
      price: '50000',
      stock: 3,
      status: 'ACTIVE',
    },
  });
  const stream = await live.create(seller.id, { title: 'قطعتين', offer_ids: [a.id, b.id] });
  const pinned = await live.pin(seller.id, stream.id, b.id);
  assert.equal(pinned.products[0].offer_id, b.id);
  assert.equal(pinned.products[0].pinned, true);
  assert.equal(pinned.products[1].pinned, false);
  await assert.rejects(live.pin(seller.id, stream.id, '00000000-0000-0000-0000-000000000000'), /not in this stream/);
});

dbTest('the sweep ends forgotten streams and cancels ones that never began', async (tx, live, _n, video) => {
  const { seller, offer: row } = await offer(tx);
  const running = await live.create(seller.id, { title: 'نسيت', offer_ids: [row.id] });
  await live.start(seller.id, running.id);
  const missed = await live.create(seller.id, { title: 'ما صار', offer_ids: [row.id], scheduled_at: hourFromNow() });
  const later = new Date(Date.now() + 8 * 3_600_000);
  const result = await live.sweep(later);
  assert.ok(result.ended >= 1);
  assert.ok(result.cancelled >= 1);
  assert.equal((await live.detail(running.id)).status, 'ended');
  assert.equal((await live.detail(missed.id)).status, 'cancelled');
  assert.ok(video.closed.length >= 1);
});
