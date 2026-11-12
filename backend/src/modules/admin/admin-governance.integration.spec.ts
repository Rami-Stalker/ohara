import assert from 'node:assert/strict';
import test from 'node:test';
import {
  AuditSeverity,
  PrismaClient,
  ProductStatus,
  ReportStatus,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { AuditService } from '../auth/audit.service';
import { AuthService } from '../auth/auth.service';
import { TotpService } from '../auth/totp/totp.service';
import { AdminService } from './admin.service';
import { AdminListQueryDto } from './dto/admin.dto';

/**
 * The console's governance writes, against real Postgres.
 *
 * Every one of these used to be an endpoint with no screen behind it, so the
 * behaviour that mattered — that a suspension is recorded, that a settings
 * change names who made it, that a queue can be paged past its first page —
 * had never been exercised by anything. Each case runs inside a transaction
 * that is rolled back, so the database is left as it was found.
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

function dbTest(name: string, body: () => Promise<void>): void {
  test(name, async (t) => {
    if (!reachable) {
      t.skip('no database reachable');
      return;
    }
    await body();
  });
}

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

async function inRolledBackTx(body: (tx: Tx) => Promise<void>): Promise<void> {
  let failure: unknown;
  try {
    await prisma.$transaction(
      async (tx) => {
        try {
          await body(tx);
        } catch (error) {
          failure = error;
        }
        throw new Rollback();
      },
      { timeout: 30000 },
    );
  } catch (error) {
    if (!(error instanceof Rollback)) throw error;
  }
  if (failure) throw failure;
}

/**
 * The service under test, bound to the transaction.
 *
 * `AuthService` is only reached by the seller-review passthrough, which has
 * its own suite; TOTP only by the privileged-role guard, which is asserted
 * here through the role it refuses.
 */
function serviceFor(tx: Tx): AdminService {
  const prismaLike = flatten(tx);
  return new AdminService(
    prismaLike,
    {} as unknown as AuthService,
    { isConfirmed: async () => false } as unknown as TotpService,
    new AuditService(prismaLike),
  );
}

let sequence = 0;
function unique(tag: string): string {
  sequence += 1;
  return `${Date.now()}${sequence}${Math.floor(Math.random() * 1000)}${tag}`;
}

async function makeUser(tx: Tx, tag: string, role: UserRole = UserRole.CUSTOMER) {
  const u = unique(tag);
  return tx.user.create({
    data: {
      name: `adm-${tag}`,
      username: `adm_${u}`,
      phone: `+9639${Math.floor(10000000 + Math.random() * 89999999)}`,
      passwordHash: 'x',
      role,
    },
  });
}

async function auditEntries(tx: Tx, actorId: string) {
  return tx.auditLog.findMany({
    where: { actorId, category: 'admin' },
    orderBy: { createdAt: 'desc' },
  });
}

dbTest('suspending an account is recorded against the administrator', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'actor', UserRole.ADMIN);
    const shopper = await makeUser(tx, 'subject');
    const service = serviceFor(tx);

    const updated = await service.updateUser(admin.id, shopper.id, {
      disabled: true,
      reason: 'Repeated chargebacks',
    });

    assert.equal(updated.is_disabled, true);
    assert.ok(updated.disabled_at);

    const entries = await auditEntries(tx, admin.id);
    assert.equal(entries.length, 1);
    assert.equal(entries[0].action, 'user_access_changed');
    // Locking someone out is the entry an incident review looks for, so it
    // must not be filed at the same weight as a routine read.
    assert.equal(entries[0].severity, AuditSeverity.WARNING);

    const metadata = entries[0].metadata as Record<string, unknown>;
    assert.equal(metadata.user_id, shopper.id);
    assert.equal(metadata.disabled_from, false);
    assert.equal(metadata.disabled_to, true);
    assert.equal(metadata.reason, 'Repeated chargebacks');
  }),
);

dbTest('restoring an account clears the suspension', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'actor2', UserRole.ADMIN);
    const shopper = await makeUser(tx, 'subject2');
    const service = serviceFor(tx);

    await service.updateUser(admin.id, shopper.id, {
      disabled: true,
      reason: 'Under investigation',
    });
    const restored = await service.updateUser(admin.id, shopper.id, {
      disabled: false,
      reason: 'Cleared',
    });

    assert.equal(restored.is_disabled, false);
    assert.equal(restored.disabled_at, null);
  }),
);

dbTest('an administrator cannot suspend or demote herself', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'self', UserRole.ADMIN);
    const service = serviceFor(tx);

    await assert.rejects(
      () => service.updateUser(admin.id, admin.id, { disabled: true }),
      /another administrator/i,
    );
  }),
);

dbTest('a privileged role is refused until an authenticator exists', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'granter', UserRole.SUPER_ADMIN);
    const staff = await makeUser(tx, 'grantee');
    const service = serviceFor(tx);

    await assert.rejects(
      () =>
        service.updateUser(admin.id, staff.id, {
          role: UserRole.FINANCE_ADMIN,
          reason: 'Joins the finance team',
        }),
      /authenticator/i,
    );

    // A refused grant is not an action, so it leaves no entry behind either.
    assert.equal((await auditEntries(tx, admin.id)).length, 0);
  }),
);

dbTest('a support lead cannot suspend an administrator above her', () =>
  inRolledBackTx(async (tx) => {
    const lead = await makeUser(tx, 'lead', UserRole.SUPPORT_ADMIN);
    const boss = await makeUser(tx, 'boss', UserRole.SUPER_ADMIN);
    const service = serviceFor(tx);

    await assert.rejects(
      () => service.updateUser(lead.id, boss.id, { disabled: true }),
      /below your own/i,
    );
    const after = await tx.user.findUniqueOrThrow({ where: { id: boss.id } });
    assert.equal(after.disabledAt, null);
    assert.equal((await auditEntries(tx, lead.id)).length, 0);
  }),
);

dbTest('an empty account change is refused rather than audited', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'noop', UserRole.ADMIN);
    const shopper = await makeUser(tx, 'noop-subject');
    const service = serviceFor(tx);

    await assert.rejects(
      () => service.updateUser(admin.id, shopper.id, { reason: 'nothing' }),
      /role, a suspension/i,
    );
    assert.equal((await auditEntries(tx, admin.id)).length, 0);
  }),
);

dbTest('a setting write answers masked, like the list', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'settings3', UserRole.SUPER_ADMIN);
    const service = serviceFor(tx);

    const saved = await service.upsertSystemSetting(admin.id, {
      key: `test.${unique('k')}`,
      value: { token: 'hidden' },
      sensitive: true,
    });
    assert.equal(saved.value, null);
    assert.equal(saved.sensitive, true);

    await assert.rejects(
      () =>
        service.upsertSystemSetting(admin.id, {
          key: `test.${unique('k')}`,
          value: undefined,
        }),
      /needs a value/i,
    );
  }),
);

dbTest('commission paging is over the ledger, not the rules beside it', () =>
  inRolledBackTx(async (tx) => {
    const service = serviceFor(tx);
    await tx.commissionLedger.deleteMany({});
    await tx.commissionRule.create({
      data: { name: `rule ${unique('r')}`, rateBps: 1000 },
    });

    const query = new AdminListQueryDto();
    query.limit = 5;
    const page = await service.commissions(query);
    // Every ledger row (none) is on page one, so there is no page two.
    assert.equal(page.has_more, false);
    assert.ok(page.items.length >= 1);
  }),
);

dbTest('a ticket has one owner: the second claim is refused, a lead may take over', () =>
  inRolledBackTx(async (tx) => {
    const customer = await makeUser(tx, 'tk-c');
    const first = await makeUser(tx, 'tk-a', UserRole.SUPPORT);
    const second = await makeUser(tx, 'tk-b', UserRole.SUPPORT);
    const lead = await makeUser(tx, 'tk-l', UserRole.SUPPORT_ADMIN);
    const service = serviceFor(tx);
    const ticket = await tx.supportTicket.create({
      data: { userId: customer.id, subject: 'طلبي لم يصل' },
    });

    await service.claimSupportTicket(first, ticket.id, true);
    await assert.rejects(
      () => service.claimSupportTicket(second, ticket.id, true),
      /already taken/i,
    );
    // Nor may she release what is not hers.
    await assert.rejects(
      () => service.claimSupportTicket(second, ticket.id, false),
      /owner or a support lead/i,
    );
    let row = await tx.supportTicket.findUniqueOrThrow({ where: { id: ticket.id } });
    assert.equal(row.assignedTo, first.id);

    // An owner on leave must not strand the customer.
    await service.claimSupportTicket(lead, ticket.id, true);
    row = await tx.supportTicket.findUniqueOrThrow({ where: { id: ticket.id } });
    assert.equal(row.assignedTo, lead.id);

    await service.claimSupportTicket(lead, ticket.id, false);
    row = await tx.supportTicket.findUniqueOrThrow({ where: { id: ticket.id } });
    assert.equal(row.assignedTo, null);

    const actions = (await auditEntries(tx, lead.id)).map((e) => e.action);
    assert.deepEqual(actions.sort(), [
      'support_ticket_claimed',
      'support_ticket_released',
    ]);
  }),
);

dbTest('the support queue puts the longest wait first and names the owner', () =>
  inRolledBackTx(async (tx) => {
    const customer = await makeUser(tx, 'q-c');
    const agent = await makeUser(tx, 'q-a', UserRole.SUPPORT);
    const service = serviceFor(tx);
    const marker = `wait ${unique('q')}`;
    const older = await tx.supportTicket.create({
      data: {
        userId: customer.id,
        subject: `${marker} older`,
        lastMessageAt: new Date(Date.now() - 3 * 3600_000),
        assignedTo: agent.id,
      },
    });
    await tx.supportTicket.create({
      data: {
        userId: customer.id,
        subject: `${marker} newer`,
        lastMessageAt: new Date(Date.now() - 60_000),
      },
    });

    const query = new AdminListQueryDto();
    query.q = marker;
    const page = await service.support(query);

    assert.equal(page.items.length, 2);
    assert.equal(page.items[0].id, older.id);
    assert.equal(page.items[0].assigned_name, 'adm-q-a');
    assert.ok(page.items[0].waiting_since);
    assert.equal(page.items[1].assigned_name, null);
  }),
);

dbTest('a timed suspension lifts on its own, and only the one that is due', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'timed', UserRole.ADMIN);
    const brief = await makeUser(tx, 'timed-brief');
    const long = await makeUser(tx, 'timed-long');
    const forever = await makeUser(tx, 'timed-forever');
    const service = serviceFor(tx);

    const suspended = await service.updateUser(admin.id, brief.id, {
      disabled: true,
      disabled_for_days: 1,
      reason: 'Cooling off',
    });
    assert.ok(suspended.disabled_until);
    await service.updateUser(admin.id, long.id, {
      disabled: true,
      disabled_for_days: 30,
    });
    await service.updateUser(admin.id, forever.id, { disabled: true });

    // Two days on: the one-day suspension is over, the others are not.
    const later = new Date(Date.now() + 2 * 24 * 60 * 60_000);
    await service.liftExpiredSuspensions(later);

    const [b, l, f] = await Promise.all(
      [brief, long, forever].map((u) =>
        tx.user.findUniqueOrThrow({ where: { id: u.id } }),
      ),
    );
    assert.equal(b.disabledAt, null);
    assert.equal(b.disabledUntil, null);
    assert.ok(l.disabledAt);
    assert.ok(f.disabledAt);
    assert.equal(f.disabledUntil, null);

    // Restoring by hand clears the end with the suspension.
    await service.updateUser(admin.id, long.id, { disabled: false });
    const restored = await tx.user.findUniqueOrThrow({ where: { id: long.id } });
    assert.equal(restored.disabledUntil, null);
  }),
);

dbTest('an account its owner deleted is never lifted by the sweep', () =>
  inRolledBackTx(async (tx) => {
    const gone = await makeUser(tx, 'timed-gone');
    await tx.user.update({
      where: { id: gone.id },
      data: {
        disabledAt: new Date(),
        disabledUntil: new Date(Date.now() - 1000),
        deletedAt: new Date(),
      },
    });
    await serviceFor(tx).liftExpiredSuspensions();
    const row = await tx.user.findUniqueOrThrow({ where: { id: gone.id } });
    assert.ok(row.disabledAt);
  }),
);

dbTest('a duration without a suspension is refused', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'timed-bad', UserRole.ADMIN);
    const shopper = await makeUser(tx, 'timed-bad-s');
    await assert.rejects(
      () =>
        serviceFor(tx).updateUser(admin.id, shopper.id, {
          disabled: false,
          disabled_for_days: 3,
        }),
      /only applies to a suspension/,
    );
  }),
);

dbTest('a setting remembers what it was, and a rollback puts it back', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'hist', UserRole.SUPER_ADMIN);
    const service = serviceFor(tx);
    const key = `test.${unique('h')}`;

    await service.upsertSystemSetting(admin.id, { key, value: { rate: 10 } });
    await service.upsertSystemSetting(admin.id, { key, value: { rate: 99 } });

    const history = await service.systemSettingHistory(key);
    assert.deepEqual(
      history.items.map((v) => v.value),
      [{ rate: 99 }, { rate: 10 }],
    );
    assert.equal(history.items[0].current, true);

    const good = history.items[1];
    const restoredFrom = (await service.systemSettingVersion(key, good.id)).id;
    await service.upsertSystemSetting(
      admin.id,
      { key, value: { rate: 10 }, sensitive: false },
      restoredFrom,
    );

    const setting = await tx.systemSetting.findUniqueOrThrow({ where: { key } });
    assert.deepEqual(setting.value, { rate: 10 });
    const after = await service.systemSettingHistory(key);
    assert.equal(after.items.length, 3);
    assert.equal(after.items[0].restored_from, good.id);

    // The current value is not a rollback target.
    await assert.rejects(
      () => service.systemSettingVersion(key, after.items[0].id),
      /already the current value/,
    );
  }),
);

dbTest('a sensitive setting\'s history lists without its values', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'hist2', UserRole.SUPER_ADMIN);
    const service = serviceFor(tx);
    const key = `test.${unique('h')}`;
    await service.upsertSystemSetting(admin.id, {
      key,
      value: { token: 'one' },
      sensitive: true,
    });
    await service.upsertSystemSetting(admin.id, {
      key,
      value: { token: 'two' },
    });
    const history = await service.systemSettingHistory(key);
    assert.ok(history.items.every((v) => v.value === null && v.sensitive));
  }),
);

dbTest('a settings change is attributed and does not leak a secret', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'settings', UserRole.SUPER_ADMIN);
    const service = serviceFor(tx);
    const key = `test.${unique('k')}`;

    await service.upsertSystemSetting(admin.id, {
      key,
      value: { token: 'super-secret' },
      sensitive: true,
    });

    const entries = await auditEntries(tx, admin.id);
    assert.equal(entries[0].action, 'system_setting_changed');
    const metadata = entries[0].metadata as Record<string, unknown>;
    assert.equal(metadata.key, key);
    assert.equal(metadata.created, true);
    // The audit log is read by more people than the setting is.
    assert.equal('value' in metadata, false);

    // And the list masks it too.
    const listed = await service.systemSettings();
    const row = listed.items.find((item) => item.key === key);
    assert.ok(row);
    assert.equal(row.sensitive, true);
    assert.equal(row.value, null);
  }),
);

dbTest('a non-sensitive setting keeps its value visible', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'settings2', UserRole.SUPER_ADMIN);
    const service = serviceFor(tx);
    const key = `test.${unique('k')}`;

    await service.upsertSystemSetting(admin.id, {
      key,
      value: { enabled: true },
      sensitive: false,
    });

    const listed = await service.systemSettings();
    const row = listed.items.find((item) => item.key === key);
    assert.ok(row);
    assert.deepEqual(row.value, { enabled: true });
    assert.equal(row.updated_by, admin.id);
  }),
);

dbTest('a report decision is recorded and stamps the resolution time', () =>
  inRolledBackTx(async (tx) => {
    const admin = await makeUser(tx, 'reporter', UserRole.ADMIN);
    const service = serviceFor(tx);
    const report = await tx.adminReport.create({
      data: { title: 'Weekly sales', type: 'sales', payload: {} },
    });

    const decided = await service.updateReport(admin.id, report.id, {
      status: ReportStatus.RESOLVED,
    });

    assert.equal(decided.status, ReportStatus.RESOLVED);
    // `resolved_at`, because this queue answers in the same snake_case as the
    // rest of the console now. It used to hand the console a raw Prisma row.
    assert.ok(decided.resolved_at);
    const entries = await auditEntries(tx, admin.id);
    assert.equal(entries[0].action, 'report_decided');
  }),
);

dbTest('the users list pages and counts the whole table', () =>
  inRolledBackTx(async (tx) => {
    const service = serviceFor(tx);
    const marker = unique('page');
    for (let i = 0; i < 3; i += 1) {
      await tx.user.create({
        data: {
          name: `pager ${marker}`,
          username: `pager_${marker}_${i}`,
          phone: `+9639${Math.floor(10000000 + Math.random() * 89999999)}`,
          passwordHash: 'x',
        },
      });
    }

    const query = new AdminListQueryDto();
    query.q = `pager ${marker}`;
    query.limit = 2;

    const first = await service.users(query);
    assert.equal(first.items.length, 2);
    assert.equal(first.total, 3);
    assert.equal(first.has_more, true);

    query.page = 2;
    const second = await service.users(query);
    assert.equal(second.items.length, 1);
    assert.equal(second.has_more, false);
    // The second page is different rows, not the same ones again.
    const ids = new Set([
      ...first.items.map((item) => item.id),
      ...second.items.map((item) => item.id),
    ]);
    assert.equal(ids.size, 3);
  }),
);

dbTest('searching products asks the database, not the current page', () =>
  inRolledBackTx(async (tx) => {
    const service = serviceFor(tx);
    const category = await tx.category.findFirst();
    if (!category) return; // A catalogue with no categories has no products.

    const marker = unique('sku');
    await tx.product.create({
      data: {
        slug: `probe-${marker}`,
        title: `Probe ${marker}`,
        description: 'A product created only to be searched for.',
        categoryId: category.id,
        status: ProductStatus.DRAFT,
      },
    });

    const query = new AdminListQueryDto();
    query.q = marker;
    const found = await service.products(query);

    assert.equal(found.total, 1);
    assert.equal(found.items.length, 1);

    // And the status filter narrows it rather than being ignored.
    query.status = ProductStatus.ACTIVE;
    const filtered = await service.products(query);
    assert.equal(filtered.total, 0);
  }),
);
