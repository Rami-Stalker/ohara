import assert from 'node:assert/strict';
import test from 'node:test';
import { EventEmitter2 } from '@nestjs/event-emitter';
import { PrismaClient, UserRole } from '@prisma/client';

import { MediaService } from '../media/media.service';
import { NotificationsService } from '../notifications/notifications.service';
import { PrismaService } from '../../prisma/prisma.service';
import { ChatsService } from './chats.service';
import {
  ScheduledMessagesService,
  scheduledClientId,
} from './scheduled-messages.service';

/**
 * The buying side of a conversation: «عرض خاص» (a boutique's private
 * discount, which is a real single-use coupon), «الرد التلقائي» (her away
 * message), and the response time a customer sees in the header.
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

interface World {
  tx: Tx;
  chats: ChatsService;
  scheduled: ScheduledMessagesService;
}

function dbTest(name: string, body: (world: World) => Promise<void>): void {
  test(name, async (t) => {
    if (!reachable) {
      t.skip('no database reachable');
      return;
    }
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          try {
            const db = tx as unknown as PrismaService;
            const chats = new ChatsService(
              db,
              new EventEmitter2(),
              { dispatch: async () => undefined } as unknown as NotificationsService,
              {
                resolveAssetId: async () => null,
                markAttached: async () => undefined,
              } as unknown as MediaService,
            );
            await body({
              tx,
              chats,
              scheduled: new ScheduledMessagesService(db, chats),
            });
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

async function makeUser(tx: Tx, tag: string, role: UserRole) {
  const u = uniq(tag);
  return tx.user.create({
    data: {
      name: `comm-${tag}`,
      username: `comm_${u}`,
      phone: `+9637${Math.floor(10000000 + Math.random() * 89999999)}`,
      passwordHash: 'x',
      role,
    },
  });
}

async function pair(world: World, tag: string) {
  const buyer = await makeUser(world.tx, `${tag}b`, UserRole.CUSTOMER);
  const seller = await makeUser(world.tx, `${tag}s`, UserRole.SELLER);
  const chat = await world.chats.startConversation(buyer.id, {
    participant_id: seller.id,
    message: 'hello',
  });
  return { buyer, seller, chat };
}

const inMinutes = (minutes: number) =>
  new Date(Date.now() + minutes * 60_000).toISOString();

async function makeProduct(tx: Tx, sellerId: string) {
  const u = uniq('p');
  const category = await tx.category.create({
    data: { nameAr: `cat-${u}`, nameEn: `cat-${u}`, slug: `cat-${u}` },
  });
  const product = await tx.product.create({
    data: {
      title: 'فستان سهرة',
      slug: `prod-${u}`,
      description: 'x',
      categoryId: category.id,
    },
  });
  await tx.sellerOffer.create({
    data: {
      productId: product.id,
      sellerId,
      price: 100,
      stock: 5,
      status: 'ACTIVE',
      isActive: true,
    },
  });
  return product;
}

// -- Special offers --------------------------------------------------------

dbTest('a boutique\'s offer is a single-use coupon for that customer and piece', async (world) => {
  const { buyer, seller, chat } = await pair(world, 'o1');
  const product = await makeProduct(world.tx, seller.id);

  const message = await world.chats.sendOffer(chat.id, seller.id, {
    product_id: product.id,
    discount_percent: 15,
    valid_hours: 24,
  });
  const meta = message.metadata as {
    offer: { code: string; discount_percent: number; expires_at: string };
    product: { id: string };
  };
  assert.equal(meta.offer.discount_percent, 15);
  assert.equal(meta.product.id, product.id);

  const coupon = await world.tx.coupon.findUniqueOrThrow({
    where: { code: meta.offer.code },
  });
  assert.equal(coupon.userId, buyer.id);
  assert.equal(coupon.sellerId, seller.id);
  assert.equal(coupon.productId, product.id);
  assert.equal(coupon.maxUses, 1);
  assert.equal(coupon.fundedBySeller, true);
  const hours = (coupon.expiresAt.getTime() - Date.now()) / 3600e3;
  assert.ok(hours > 23 && hours <= 24);
});

dbTest('only the boutique sends an offer, and only on her own pieces', async (world) => {
  const { buyer, seller, chat } = await pair(world, 'o2');
  const mine = await makeProduct(world.tx, seller.id);
  const other = await makeUser(world.tx, 'o2x', UserRole.SELLER);
  const theirs = await makeProduct(world.tx, other.id);

  await assert.rejects(
    world.chats.sendOffer(chat.id, buyer.id, {
      product_id: mine.id,
      discount_percent: 10,
      valid_hours: 24,
    }),
  );
  await assert.rejects(
    world.chats.sendOffer(chat.id, seller.id, {
      product_id: theirs.id,
      discount_percent: 10,
      valid_hours: 24,
    }),
  );
});

dbTest('an offer card cannot be forged from the phone', async (world) => {
  const { buyer, chat } = await pair(world, 'o3');
  const sent = await world.chats.send(chat.id, buyer.id, {
    content: 'hi',
    metadata: { offer: { code: 'FAKE' }, auto_reply: true, note: 'kept' },
  });
  assert.deepEqual(sent.metadata, { note: 'kept' });
});

// -- Auto-reply ------------------------------------------------------------

dbTest('an away boutique answers once, and marks it automatic', async (world) => {
  const { buyer, seller, chat } = await pair(world, 'a1');
  await world.chats.setAutoReply(seller.id, {
    enabled: true,
    message: 'أهلاً! برد عليكِ بأقرب وقت',
  });

  await world.chats.send(chat.id, buyer.id, { content: 'متوفر؟' });
  await world.chats.send(chat.id, buyer.id, { content: 'ومقاس M؟' });

  const messages = await world.chats.messages(chat.id, buyer.id);
  const automatic = messages.filter(
    (m) => (m.metadata as { auto_reply?: boolean } | null)?.auto_reply,
  );
  assert.equal(automatic.length, 1);
  assert.equal(automatic[0].sender_id, seller.id);
  assert.equal(automatic[0].content, 'أهلاً! برد عليكِ بأقرب وقت');
});

dbTest('no auto-reply while she is here, or when it is off', async (world) => {
  const { buyer, seller, chat } = await pair(world, 'a2');
  await world.chats.setAutoReply(seller.id, { enabled: true, message: 'بعيدة' });
  await world.tx.userPresence.upsert({
    where: { userId: seller.id },
    create: { userId: seller.id, status: 'ONLINE', socketCount: 1 },
    update: { status: 'ONLINE', socketCount: 1 },
  });
  await world.chats.send(chat.id, buyer.id, { content: 'hello?' });

  const { buyer: other, chat: second } = await pair(world, 'a3');
  void other;
  await world.chats.setAutoReply(seller.id, { enabled: false, message: 'بعيدة' });
  await world.chats.send(chat.id, buyer.id, { content: 'again' });

  const messages = await world.chats.messages(chat.id, buyer.id);
  assert.ok(!messages.some((m) => m.content === 'بعيدة'));
  assert.ok(second.id);
});

dbTest('switching it on needs words to say', async (world) => {
  const { seller } = await pair(world, 'a4');
  await assert.rejects(
    world.chats.setAutoReply(seller.id, { enabled: true, message: '   ' }),
  );
  assert.deepEqual(await world.chats.autoReply(seller.id), {
    enabled: false,
    message: '',
  });
});

// -- Response time ---------------------------------------------------------

dbTest('the header shows her usual reply time, not her away message\'s', async (world) => {
  const seller = await makeUser(world.tx, 'r1s', UserRole.SELLER);
  const base = Date.now() - 5 * 24 * 3600e3;
  let lastChat = '';
  let lastBuyer = '';
  for (let i = 0; i < 3; i++) {
    const buyer = await makeUser(world.tx, `r1b${i}`, UserRole.CUSTOMER);
    const chat = await world.tx.chat.create({
      data: {
        buyerId: buyer.id,
        sellerId: seller.id,
        participants: {
          create: [{ userId: buyer.id }, { userId: seller.id }],
        },
      },
    });
    const asked = new Date(base + i * 3600e3);
    await world.tx.message.create({
      data: { chatId: chat.id, senderId: buyer.id, content: 'q', createdAt: asked },
    });
    // An instant automatic answer, then her own two hours later.
    await world.tx.message.create({
      data: {
        chatId: chat.id,
        senderId: seller.id,
        content: 'away',
        metadata: { auto_reply: true },
        createdAt: new Date(asked.getTime() + 1000),
      },
    });
    await world.tx.message.create({
      data: {
        chatId: chat.id,
        senderId: seller.id,
        content: 'a',
        createdAt: new Date(asked.getTime() + 2 * 3600e3),
      },
    });
    lastChat = chat.id;
    lastBuyer = buyer.id;
  }

  const header = await world.chats.thread(lastChat, lastBuyer);
  assert.equal(header.peer_response_hours, 2);
  // She does not see a badge about herself.
  const own = await world.chats.thread(lastChat, seller.id);
  assert.equal(own.peer_response_hours, null);
});

dbTest('too few answered conversations say nothing', async (world) => {
  const { buyer, seller, chat } = await pair(world, 'r2');
  await world.chats.send(chat.id, seller.id, { content: 'hi' });
  assert.equal((await world.chats.thread(chat.id, buyer.id)).peer_response_hours, null);
});
