import assert from 'node:assert/strict';
import test from 'node:test';
import { EventEmitter2 } from '@nestjs/event-emitter';
import {
  CommerceAuthorKind,
  CommerceContentStatus,
  ModerationStatus,
  PrismaClient,
  ProductStatus,
  UserRole,
} from '@prisma/client';

import { CacheService } from '../../common/cache/cache.service';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { PrismaService } from '../../prisma/prisma.service';
import { AuditService } from '../auth/audit.service';
import { AuthService } from '../auth/auth.service';
import { TotpService } from '../auth/totp/totp.service';
import { ContentModerationService } from '../commerce-content/moderation/content-moderation.service';
import { NotificationsService } from '../notifications/notifications.service';
import { AdminService } from './admin.service';
import { ModerationDecisionService } from './moderation-decision.service';

/**
 * A decision in the moderation queue, against real Postgres.
 *
 * The property under test is one sentence: a case never closes saying
 * something happened that did not. Each case runs in a transaction that is
 * rolled back.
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

class Rollback extends Error {}
type Tx = Parameters<Parameters<typeof prisma.$transaction>[0]>[0];

interface World {
  db: PrismaService;
  decisions: ModerationDecisionService;
  notices: Array<{ userId: string; title: string }>;
  moderator: AuthUser;
}

function asPrisma(tx: Tx): PrismaService {
  return new Proxy(tx as unknown as Record<string, unknown>, {
    get(target, prop, receiver) {
      if (prop === '$transaction') {
        return async (fn: unknown) => {
          if (Array.isArray(fn)) return Promise.all(fn);
          return (fn as (inner: Tx) => unknown)(tx);
        };
      }
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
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
            const db = asPrisma(tx);
            const audit = new AuditService(db);
            const notices: World['notices'] = [];
            const admin = new AdminService(
              db,
              {} as unknown as AuthService,
              {} as unknown as TotpService,
              audit,
            );
            const actor = await tx.user.create({
              data: {
                name: 'mod-actor',
                username: `mod_${Date.now()}_${Math.floor(Math.random() * 1e6)}`,
                phone: `+9639${Math.floor(10000000 + Math.random() * 89999999)}`,
                passwordHash: 'x',
                role: UserRole.CONTENT_MODERATOR,
              },
            });
            await body({
              db,
              notices,
              moderator: { id: actor.id, phone: actor.phone, role: actor.role },
              decisions: new ModerationDecisionService(
                db,
                admin,
                new ContentModerationService(
                  db,
                  audit,
                  new EventEmitter2(),
                  new CacheService(),
                ),
                {
                  notifyAccount: async (n: World['notices'][number]) => {
                    notices.push(n);
                  },
                } as unknown as NotificationsService,
              ),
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

const REASON = 'مخالف لسياسة المحتوى: إعلان مضلل';

async function aLivePost(db: PrismaService) {
  const post = await db.commerceContent.findFirst({
    where: {
      authorKind: CommerceAuthorKind.SELLER,
      status: CommerceContentStatus.PUBLISHED,
    },
    select: { id: true, authorId: true },
  });
  assert.ok(post, 'the seeded shop has no published post');
  return post;
}

async function aLiveProduct(db: PrismaService) {
  const product = await db.product.findFirst({
    where: { status: ProductStatus.ACTIVE, createdBySellerId: { not: null } },
    select: { id: true, createdBySellerId: true },
  });
  assert.ok(product, 'the seeded shop has no seller-listed active product');
  return product;
}

const openCase = (db: PrismaService, targetType: string, targetId: string) =>
  db.moderationCase.create({
    data: { targetType, targetId, reason: 'spam' },
  });

dbTest('upholding a report takes the post down, not just the case', async (w) => {
  const post = await aLivePost(w.db);
  const first = await openCase(w.db, 'commerce_content', post.id);
  const second = await openCase(w.db, 'commerce_content', post.id);

  const decided = await w.decisions.decide(w.moderator, first.id, {
    status: ModerationStatus.APPROVED,
    resolution: REASON,
  });

  assert.equal(decided.status, ModerationStatus.APPROVED);
  const after = await w.db.commerceContent.findUniqueOrThrow({
    where: { id: post.id },
  });
  assert.equal(after.status, CommerceContentStatus.REMOVED);
  assert.equal(after.removalReason, REASON);
  // One decision answers every report of the same post.
  const sibling = await w.db.moderationCase.findUniqueOrThrow({
    where: { id: second.id },
  });
  assert.equal(sibling.status, ModerationStatus.APPROVED);

  const entry = await w.db.auditLog.findFirst({
    where: { actorId: w.moderator.id, action: 'moderation_case_decided' },
  });
  assert.equal(
    (entry?.metadata as { enforcement?: string }).enforcement,
    'content_removed',
  );
});

dbTest('dismissing a report leaves the post up and clears its reports', async (w) => {
  const post = await aLivePost(w.db);
  const reported = await openCase(w.db, 'commerce_content', post.id);

  await w.decisions.decide(w.moderator, reported.id, {
    status: ModerationStatus.REJECTED,
    resolution: 'راجعناه ولا يخالف السياسة',
  });

  const after = await w.db.commerceContent.findUniqueOrThrow({
    where: { id: post.id },
  });
  assert.equal(after.status, CommerceContentStatus.PUBLISHED);
  assert.equal(after.reportsCount, 0);
});

dbTest('an upheld product report archives it and tells its seller why', async (w) => {
  const product = await aLiveProduct(w.db);
  const reported = await openCase(w.db, 'product', product.id);

  await w.decisions.decide(w.moderator, reported.id, {
    status: ModerationStatus.APPROVED,
    resolution: REASON,
  });

  const after = await w.db.product.findUniqueOrThrow({
    where: { id: product.id },
  });
  assert.equal(after.status, ProductStatus.ARCHIVED);
  assert.equal(w.notices.length, 1);
  assert.equal(w.notices[0].userId, product.createdBySellerId);
});

dbTest('a decision needs a reason the author can read', async (w) => {
  const post = await aLivePost(w.db);
  const reported = await openCase(w.db, 'commerce_content', post.id);

  await assert.rejects(
    () =>
      w.decisions.decide(w.moderator, reported.id, {
        status: ModerationStatus.APPROVED,
        resolution: 'لا',
      }),
    /at least 10/,
  );
  const untouched = await w.db.commerceContent.findUniqueOrThrow({
    where: { id: post.id },
  });
  assert.equal(untouched.status, CommerceContentStatus.PUBLISHED);
});

dbTest('a decided case cannot be flipped from the queue', async (w) => {
  const post = await aLivePost(w.db);
  const reported = await openCase(w.db, 'commerce_content', post.id);
  await w.decisions.decide(w.moderator, reported.id, {
    status: ModerationStatus.APPROVED,
    resolution: REASON,
  });

  await assert.rejects(
    () =>
      w.decisions.decide(w.moderator, reported.id, {
        status: ModerationStatus.REJECTED,
        resolution: 'تراجعنا عن القرار السابق',
      }),
    /already been decided/,
  );
});

dbTest('escalating moves the case and touches nothing else', async (w) => {
  const post = await aLivePost(w.db);
  const reported = await openCase(w.db, 'commerce_content', post.id);

  const escalated = await w.decisions.decide(w.moderator, reported.id, {
    status: ModerationStatus.ESCALATED,
  });
  assert.equal(escalated.status, ModerationStatus.ESCALATED);
  assert.equal(escalated.assigned_to, w.moderator.id);

  // …and an escalated case can still be decided, with the takedown.
  await w.decisions.decide(w.moderator, reported.id, {
    status: ModerationStatus.APPROVED,
    resolution: REASON,
  });
  const after = await w.db.commerceContent.findUniqueOrThrow({
    where: { id: post.id },
  });
  assert.equal(after.status, CommerceContentStatus.REMOVED);
});

dbTest('a case about something already gone closes without claiming a removal', async (w) => {
  const orphan = await openCase(
    w.db,
    'commerce_content',
    '00000000-0000-4000-8000-000000000000',
  );
  await w.decisions.decide(w.moderator, orphan.id, {
    status: ModerationStatus.APPROVED,
    resolution: REASON,
  });
  const entry = await w.db.auditLog.findFirst({
    where: { actorId: w.moderator.id, action: 'moderation_case_decided' },
  });
  assert.equal(
    (entry?.metadata as { enforcement?: string }).enforcement,
    'target_already_gone',
  );
});
