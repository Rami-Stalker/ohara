import assert from 'node:assert/strict';
import test from 'node:test';
import { Notification, NotificationType } from '@prisma/client';

import { serializeNotification } from './settings.serializer';

/**
 * The inbox row carries the same destination the phone notification does,
 * so tapping it in either place opens the same screen.
 */
const row = (type: NotificationType, data: unknown): Notification =>
  ({
    id: 'n-1',
    userId: 'u-1',
    title: 't',
    body: 'b',
    type,
    imageUrl: null,
    data,
    isRead: false,
    createdAt: new Date('2026-11-08T00:00:00Z'),
  }) as unknown as Notification;

test('a support reply opens its conversation', () => {
  const out = serializeNotification(
    row(NotificationType.system, { deep_link: 'reem://support/tk-1' }),
  );
  assert.equal(out.deep_link, 'reem://support/tk-1');
});

test('an order notice opens the order', () => {
  const out = serializeNotification(row(NotificationType.order, { orderId: 'o-1' }));
  assert.match(out.deep_link, /o-1/);
});
