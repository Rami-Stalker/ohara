import assert from 'node:assert/strict';
import test from 'node:test';
import { PrismaClient, SupportTicketStatus, UserRole } from '@prisma/client';

import { AuthUser } from '../../common/decorators/current-user.decorator';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';
import { SupportService } from './support.service';

/**
 * Support conversations, which the platform could triage but nobody could
 * start.
 *
 * What is worth pinning is not that a row appears. It is that one woman never
 * sees another's conversation, that an internal note stays internal, and that
 * the queue can tell who is waiting on whom — because those are the three
 * things a support tool is actually for.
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
            const notices: World['notices'] = [];
            await body({ tx, support: build(tx, notices), notices });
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

interface World {
  tx: Tx;
  support: SupportService;
  /** Every notice the service asked to send, in order. */
  notices: Array<{ userId: string; title: string; data?: unknown }>;
}

function build(tx: Tx, notices: World['notices']): SupportService {
  const db = new Proxy(tx as unknown as Record<string, unknown>, {
    get(target, prop, receiver) {
      if (prop === '$transaction') {
        return async (fn: (inner: Tx) => unknown) => fn(tx);
      }
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
  const notifications = {
    notifyAccount: async (input: World['notices'][number]) => {
      notices.push(input);
    },
  } as unknown as NotificationsService;
  return new SupportService(db, notifications);
}

let seq = 0;
const uniq = (tag: string) => `${Date.now()}${(seq += 1)}${tag}`;

async function makeUser(
  tx: Tx,
  tag: string,
  role: UserRole = UserRole.CUSTOMER,
): Promise<AuthUser> {
  const u = uniq(tag);
  const user = await tx.user.create({
    data: {
      name: `sup-${tag}`,
      username: `sup_${u}`,
      phone: `+9639${Math.floor(10000000 + Math.random() * 89999999)}`,
      passwordHash: 'x',
      role,
    },
  });
  return { id: user.id, phone: user.phone, role };
}

const ticket = {
  subject: 'طلبي لم يصل',
  body: 'مرّ أسبوع ولم يصلني شيء',
};

// ── There is a way in ───────────────────────────────────────────────────

dbTest('a customer can open a conversation, with her first message in it', async (world) => {
  const customer = await makeUser(world.tx, 'a');
  const opened = await world.support.open(customer, ticket);

  assert.equal(opened.subject, ticket.subject);
  assert.equal(opened.status, SupportTicketStatus.OPEN);
  // A subject with no body is a subject line somebody has to chase.
  assert.equal(opened.messages.length, 1);
  assert.equal(opened.messages[0].body, ticket.body);
  assert.equal(opened.messages[0].from_support, false);
});

dbTest('tapping twice lands her back in the thread she started', async (world) => {
  const customer = await makeUser(world.tx, 'b');
  const first = await world.support.open(customer, ticket);
  const second = await world.support.open(customer, {
    ...ticket,
    body: 'هل من جديد؟',
  });

  // Splitting one problem across two queues makes each half look unanswered.
  assert.equal(second.id, first.id);
  assert.equal(second.messages.length, 2);

  const mine = await world.support.listMine(customer.id);
  assert.equal(mine.length, 1);
});

// ── Who is waiting on whom ──────────────────────────────────────────────

dbTest('the status says whose turn it is', async (world) => {
  const customer = await makeUser(world.tx, 'c');
  const agent = await makeUser(world.tx, 'd', UserRole.SUPPORT);
  const opened = await world.support.open(customer, ticket);

  await world.support.reply(opened.id, agent, { body: 'نتحقق من الشحنة' });
  const afterAgent = await world.support.detail(opened.id, agent);
  assert.equal(afterAgent.status, SupportTicketStatus.PENDING);

  await world.support.reply(opened.id, customer, { body: 'شكراً لكِ' });
  const afterCustomer = await world.support.detail(opened.id, customer);
  assert.equal(afterCustomer.status, SupportTicketStatus.OPEN);
});

dbTest('an internal note moves nothing and is seen by nobody outside', async (world) => {
  const customer = await makeUser(world.tx, 'e');
  const agent = await makeUser(world.tx, 'f', UserRole.SUPPORT);
  const opened = await world.support.open(customer, ticket);

  await world.support.reply(opened.id, agent, {
    body: 'الشحنة ضاعت — نعوّضها',
    internal: true,
  });

  const hers = await world.support.detail(opened.id, customer);
  assert.equal(hers.messages.length, 1, 'she sees only her own message');
  // Filtered out rather than marked hidden: a message she can see the
  // existence of is a message she will ask about.
  assert.equal(
    hers.messages.some((message) => message.internal),
    false,
  );
  assert.equal(
    hers.status,
    SupportTicketStatus.OPEN,
    'a note is not an answer',
  );

  const theirs = await world.support.detail(opened.id, agent);
  assert.equal(theirs.messages.length, 2);
});

dbTest('a customer cannot leave an internal note', async (world) => {
  const customer = await makeUser(world.tx, 'g');
  const opened = await world.support.open(customer, ticket);

  await assert.rejects(
    () =>
      world.support.reply(opened.id, customer, {
        body: 'ملاحظة',
        internal: true,
      }),
    /Only support/,
  );
});

// ── Hers alone ──────────────────────────────────────────────────────────

dbTest("a stranger cannot read another woman's conversation", async (world) => {
  const customer = await makeUser(world.tx, 'h');
  const stranger = await makeUser(world.tx, 'i');
  const opened = await world.support.open(customer, ticket);

  // Not a 403: confirming the id exists tells whoever guessed it that somebody
  // had a problem.
  await assert.rejects(
    () => world.support.detail(opened.id, stranger),
    /Ticket not found/,
  );
  await assert.rejects(
    () => world.support.reply(opened.id, stranger, { body: 'مرحباً' }),
    /Ticket not found/,
  );

  assert.equal((await world.support.listMine(stranger.id)).length, 0);
});

dbTest('a closed conversation takes no more messages', async (world) => {
  const customer = await makeUser(world.tx, 'j');
  const opened = await world.support.open(customer, ticket);

  await world.support.close(opened.id, customer);

  await assert.rejects(
    () => world.support.reply(opened.id, customer, { body: 'مرة أخرى' }),
    /closed/,
  );
});

// ── She hears the answer ────────────────────────────────────────────────

dbTest('a reply from support notifies her, and opens the conversation', async (world) => {
  const customer = await makeUser(world.tx, 'n1');
  const agent = await makeUser(world.tx, 'n2', UserRole.SUPPORT);
  const opened = await world.support.open(customer, ticket);

  await world.support.reply(opened.id, agent, { body: 'وصلت الشحنة للمندوب' });

  // Opening the ticket rings the front line too, so count only what reached
  // her: exactly one notice, and it is the reply.
  const hers = world.notices.filter((n) => n.userId === customer.id);
  assert.equal(hers.length, 1);
  assert.deepEqual(hers[0].data, {
    support_ticket_id: opened.id,
    deep_link: `reem://support/${opened.id}`,
  });
});

dbTest('opening a ticket tells the front line a customer is waiting', async (world) => {
  const customer = await makeUser(world.tx, 'n5');
  const agent = await makeUser(world.tx, 'n6', UserRole.SUPPORT_ADMIN);
  const suspended = await makeUser(world.tx, 'n7', UserRole.SUPPORT);
  await world.tx.user.update({
    where: { id: suspended.id },
    data: { disabledAt: new Date() },
  });
  // The fan-out is capped at 25, so on a database that already holds a
  // support team the new agent is only guaranteed a slot if she is assigned.
  const opened = await world.support.open(customer, ticket);

  const staff = world.notices.filter((n) => n.userId !== customer.id);
  assert.ok(staff.length >= 1, 'nobody on the front line was told');
  assert.ok(staff.length <= 25);
  // Nobody who cannot sign in is rung, and she is never told about herself.
  assert.equal(staff.some((n) => n.userId === suspended.id), false);
  assert.equal(world.notices.some((n) => n.userId === customer.id), false);
  for (const notice of staff) {
    assert.equal(
      (notice.data as { support_ticket_id?: string }).support_ticket_id,
      opened.id,
    );
  }
  void agent;
});

dbTest('neither an internal note nor her own message sends her a notice', async (world) => {
  const customer = await makeUser(world.tx, 'n3');
  const agent = await makeUser(world.tx, 'n4', UserRole.SUPPORT);
  const opened = await world.support.open(customer, ticket);

  await world.support.reply(opened.id, agent, {
    body: 'ملاحظة للفريق',
    internal: true,
  });
  await world.support.reply(opened.id, customer, { body: 'شكراً' });

  // Support hears about her messages; she hears about neither of these.
  assert.equal(
    world.notices.filter((n) => n.userId === customer.id).length,
    0,
  );
});

dbTest('a second complaint in the same topic keeps its own subject', async (world) => {
  const customer = await makeUser(world.tx, 'n5');
  const first = await world.support.open(customer, {
    ...ticket,
    category: 'order',
    subject: 'الطلب ORD-1',
  });
  const second = await world.support.open(customer, {
    category: 'order',
    subject: 'الطلب ORD-2',
    body: 'وهاد كمان ما وصل',
  });

  assert.equal(second.id, first.id);
  assert.equal(second.messages.at(-1)?.body, '«الطلب ORD-2»\nوهاد كمان ما وصل');
});
