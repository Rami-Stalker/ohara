import assert from 'node:assert/strict';
import test from 'node:test';
import { NotificationType, Prisma } from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';
import { FavoritesService } from './favorites.service';

/**
 * «نزل السعر» and «رجعت القطعة» used to be written straight into the inbox,
 * so they never reached a phone and ignored her «العروض» switch. What is
 * pinned here is the hand-off: both alerts go through the notification
 * service, once per woman, with a destination that opens the piece.
 */
function world() {
  const sent: Array<Parameters<NotificationsService['notifySavedPieceChanged']>[0]> = [];
  const written: unknown[] = [];
  const prisma = {
    product: {
      findUnique: async () => ({ id: 'p-1', title: 'فستان سهرة' }),
    },
    // Saved with the heart by u-1 and u-2, and in a collection by u-2 again.
    favorite: {
      findMany: async () => [{ userId: 'u-1' }, { userId: 'u-2' }],
    },
    wishlistCollectionItem: {
      findMany: async () => [{ collection: { userId: 'u-2' } }],
    },
    notification: {
      createMany: async (args: unknown) => {
        written.push(args);
        return { count: 0 };
      },
    },
  } as unknown as PrismaService;
  const notifications = {
    notifySavedPieceChanged: async (
      input: Parameters<NotificationsService['notifySavedPieceChanged']>[0],
    ) => {
      sent.push(input);
      return input.userIds.length;
    },
  } as unknown as NotificationsService;
  return { service: new FavoritesService(prisma, notifications), sent, written };
}

test('a price drop goes through the notification service, once per woman', async () => {
  const { service, sent, written } = world();
  const result = await service.notifyPriceDrop(
    'p-1',
    new Prisma.Decimal(20000),
    new Prisma.Decimal(15000),
  );

  assert.equal(result.recipients, 2);
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].userIds.sort(), ['u-1', 'u-2']);
  assert.equal(sent[0].type, NotificationType.promo);
  // Never both: the inbox row is the service's to write.
  assert.equal(written.length, 0);
});

test('a price rise tells nobody', async () => {
  const { service, sent } = world();
  await service.notifyPriceDrop(
    'p-1',
    new Prisma.Decimal(15000),
    new Prisma.Decimal(20000),
  );
  assert.equal(sent.length, 0);
});

test('back in stock opens the piece, not the inbox', async () => {
  const { service, sent } = world();
  await service.notifyBackInStock('p-1');

  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].data, {
    product_id: 'p-1',
    deep_link: 'reem://product-details?id=p-1',
  });
});
