import assert from 'node:assert/strict';
import test from 'node:test';
import {
  ApprovalStatus,
  CommissionStatus,
  PrismaClient,
  UserRole,
} from '@prisma/client';

import { AuthUser } from '../../common/decorators/current-user.decorator';
import { PrismaService } from '../../prisma/prisma.service';
import { AuditService } from '../auth/audit.service';
import { AuthService } from '../auth/auth.service';
import { TotpService } from '../auth/totp/totp.service';
import { AdminService } from './admin.service';
import { ApprovalAction, ApprovalsService } from './approvals.service';

/**
 * Two-person approval, against real Postgres.
 *
 * What is pinned is the promise, not the plumbing: a dangerous change by a
 * non-super administrator does not happen until a *different* person who
 * could have made it herself says yes. Each case rolls back.
 */
const prisma = new PrismaClient();
let reachable = false;

test.before(async () => {
  try {
    await prisma.$queryRaw`SELECT 1`;
    reachable = true;
  } catch {
    reachable = false;
  }
});

/** Nested transactions flattened onto the one the test rolls back. */
function flatten(tx: unknown): PrismaService {
  return new Proxy(tx as Record<string, unknown>, {
    get(target, prop, receiver) {
      if (prop === '$transaction') {
        return async (fn: unknown) => {
          if (Array.isArray(fn)) return Promise.all(fn);
          return (fn as (inner: unknown) => unknown)(tx);
        };
      }
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
}

class Rollback extends Error {}
type Tx = Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

interface World {
  tx: Tx;
  approvals: ApprovalsService;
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
            const db = flatten(tx);
            const audit = new AuditService(db);
            const admin = new AdminService(
              db,
              {} as unknown as AuthService,
              // Every grantee here has her authenticator; the TOTP rule has
              // its own test in the governance suite.
              { isConfirmed: async () => true } as unknown as TotpService,
              audit,
            );
            await body({ tx, approvals: new ApprovalsService(db, admin, audit) });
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
async function makeUser(tx: Tx, role: UserRole): Promise<AuthUser> {
  seq += 1;
  const user = await tx.user.create({
    data: {
      name: `apr-${role.toLowerCase()}-${seq}`,
      username: `apr_${Date.now()}_${seq}_${Math.floor(Math.random() * 1e6)}`,
      phone: `+9639${Math.floor(10000000 + Math.random() * 89999999)}`,
      passwordHash: 'x',
      role,
    },
  });
  return { id: user.id, phone: user.phone, role: user.role };
}

const roleOf = async (tx: Tx, id: string) =>
  (await tx.user.findUniqueOrThrow({ where: { id } })).role;

function isRequest(
  result: unknown,
): asserts result is { approval_required: true; request: { id: string; status: string } } {
  assert.equal(
    (result as { approval_required?: boolean }).approval_required,
    true,
    'the change was applied instead of being held for approval',
  );
}

dbTest('an administrator granting a staff role only asks; a second one makes it so', async ({ tx, approvals }) => {
  const asker = await makeUser(tx, UserRole.ADMIN);
  const approver = await makeUser(tx, UserRole.ADMIN);
  const grantee = await makeUser(tx, UserRole.CUSTOMER);

  const held = await approvals.updateUser(asker, grantee.id, {
    role: UserRole.SUPPORT,
    reason: 'Joins the support desk',
  });
  isRequest(held);
  assert.equal(await roleOf(tx, grantee.id), UserRole.CUSTOMER);

  const decided = await approvals.approve(approver, held.request.id);
  assert.equal(decided.status, ApprovalStatus.APPROVED);
  assert.equal(decided.decided_by, approver.id);
  assert.equal(await roleOf(tx, grantee.id), UserRole.SUPPORT);
});

dbTest('nobody approves her own request', async ({ tx, approvals }) => {
  const asker = await makeUser(tx, UserRole.ADMIN);
  const grantee = await makeUser(tx, UserRole.CUSTOMER);
  const held = await approvals.updateUser(asker, grantee.id, {
    role: UserRole.SUPPORT,
  });
  isRequest(held);

  await assert.rejects(
    () => approvals.approve(asker, held.request.id),
    /someone other than its author/,
  );
  assert.equal(await roleOf(tx, grantee.id), UserRole.CUSTOMER);
});

dbTest('approving is not a way to borrow a permission', async ({ tx, approvals }) => {
  const asker = await makeUser(tx, UserRole.ADMIN);
  // Finance holds no `user:manage`.
  const outsider = await makeUser(tx, UserRole.FINANCE_ADMIN);
  const grantee = await makeUser(tx, UserRole.CUSTOMER);
  const held = await approvals.updateUser(asker, grantee.id, {
    role: UserRole.SUPPORT,
  });
  isRequest(held);

  await assert.rejects(
    () => approvals.approve(outsider, held.request.id),
    /may not take yourself/,
  );
});

dbTest('the approver must outrank the role being granted, like the asker', async ({ tx, approvals }) => {
  const asker = await makeUser(tx, UserRole.ADMIN);
  // A support lead holds `user:manage` but sits below OPERATIONS_ADMIN.
  const junior = await makeUser(tx, UserRole.SUPPORT_ADMIN);
  const grantee = await makeUser(tx, UserRole.CUSTOMER);
  const held = await approvals.updateUser(asker, grantee.id, {
    role: UserRole.OPERATIONS_ADMIN,
  });
  isRequest(held);

  await assert.rejects(
    () => approvals.approve(junior, held.request.id),
    /below your own/,
  );
  // Refused, so still waiting — not silently "approved" with nothing done.
  const row = await tx.adminApprovalRequest.findUniqueOrThrow({
    where: { id: held.request.id },
  });
  assert.equal(row.status, ApprovalStatus.PENDING);
  assert.equal(row.decidedBy, null);
  assert.equal(await roleOf(tx, grantee.id), UserRole.CUSTOMER);
});

dbTest('a request that could never be carried out is refused when asked', async ({ tx, approvals }) => {
  const asker = await makeUser(tx, UserRole.SUPPORT_ADMIN);
  const grantee = await makeUser(tx, UserRole.CUSTOMER);

  await assert.rejects(
    () => approvals.updateUser(asker, grantee.id, { role: UserRole.ADMIN }),
    /below your own/,
  );
  assert.equal(await tx.adminApprovalRequest.count({ where: { requestedBy: asker.id } }), 0);
});

dbTest('asking twice is one question', async ({ tx, approvals }) => {
  const asker = await makeUser(tx, UserRole.ADMIN);
  const grantee = await makeUser(tx, UserRole.CUSTOMER);
  isRequest(await approvals.updateUser(asker, grantee.id, { role: UserRole.SUPPORT }));

  // The unique index refuses the second insert, which aborts this test's
  // transaction — so it is asserted last, and by its message.
  await assert.rejects(
    () => approvals.updateUser(asker, grantee.id, { role: UserRole.SUPPORT }),
    /already waiting|current transaction is aborted|Unique constraint/,
  );
});

dbTest('a super administrator, and an ordinary change, act directly', async ({ tx, approvals }) => {
  const root = await makeUser(tx, UserRole.SUPER_ADMIN);
  const admin = await makeUser(tx, UserRole.ADMIN);
  const grantee = await makeUser(tx, UserRole.CUSTOMER);
  const shopper = await makeUser(tx, UserRole.CUSTOMER);

  await approvals.updateUser(root, grantee.id, { role: UserRole.SUPPORT });
  assert.equal(await roleOf(tx, grantee.id), UserRole.SUPPORT);

  // Suspending a shopper is not one of the three; it happens now.
  const suspended = await approvals.updateUser(admin, shopper.id, {
    disabled: true,
    reason: 'Chargebacks',
  });
  assert.equal((suspended as { is_disabled: boolean }).is_disabled, true);
  assert.equal(await tx.adminApprovalRequest.count({ where: { requestedBy: admin.id } }), 0);
});

dbTest('declaring commission paid by hand is refused, alone or with a second accountant', async ({ tx, approvals }) => {
  // A sale becomes paid when the payout carrying it is released, which moves
  // the cash in the same transaction. Flipping the status by hand moved no
  // money and took the sale out of every future payout, so it is refused
  // before any approval is even opened.
  const seller = await makeUser(tx, UserRole.SELLER);
  const first = await makeUser(tx, UserRole.FINANCE_ADMIN);
  const entry = await tx.commissionLedger.create({
    data: {
      sellerId: seller.id,
      gross: 100000,
      commission: 10000,
      net: 90000,
      status: CommissionStatus.EARNED,
    },
  });

  for (const status of [CommissionStatus.PAID, CommissionStatus.REVERSED]) {
    await assert.rejects(
      () => approvals.updateCommissionLedger(first, entry.id, { status }),
      (error: unknown) =>
        JSON.stringify((error as { response?: unknown }).response ?? '').includes(
          'COMMISSION_STATUS_NEEDS_MONEY_MOVEMENT',
        ),
    );
  }
  const row = await tx.commissionLedger.findUniqueOrThrow({ where: { id: entry.id } });
  assert.equal(row.status, CommissionStatus.EARNED);
  assert.equal(
    await tx.adminApprovalRequest.count({ where: { requestedBy: first.id } }),
    0,
  );

  // Holding a sale back and letting it go remain a person's call.
  await approvals.updateCommissionLedger(first, entry.id, {
    status: CommissionStatus.PENDING,
  });
  const held = await tx.commissionLedger.findUniqueOrThrow({ where: { id: entry.id } });
  assert.equal(held.status, CommissionStatus.PENDING);
});

dbTest('whoever asked may withdraw; a lapsed request cannot be approved', async ({ tx, approvals }) => {
  const asker = await makeUser(tx, UserRole.ADMIN);
  const approver = await makeUser(tx, UserRole.ADMIN);
  const one = await makeUser(tx, UserRole.CUSTOMER);
  const two = await makeUser(tx, UserRole.CUSTOMER);

  const first = await approvals.updateUser(asker, one.id, { role: UserRole.SUPPORT });
  isRequest(first);
  const withdrawn = await approvals.reject(asker, first.request.id);
  assert.equal(withdrawn.status, ApprovalStatus.CANCELLED);

  const second = await approvals.updateUser(asker, two.id, { role: UserRole.SUPPORT });
  isRequest(second);
  await tx.adminApprovalRequest.update({
    where: { id: second.request.id },
    data: { expiresAt: new Date(Date.now() - 1000) },
  });
  await assert.rejects(
    () => approvals.approve(approver, second.request.id),
    /expired/,
  );
  assert.equal(await roleOf(tx, two.id), UserRole.CUSTOMER);

  const queue = await approvals.list();
  assert.equal(
    queue.items.some((item) => item.id === second.request.id && item.status === ApprovalStatus.PENDING),
    false,
  );
  // The payload never leaves the server.
  assert.equal('payload' in queue.items[0], false);
});

dbTest('rolling back a sensitive setting waits for a second person too', async ({ tx, approvals }) => {
  const root = await makeUser(tx, UserRole.SUPER_ADMIN);
  const admin = await makeUser(tx, UserRole.ADMIN);
  const other = await makeUser(tx, UserRole.ADMIN);
  // `authorization:manage` is SUPER_ADMIN's by default; these two hold it
  // through an assignment, as a real deployment grants it.
  const key = `test.rollback.${Date.now()}`;
  await approvals.upsertSystemSetting(root, { key, value: 'old-secret', sensitive: true });
  await approvals.upsertSystemSetting(root, { key, value: 'new-secret', sensitive: true });
  const versions = await tx.systemSettingVersion.findMany({
    where: { settingKey: key },
    orderBy: { createdAt: 'asc' },
  });

  const held = await approvals.rollbackSystemSetting(admin, key, versions[0].id);
  isRequest(held);
  let setting = await tx.systemSetting.findUniqueOrThrow({ where: { key } });
  assert.equal(setting.value, 'new-secret');

  // Approved by a holder of the permission, it is the stored value that
  // comes back, and the new version says which one it restored.
  await approvals.approve(root, held.request.id);
  setting = await tx.systemSetting.findUniqueOrThrow({ where: { key } });
  assert.equal(setting.value, 'old-secret');
  const latest = await tx.systemSettingVersion.findFirstOrThrow({
    where: { settingKey: key },
    orderBy: { createdAt: 'desc' },
  });
  assert.equal(latest.restoredFrom, versions[0].id);
  void other;
});

test('the three gated actions are named once', () => {
  assert.deepEqual(Object.values(ApprovalAction).sort(), [
    'commission.mark_paid',
    'setting.change_sensitive',
    'user.grant_role',
  ]);
});
