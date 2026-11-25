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
 * «تعليم كغير مقروءة» and «جدولة الرسالة».
 *
 * Mark-as-unread must flag only her side and clear on the next read;
 * a scheduled message must stay invisible to the other side until it is due,
 * then arrive exactly once, through the same door as any other message.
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
      name: `sched-${tag}`,
      username: `sched_${u}`,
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

// -- Mark as unread ------------------------------------------------------

dbTest('mark as unread flags her side only, and opening clears it', async (world) => {
  const { buyer, seller, chat } = await pair(world, 'u1');
  await world.chats.markRead(chat.id, seller.id, {});

  await world.chats.markUnread(chat.id, seller.id);
  assert.equal((await world.chats.thread(chat.id, seller.id)).marked_unread, true);
  // The other side is told nothing.
  assert.equal((await world.chats.thread(chat.id, buyer.id)).marked_unread, false);
  // And the inbox carries the flag too.
  const inbox = await world.chats.threads(seller.id);
  assert.equal(inbox.find((t) => t.id === chat.id)?.marked_unread, true);

  // Nothing new to read, and opening it still clears the flag.
  await world.chats.markRead(chat.id, seller.id, {});
  assert.equal((await world.chats.thread(chat.id, seller.id)).marked_unread, false);
});

dbTest('a stranger cannot mark a conversation unread', async (world) => {
  const { chat } = await pair(world, 'u2');
  const stranger = await makeUser(world.tx, 'u2x', UserRole.CUSTOMER);
  await assert.rejects(world.chats.markUnread(chat.id, stranger.id));
});

// -- Pinned conversations ------------------------------------------------

dbTest('a pinned conversation leads her inbox, and only hers', async (world) => {
  const seller = await makeUser(world.tx, 'p1s', UserRole.SELLER);
  const older = await makeUser(world.tx, 'p1a', UserRole.CUSTOMER);
  const newer = await makeUser(world.tx, 'p1b', UserRole.CUSTOMER);
  const first = await world.chats.startConversation(older.id, {
    participant_id: seller.id,
    message: 'first',
  });
  await world.chats.startConversation(newer.id, {
    participant_id: seller.id,
    message: 'second',
  });
  // By activity the newer conversation leads.
  assert.equal((await world.chats.threads(seller.id))[0].peer_id, newer.id);

  await world.chats.setPinned(first.id, seller.id, true);
  const inbox = await world.chats.threads(seller.id);
  assert.equal(inbox[0].id, first.id);
  assert.ok(inbox[0].pinned_at);
  // The customer's own inbox is untouched.
  assert.equal((await world.chats.thread(first.id, older.id)).pinned_at, null);

  await world.chats.setPinned(first.id, seller.id, false);
  assert.equal((await world.chats.threads(seller.id))[0].peer_id, newer.id);
});

dbTest('a fourth pin is refused; pinning twice is not a second pin', async (world) => {
  const seller = await makeUser(world.tx, 'p2s', UserRole.SELLER);
  const chats: string[] = [];
  for (let i = 0; i < 4; i++) {
    const buyer = await makeUser(world.tx, `p2b${i}`, UserRole.CUSTOMER);
    const chat = await world.chats.startConversation(buyer.id, {
      participant_id: seller.id,
      message: 'hi',
    });
    chats.push(chat.id);
  }
  await world.chats.setPinned(chats[0], seller.id, true);
  await world.chats.setPinned(chats[0], seller.id, true);
  await world.chats.setPinned(chats[1], seller.id, true);
  await world.chats.setPinned(chats[2], seller.id, true);
  await assert.rejects(world.chats.setPinned(chats[3], seller.id, true));
});

// -- Scheduled messages --------------------------------------------------

dbTest('a scheduled message is hers alone until it is due', async (world) => {
  const { buyer, seller, chat } = await pair(world, 's1');
  const row = await world.scheduled.schedule(chat.id, buyer.id, {
    content: 'see you tomorrow',
    send_at: inMinutes(60),
  });
  assert.equal(row.status, 'pending');

  assert.equal((await world.scheduled.list(chat.id, buyer.id)).length, 1);
  assert.equal((await world.scheduled.list(chat.id, seller.id)).length, 0);
  const seen = await world.chats.messages(chat.id, seller.id);
  assert.ok(!seen.some((m) => m.content === 'see you tomorrow'));

  // Not due yet: the sweep leaves it alone.
  const early = await world.scheduled.dispatchDue();
  assert.equal(early.sent, 0);
});

dbTest('when due it is sent once, as her message', async (world) => {
  const { buyer, seller, chat } = await pair(world, 's2');
  const row = await world.scheduled.schedule(chat.id, buyer.id, {
    content: 'good morning',
    send_at: inMinutes(5),
  });

  const later = new Date(Date.now() + 10 * 60_000);
  const first = await world.scheduled.dispatchDue(later);
  assert.equal(first.sent, 1);
  const second = await world.scheduled.dispatchDue(later);
  assert.equal(second.sent, 0);

  const messages = await world.chats.messages(chat.id, seller.id);
  const sent = messages.filter((m) => m.content === 'good morning');
  assert.equal(sent.length, 1);
  assert.equal(sent[0].sender_id, buyer.id);
  assert.equal(sent[0].client_id, scheduledClientId(row.id));
  assert.equal((await world.scheduled.list(chat.id, buyer.id)).length, 0);
});

dbTest('send now delivers at once and cannot deliver twice', async (world) => {
  const { buyer, seller, chat } = await pair(world, 's3');
  const row = await world.scheduled.schedule(chat.id, buyer.id, {
    content: 'right away',
    send_at: inMinutes(120),
  });
  await world.scheduled.sendNow(chat.id, buyer.id, row.id);
  await assert.rejects(world.scheduled.sendNow(chat.id, buyer.id, row.id));

  const messages = await world.chats.messages(chat.id, seller.id);
  assert.equal(messages.filter((m) => m.content === 'right away').length, 1);
});

dbTest('a cancelled message never goes', async (world) => {
  const { buyer, seller, chat } = await pair(world, 's4');
  const row = await world.scheduled.schedule(chat.id, buyer.id, {
    content: 'never mind',
    send_at: inMinutes(5),
  });
  // Only she can cancel it.
  await assert.rejects(world.scheduled.cancel(chat.id, seller.id, row.id));
  await world.scheduled.cancel(chat.id, buyer.id, row.id);

  await world.scheduled.dispatchDue(new Date(Date.now() + 10 * 60_000));
  const messages = await world.chats.messages(chat.id, seller.id);
  assert.ok(!messages.some((m) => m.content === 'never mind'));
});

dbTest('a time in the past or too far ahead is refused', async (world) => {
  const { buyer, chat } = await pair(world, 's5');
  await assert.rejects(
    world.scheduled.schedule(chat.id, buyer.id, {
      content: 'x',
      send_at: inMinutes(-5),
    }),
  );
  await assert.rejects(
    world.scheduled.schedule(chat.id, buyer.id, {
      content: 'x',
      send_at: inMinutes(60 * 24 * 400),
    }),
  );
});

dbTest('a block placed before it is due stops it, for good', async (world) => {
  const { buyer, seller, chat } = await pair(world, 's6');
  const row = await world.scheduled.schedule(chat.id, buyer.id, {
    content: 'are you there?',
    send_at: inMinutes(5),
  });
  await world.chats.blockUser(seller.id, buyer.id, {});

  const result = await world.scheduled.dispatchDue(
    new Date(Date.now() + 10 * 60_000),
  );
  assert.equal(result.failed, 1);
  const stored = await world.tx.scheduledMessage.findUniqueOrThrow({
    where: { id: row.id },
  });
  assert.ok(stored.failedAt);
  assert.equal(stored.sentAt, null);
});

dbTest('a stranger cannot schedule into a conversation', async (world) => {
  const { chat } = await pair(world, 's7');
  const stranger = await makeUser(world.tx, 's7x', UserRole.CUSTOMER);
  await assert.rejects(
    world.scheduled.schedule(chat.id, stranger.id, {
      content: 'hi',
      send_at: inMinutes(5),
    }),
  );
});
