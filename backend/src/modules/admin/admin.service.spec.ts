import assert from 'node:assert/strict';
import test from 'node:test';
import { AdminService } from './admin.service';

const service = Object.create(AdminService.prototype) as {
  formatTrend(current: number, previous: number): string;
  formatPointTrend(current: number, previous: number): string;
};

test('formatTrend reports positive, negative, and zero baselines', () => {
  assert.equal(service.formatTrend(150, 100), '+50%');
  assert.equal(service.formatTrend(75, 100), '-25%');
  assert.equal(service.formatTrend(0, 0), '+0%');
  assert.equal(service.formatTrend(42, 0), '+100%');
});

test('formatPointTrend reports percentage-point movement', () => {
  assert.equal(service.formatPointTrend(12.25, 10), '+2.3%');
  assert.equal(service.formatPointTrend(9.9, 10), '-0.1%');
});

import { UserRole } from '@prisma/client';
import { mayAdminister } from './admin.service';

test('only a super administrator may grant or touch the top rank', () => {
  assert.equal(mayAdminister(UserRole.SUPER_ADMIN, UserRole.SUPER_ADMIN), true);
  assert.equal(
    mayAdminister(UserRole.SUPER_ADMIN, UserRole.CUSTOMER, UserRole.SUPER_ADMIN),
    true,
  );
  assert.equal(
    mayAdminister(UserRole.ADMIN, UserRole.CUSTOMER, UserRole.SUPER_ADMIN),
    false,
  );
  assert.equal(mayAdminister(UserRole.ADMIN, UserRole.SUPER_ADMIN), false);
});

test('user:manage reaches only accounts and roles below the actor', () => {
  // A support lead manages agents and shoppers…
  assert.equal(mayAdminister(UserRole.SUPPORT_ADMIN, UserRole.SUPPORT), true);
  assert.equal(
    mayAdminister(UserRole.SUPPORT_ADMIN, UserRole.CUSTOMER, UserRole.SUPPORT),
    true,
  );
  // …but cannot mint a peer, promote above herself, or reach upward.
  assert.equal(
    mayAdminister(UserRole.SUPPORT_ADMIN, UserRole.CUSTOMER, UserRole.SUPPORT_ADMIN),
    false,
  );
  assert.equal(
    mayAdminister(UserRole.SUPPORT_ADMIN, UserRole.CUSTOMER, UserRole.ADMIN),
    false,
  );
  assert.equal(mayAdminister(UserRole.SUPPORT_ADMIN, UserRole.FINANCE_ADMIN), false);
  assert.equal(mayAdminister(UserRole.OPERATIONS_ADMIN, UserRole.ADMIN), false);
  // An administrator still suspends and restores ordinary accounts.
  assert.equal(mayAdminister(UserRole.ADMIN, UserRole.SELLER), true);
  assert.equal(mayAdminister(UserRole.ADMIN, UserRole.OPERATIONS_ADMIN), true);
});
