import assert from 'node:assert/strict';
import test from 'node:test';
import { SellerOrderStatus } from '@prisma/client';

import { DeliveryService } from '../delivery/delivery.service';
import { OrdersService } from './orders.service';

/**
 * «بيوصلك بين…» on the order page. Pinned: the window is anchored to when
 * she ordered (so it does not drift every time she opens the page), it
 * disappears once nothing is left to arrive, and it says when it has passed.
 */
type WindowInput = {
  createdAt: Date;
  governorate: string;
  district: string | null;
  sellerOrders: Array<{ status: SellerOrderStatus }>;
};

function windowOf(input: WindowInput, zone: object | null = { etaHoursMin: 24, etaHoursMax: 72 }) {
  const delivery = { resolveZone: async () => zone } as unknown as DeliveryService;
  const service = new OrdersService(
    {} as never,
    {} as never,
    {} as never,
    {} as never,
    {} as never,
    {} as never,
    delivery,
  );
  return (
    service as unknown as {
      deliveryWindow(order: WindowInput): Promise<{ from: string; to: string; late: boolean } | null>;
    }
  ).deliveryWindow(input);
}

const placed = new Date('2026-11-01T09:00:00.000Z');

test('the window is the zone ETA, counted from when she ordered', async () => {
  const window = await windowOf({
    createdAt: placed,
    governorate: 'دمشق',
    district: null,
    sellerOrders: [{ status: SellerOrderStatus.IN_TRANSIT }],
  });
  assert.equal(window?.from, '2026-11-02T09:00:00.000Z');
  assert.equal(window?.to, '2026-11-04T09:00:00.000Z');
});

test('a window already gone is marked late', async () => {
  const window = await windowOf({
    createdAt: new Date(Date.now() - 10 * 24 * 60 * 60 * 1000),
    governorate: 'دمشق',
    district: null,
    sellerOrders: [{ status: SellerOrderStatus.PREPARING }],
  });
  assert.equal(window?.late, true);
});

test('nothing left to arrive, no window', async () => {
  const window = await windowOf({
    createdAt: placed,
    governorate: 'دمشق',
    district: null,
    sellerOrders: [
      { status: SellerOrderStatus.DELIVERED },
      { status: SellerOrderStatus.CANCELLED_BY_SELLER },
    ],
  });
  assert.equal(window, null);
});

test('no zone for the address, no promise', async () => {
  const window = await windowOf(
    {
      createdAt: placed,
      governorate: 'مكان مجهول',
      district: null,
      sellerOrders: [{ status: SellerOrderStatus.NEW }],
    },
    null,
  );
  assert.equal(window, null);
});
