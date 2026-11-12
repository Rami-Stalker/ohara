import assert from 'node:assert/strict';
import test from 'node:test';
import { AuditSeverity, PrismaClient, UserRole } from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { AuditService } from '../auth/audit.service';
import { AuthService } from '../auth/auth.service';
import { TotpService } from '../auth/totp/totp.service';
import { AdminService } from './admin.service';
import { AdminAuditQueryDto } from './dto/admin.dto';

/**
 * The audit trail's hash chain, against real Postgres — the triggers are the
 * mechanism, so nothing short of the database can test them. Each case runs
 * in a transaction that is rolled back, tampering included.
 *
 * The shared test database may already hold flagged lines from other suites'
 * clean-ups, so no case asserts the whole chain is intact: each asserts what
 * its own tampering did to the verdict.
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

function dbTest(name: string, body: (tx: Tx, admin: AdminService) => Promise<void>) {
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
            await body(
              tx,
              new AdminService(
                db,
                {} as unknown as AuthService,
                {} as unknown as TotpService,
                new AuditService(db),
              ),
            );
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

async function writeLines(tx: Tx, n: number, severity = AuditSeverity.WARNING) {
  const ids: string[] = [];
  for (let i = 0; i < n; i += 1) {
    const line = await tx.auditLog.create({
      data: {
        action: `chain_probe_${i}`,
        category: 'admin',
        outcome: 'success',
        severity,
        metadata: { probe: i },
      },
    });
    ids.push(line.id);
  }
  return tx.auditLog.findMany({
    where: { id: { in: ids } },
    orderBy: { chainSeq: 'asc' },
  });
}

dbTest('each new line is numbered, hashed and linked to the one before', async (tx, admin) => {
  const before = await admin.verifyAuditChain();
  const lines = await writeLines(tx, 3);

  for (const line of lines) {
    assert.ok(line.chainSeq !== null && line.rowHash, 'a line was written unchained');
    assert.match(line.rowHash!, /^[0-9a-f]{64}$/);
  }
  assert.equal(lines[1].prevHash, lines[0].rowHash);
  assert.equal(lines[2].prevHash, lines[1].rowHash);

  const after = await admin.verifyAuditChain();
  assert.equal(after.head_hash, lines[2].rowHash);
  assert.equal(after.lines, before.lines + 3);
  // Writing honestly does not introduce a fault that was not there.
  assert.equal(after.altered_at, before.altered_at);
  assert.equal(after.broken_at, before.broken_at);
});

dbTest('a line cannot be edited through the application', async (tx) => {
  const [line] = await writeLines(tx, 1);
  await assert.rejects(
    () =>
      tx.auditLog.update({
        where: { id: line.id },
        data: { action: 'nothing_to_see_here' },
      }),
    /append-only/,
  );
});

dbTest('an edit made behind the trigger\'s back is found, at that line', async (tx, admin) => {
  const lines = await writeLines(tx, 3);
  // What someone with enough access, or a careless script, could do.
  await tx.$executeRawUnsafe('ALTER TABLE "audit_logs" DISABLE TRIGGER "audit_logs_append_only"');
  await tx.auditLog.update({
    where: { id: lines[1].id },
    data: { metadata: { probe: 'rewritten' } },
  });
  await tx.$executeRawUnsafe('ALTER TABLE "audit_logs" ENABLE TRIGGER "audit_logs_append_only"');

  const verdict = await admin.verifyAuditChain();
  assert.equal(verdict.intact, false);
  // The first altered line is this one, unless the shared database already
  // held an older fault — never a later one.
  assert.ok(BigInt(verdict.altered_at!) <= lines[1].chainSeq!);
});

dbTest('removing a recent warning is reported; the chain still closes over it', async (tx, admin) => {
  const lines = await writeLines(tx, 3);
  await tx.auditLog.delete({ where: { id: lines[1].id } });

  const tombstone = await tx.auditLogPruned.findUnique({
    where: { chainSeq: lines[1].chainSeq! },
  });
  assert.ok(tombstone, 'the removal left no trace');

  const verdict = await admin.verifyAuditChain();
  assert.equal(verdict.intact, false);
  assert.ok(BigInt(verdict.unexplained_removal_at!) <= lines[1].chainSeq!);
  // Its neighbours still link through the tombstone, so it is not "broken".
  assert.ok(
    verdict.broken_at === null || BigInt(verdict.broken_at) < lines[0].chainSeq!,
  );
});

dbTest('a removal with no tombstone breaks the chain at the next line', async (tx, admin) => {
  const lines = await writeLines(tx, 3);
  await tx.$executeRawUnsafe('ALTER TABLE "audit_logs" DISABLE TRIGGER "audit_logs_prune"');
  await tx.auditLog.delete({ where: { id: lines[1].id } });
  await tx.$executeRawUnsafe('ALTER TABLE "audit_logs" ENABLE TRIGGER "audit_logs_prune"');

  const verdict = await admin.verifyAuditChain();
  assert.equal(verdict.intact, false);
  assert.ok(BigInt(verdict.broken_at!) <= lines[2].chainSeq!);
});

dbTest('the tombstones cannot be cleaned up either', async (tx) => {
  const lines = await writeLines(tx, 1);
  await tx.auditLog.delete({ where: { id: lines[0].id } });
  await assert.rejects(
    () => tx.auditLogPruned.deleteMany({ where: { chainSeq: lines[0].chainSeq! } }),
    /append-only/,
  );
});

dbTest('the trail filters by severity, actor and record, and exports with its hashes', async (tx, admin) => {
  const actor = await tx.user.create({
    data: {
      name: 'audit-filter',
      username: `audit_filter_${Date.now()}`,
      phone: `+9639${Math.floor(10000000 + Math.random() * 89999999)}`,
      passwordHash: 'x',
      role: UserRole.ADMIN,
    },
  });
  const target = '0b6f0a3c-0000-4000-8000-00000000abcd';
  await tx.auditLog.create({
    data: {
      actorId: actor.id,
      action: 'probe_critical',
      category: 'admin',
      outcome: 'success',
      severity: AuditSeverity.CRITICAL,
      targetId: target,
    },
  });
  await tx.auditLog.create({
    data: {
      actorId: actor.id,
      action: 'probe_info',
      category: 'admin',
      outcome: 'success',
      severity: AuditSeverity.INFO,
      metadata: { order_id: target },
    },
  });

  const query = new AdminAuditQueryDto();
  query.actor_id = actor.id;
  assert.equal((await admin.auditLogs(query)).total, 2);

  query.status = 'CRITICAL';
  const critical = await admin.auditLogs(query);
  assert.deepEqual(critical.items.map((i) => i.action), ['probe_critical']);
  assert.ok(critical.items[0].row_hash);

  // By record: the indexed column and the older metadata-only lines alike.
  const byTarget = new AdminAuditQueryDto();
  byTarget.target_id = target;
  assert.equal((await admin.auditLogs(byTarget)).total, 2);

  const file = await admin.exportAuditLogs(actor.id, query);
  const text = file.buffer.toString('utf8');
  assert.ok(text.startsWith('﻿chain_seq,created_at,severity'));
  assert.ok(text.includes('probe_critical'));
  assert.equal(text.includes('probe_info'), false);
  // And the export is itself on the record.
  const exported = await tx.auditLog.findFirst({
    where: { actorId: actor.id, action: 'audit_log_exported' },
  });
  assert.ok(exported);
});
