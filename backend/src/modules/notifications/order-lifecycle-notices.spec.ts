import assert from 'node:assert/strict';
import test from 'node:test';
import { OrderStatus, SellerOrderStatus, UserRole } from '@prisma/client';

import { AppEvent } from '../../common/events/app-events';
import { OrderStatusAnnouncer } from '../orders/workflow/order-status-announcer';
import { SellerOrderWorkflowService } from '../orders/workflow/seller-order-workflow.service';
import { SupportService } from '../support/support.service';
import { collapseKeyFor, deepLinkFor } from './notification-routing';
import { NotificationsService } from './notifications.service';

/**
 * The three notices the platform owed and never sent: her parcel shipped or
 * arrived, a boutique has a new order, and a customer is waiting on support.
 * Each was silent before — not failing, just never asked to speak.
 */

const noSleep = async () => undefined;

function emitter() {
  const emitted: Array<{ event: string; payload: { status: string } }> = [];
  return {
    emitted,
    emit: (event: string, payload: { status: string }) => {
      emitted.push({ event, payload });
      return true;
    },
  };
}

// ── After commit, or not at all ────────────────────────────────────────────

test('a status is announced once the committed order says it', async () => {
  const events = emitter();
  const reads = [OrderStatus.CONFIRMED, OrderStatus.SHIPPED];
  const announcer = new OrderStatusAnnouncer(
    events,
    async () => reads.shift() ?? OrderStatus.SHIPPED,
    [1, 1, 1],
    noSleep,
  );

  const sent = await announcer.announce({
    userId: 'u-1',
    orderId: 'o-1',
    orderNumber: 'R-1',
    status: OrderStatus.SHIPPED,
  });

  assert.equal(sent, true);
  assert.equal(events.emitted.length, 1);
  assert.equal(events.emitted[0].event, AppEvent.OrderStatusChanged);
});

test('a move that rolled back is never announced', async () => {
  const events = emitter();
  const announcer = new OrderStatusAnnouncer(
    events,
    async () => OrderStatus.CONFIRMED,
    [1, 1, 1],
    noSleep,
  );

  const sent = await announcer.announce({
    userId: 'u-1',
    orderId: 'o-1',
    orderNumber: 'R-1',
    status: OrderStatus.SHIPPED,
  });

  assert.equal(sent, false);
  assert.equal(events.emitted.length, 0);
});

// ── The workflow decides what is worth saying ──────────────────────────────

function workflowWorld(before: OrderStatus, children: SellerOrderStatus[]) {
  const events = emitter();
  let committed: OrderStatus = before;
  const tx = {
    order: {
      findUnique: async () => ({ status: before, userId: 'u-1', number: 'R-7' }),
      update: async (args: { data: { status: OrderStatus } }) => {
        committed = args.data.status;
        return {};
      },
    },
    sellerOrder: { findMany: async () => children.map((status) => ({ status })) },
    payment: { findUnique: async () => ({ paidAt: null }) },
  };
  const prisma = {
    order: { findUnique: async () => ({ status: committed }) },
  };
  const workflow = new SellerOrderWorkflowService(
    prisma as never,
    {} as never,
    events as never,
  );
  return { workflow, tx, events };
}

const settle = () => new Promise((resolve) => setTimeout(resolve, 400));

test('her parcel leaving the boutique rings her phone', async () => {
  const { workflow, tx, events } = workflowWorld(OrderStatus.CONFIRMED, [
    SellerOrderStatus.IN_TRANSIT,
  ]);

  await workflow.syncParent(tx as never, 'o-1', { id: 's-1', role: 'SELLER' });
  await settle();

  assert.equal(events.emitted.length, 1);
  assert.equal(events.emitted[0].payload.status, OrderStatus.SHIPPED);
});

test('she is not told about a cancellation she made herself', async () => {
  const { workflow, tx, events } = workflowWorld(OrderStatus.CONFIRMED, [
    SellerOrderStatus.CANCELLED_BY_CUSTOMER,
  ]);

  await workflow.syncParent(tx as never, 'o-1', { id: 'u-1', role: 'CUSTOMER' });
  await settle();

  assert.equal(events.emitted.length, 0);
});

test('a re-derivation that changes nothing says nothing', async () => {
  const { workflow, tx, events } = workflowWorld(OrderStatus.SHIPPED, [
    SellerOrderStatus.IN_TRANSIT,
  ]);

  await workflow.syncParent(tx as never, 'o-1', { id: 's-1', role: 'SELLER' });
  await settle();

  assert.equal(events.emitted.length, 0);
});

// ── What the notice says, and where it opens ───────────────────────────────

function notifications(overrides: Record<string, unknown> = {}) {
  const created: Array<{ userId: string; title: string; body: string; data: unknown }> = [];
  const prisma = {
    sellerOrder: {
      findMany: async () => [
        { id: 'so-1', number: 'R-7-A', sellerId: 'seller-a', _count: { items: 2 } },
        { id: 'so-2', number: 'R-7-B', sellerId: 'seller-b', _count: { items: 1 } },
      ],
    },
    notification: { findFirst: async () => null },
    ...overrides,
  };
  const repo = {
    create: async (data: { userId: string; title: string; body: string; data: unknown }) => {
      created.push(data);
      return { id: `n-${created.length}` };
    },
  };
  const push = { isConfigured: () => false };
  const service = new NotificationsService(
    push as never,
    repo as never,
    prisma as never,
    {} as never,
  );
  return { service, created };
}

test('order notices speak in Arabic whatever case the status arrives in', () => {
  const { service } = notifications();
  assert.equal(service.orderBody('SHIPPED'), 'طلبكِ في الطريق إليكِ! 🚚');
  assert.match(service.orderBody('DELIVERED'), /وصل طلبكِ/);
  assert.match(service.orderBody('PARTIALLY_SHIPPED'), /جزء من طلبكِ/);
  assert.notEqual(service.orderBody('CONFIRMED'), 'تغيّرت حالة طلبكِ.');
});

test('every boutique in a confirmed order hears about its own parcel', async () => {
  const { service, created } = notifications();

  await service.onOrderConfirmedForSellers({
    userId: 'u-1',
    orderId: 'o-1',
    orderNumber: 'R-7',
    status: OrderStatus.CONFIRMED,
  });

  assert.deepEqual(
    created.map((n) => n.userId),
    ['seller-a', 'seller-b'],
  );
  assert.match(created[0].body, /R-7-A/);
  assert.match(created[0].body, /2 قطع/);
  assert.equal(
    deepLinkFor('order', created[0].data as never),
    'reem://seller/orders/so-1',
  );
  assert.equal(collapseKeyFor('order', created[0].data as never), 'seller-order-so-1');
});

test('a parcel already announced to its boutique is not announced again', async () => {
  const { service, created } = notifications({
    notification: { findFirst: async () => ({ id: 'n-old' }) },
  });

  await service.onOrderConfirmedForSellers({
    userId: 'u-1',
    orderId: 'o-1',
    orderNumber: 'R-7',
    status: OrderStatus.CONFIRMED,
  });

  assert.equal(created.length, 0);
});

test('an order still waiting on payment is not yet a boutique’s business', async () => {
  const { service, created } = notifications();

  await service.onOrderConfirmedForSellers({
    userId: 'u-1',
    orderId: 'o-1',
    orderNumber: 'R-7',
    status: OrderStatus.PENDING_PAYMENT,
  });

  assert.equal(created.length, 0);
});

test('the buyer’s own order notice still opens her order', () => {
  assert.equal(deepLinkFor('order', { orderId: 'o-1' } as never), 'reem://order/o-1');
});

// ── Support is told a customer is waiting ──────────────────────────────────

function supportWorld(ticket: {
  assignedTo: string | null;
  ownerSuspended?: boolean;
}) {
  const told: string[] = [];
  const prisma = {
    supportTicket: {
      findFirst: async () => null,
      findUnique: async () => ({
        id: 't-1',
        userId: 'u-1',
        subject: 'وين طلبي؟',
        status: 'OPEN',
        assignedTo: ticket.assignedTo,
      }),
      create: async () => ({ id: 't-1' }),
      update: async () => ({}),
      updateMany: async () => ({ count: 1 }),
    },
    supportMessage: {
      create: async (args: { data: { body: string } }) => ({
        id: 'm-1',
        body: args.data.body,
        internal: false,
        createdAt: new Date(),
      }),
      findMany: async () => [],
    },
    user: {
      findMany: async () => [{ id: 'agent-1' }, { id: 'agent-2' }],
      // The owner, if she can still sign in.
      findFirst: async (args: { where: { id: string } }) =>
        ticket.ownerSuspended ? null : { id: args.where.id },
    },
  };
  const notices = {
    notifyAccount: async (input: { userId: string }) => {
      told.push(input.userId);
    },
  };
  const service = new SupportService(prisma as never, notices as never);
  return { service, told };
}

const customer = { id: 'u-1', role: UserRole.CUSTOMER } as never;
const agent = { id: 'agent-1', role: UserRole.SUPPORT } as never;

test('a new ticket reaches the support team', async () => {
  const { service, told } = supportWorld({ assignedTo: null });
  await service.open(customer, { subject: 'وين طلبي؟', body: 'تأخر' });
  assert.deepEqual(told, ['agent-1', 'agent-2']);
});

test('her reply on an owned ticket rings only its owner', async () => {
  const { service, told } = supportWorld({ assignedTo: 'agent-2' });
  await service.reply('t-1', customer, { body: 'لسا ما وصل' });
  assert.deepEqual(told, ['agent-2']);
});

test('a ticket whose owner is suspended rings the line instead of nobody', async () => {
  const { service, told } = supportWorld({
    assignedTo: 'agent-2',
    ownerSuspended: true,
  });
  await service.reply('t-1', customer, { body: 'لسا ما وصل' });
  assert.deepEqual(told, ['agent-1', 'agent-2']);
});

test('support answering tells her, not support', async () => {
  const { service, told } = supportWorld({ assignedTo: 'agent-1' });
  await service.reply('t-1', agent, { body: 'بالطريق' });
  assert.deepEqual(told, ['u-1']);
});
