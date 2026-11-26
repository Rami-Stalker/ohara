import assert from 'node:assert/strict';
import test from 'node:test';
import {
  CommerceAuthorKind,
  CommerceContentStatus,
  CommerceContentVisibility,
  PrismaClient,
  UserRole,
} from '@prisma/client';

import { AuthUser } from '../../common/decorators/current-user.decorator';
import { PrismaService } from '../../prisma/prisma.service';
import { CloseFriendsService } from '../close-friends/close-friends.service';
import { StoriesService } from './stories.service';
import { buildStickers } from './story-stickers';
import { StoryStickersService } from './story-stickers.service';

/**
 * «المقرّبات» and story stickers against real Postgres: who can see a
 * close-friends story, and what each person sees of its stickers. Rolled back.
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
test.after(async () => prisma.$disconnect());

function asPrisma(tx: Tx): PrismaService {
  return new Proxy(tx as unknown as Record<string, unknown>, {
    get(target, prop, receiver) {
      if (prop === '$transaction') {
        return async (fn: unknown) =>
          typeof fn === 'function' ? (fn as (t: Tx) => unknown)(tx) : Promise.all(fn as unknown[]);
      }
      return Reflect.get(target, prop, receiver);
    },
  }) as unknown as PrismaService;
}

function build(tx: Tx) {
  const db = asPrisma(tx);
  const notices: string[] = [];
  const notifications = {
    dispatch: async (_actor: string, dto: { title: string }) => {
      notices.push(dto.title);
    },
  };
  const stickers = new StoryStickersService(db, notifications as never);
  const stories = new StoriesService(
    db,
    { recordContentEngagement: () => {} } as never,
    undefined,
    stickers,
  );
  return { tx, stickers, stories, closeFriends: new CloseFriendsService(db), notices };
}
type World = ReturnType<typeof build>;

function dbTest(name: string, body: (world: World) => Promise<void>) {
  test(name, async (t) => {
    if (!reachable) return t.skip('no database reachable');
    let failure: unknown;
    try {
      await prisma.$transaction(
        async (tx) => {
          try {
            await body(build(tx));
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
const uniq = (tag: string) => `${Date.now()}${(seq += 1)}${tag}`;
const user = (tx: Tx, tag: string) =>
  tx.user.create({
    data: {
      name: `cf-${tag}`,
      username: `cf_${uniq(tag)}`,
      phone: `+9639${Math.floor(10_000_000 + Math.random() * 89_999_999)}`,
      passwordHash: 'x',
      role: UserRole.CUSTOMER,
      profileIsPublic: true,
    },
  });

async function story(
  world: World,
  authorId: string,
  visibility: CommerceContentVisibility,
) {
  const stickers = buildStickers(
    [
      { kind: 'poll', question: 'أي لون؟', options: ['أسود', 'خمري'] },
      { kind: 'question', prompt: 'اسأليني' },
      { kind: 'countdown', title: 'الإطلاق', ends_at: new Date(Date.now() + 3_600_000).toISOString() },
    ],
    new Date(),
  );
  const row = await world.tx.commerceContent.create({
    data: {
      authorId,
      authorKind: CommerceAuthorKind.CUSTOMER,
      authorIsPublic: true,
      contentType: 'story',
      status: CommerceContentStatus.PUBLISHED,
      moderationStatus: 'APPROVED',
      publishedAt: new Date(),
      expiresAt: new Date(Date.now() + 86_400_000),
      visibility,
      payload: { frames: [], stickers } as never,
      publicationTargets: ['STORY_FEED'],
    },
  });
  return { id: row.id, stickers };
}

const ids = (rows: { id: string }[]) => rows.map((row) => row.id);

dbTest('a close-friends story reaches the list and nobody else', async (world) => {
  const author = await user(world.tx, 'a');
  const friend = await user(world.tx, 'f');
  const follower = await user(world.tx, 'x');
  await world.tx.follow.create({ data: { followerId: follower.id, followingId: author.id } });
  await world.closeFriends.add(author.id, friend.id);
  const { id } = await story(world, author.id, CommerceContentVisibility.CLOSE_FRIENDS);

  const forFriend = await world.stories.list(friend.id);
  const forFollower = await world.stories.list(follower.id);
  const forGuest = await world.stories.list(undefined);
  const forAuthor = await world.stories.list(author.id);

  assert.ok(ids(forFriend).includes(id));
  assert.equal(forFriend.find((row) => row.id === id)!.audience, 'close_friends');
  assert.ok(!ids(forFollower).includes(id));
  assert.ok(!ids(forGuest).includes(id));
  assert.ok(ids(forAuthor).includes(id));

  // Removed from the list, gone from her tray.
  await world.closeFriends.remove(author.id, friend.id);
  assert.ok(!ids(await world.stories.list(friend.id)).includes(id));
});

dbTest('a stranger cannot vote on a story she cannot see', async (world) => {
  const author = await user(world.tx, 'a');
  const stranger = await user(world.tx, 's');
  const { id, stickers } = await story(world, author.id, CommerceContentVisibility.CLOSE_FRIENDS);
  await assert.rejects(
    world.stickers.respond(stranger.id, id, stickers[0].id, { option_index: 0 }),
    /not found/i,
  );
});

dbTest('a vote stands and reveals the tally; the author sees who voted', async (world) => {
  const author = await user(world.tx, 'a');
  const [v1, v2, v3] = await Promise.all([user(world.tx, '1'), user(world.tx, '2'), user(world.tx, '3')]);
  const { id, stickers } = await story(world, author.id, CommerceContentVisibility.PUBLIC);
  const poll = stickers[0].id;

  await world.stickers.respond(v1.id, id, poll, { option_index: 0 });
  await world.stickers.respond(v2.id, id, poll, { option_index: 0 });
  const mine = (await world.stickers.respond(v3.id, id, poll, { option_index: 1 })) as {
    results: number[];
    my_vote: number;
  };
  assert.deepEqual(mine.results, [67, 33]);
  assert.equal(mine.my_vote, 1);

  // A second tap does not change the vote.
  const again = (await world.stickers.respond(v3.id, id, poll, { option_index: 0 })) as {
    my_vote: number;
  };
  assert.equal(again.my_vote, 1);

  // Before voting, the tally is hidden in the tray.
  const outsider = await user(world.tx, 'o');
  const tray = await world.stories.list(outsider.id);
  const sticker = tray.find((row) => row.id === id)!.stickers[0] as { results: unknown };
  assert.equal(sticker.results, null);

  const results = await world.stickers.results({ id: author.id, role: UserRole.CUSTOMER } as AuthUser, id);
  const pollResults = results[0] as { total_votes: number; voters: unknown[] };
  assert.equal(pollResults.total_votes, 3);
  assert.equal(pollResults.voters.length, 3);

  await assert.rejects(
    world.stickers.respond(author.id, id, poll, { option_index: 0 }),
    /own sticker/,
  );
});

dbTest('questions reach the author; countdown reminders ring once', async (world) => {
  const author = await user(world.tx, 'a');
  const viewer = await user(world.tx, 'v');
  const { id, stickers } = await story(world, author.id, CommerceContentVisibility.PUBLIC);

  await world.stickers.respond(viewer.id, id, stickers[1].id, { text: 'شو المقاس؟' });
  const results = await world.stickers.results({ id: author.id, role: UserRole.CUSTOMER } as AuthUser, id);
  const answers = (results[1] as { answers: { text: string }[] }).answers;
  assert.deepEqual(answers.map((row) => row.text), ['شو المقاس؟']);

  const reminded = (await world.stickers.respond(viewer.id, id, stickers[2].id, { remind: true })) as {
    reminded: boolean;
  };
  assert.equal(reminded.reminded, true);

  const later = new Date(Date.now() + 2 * 3_600_000);
  assert.equal(await world.stickers.sendDueCountdownReminders(later), 1);
  assert.equal(await world.stickers.sendDueCountdownReminders(later), 0);
  assert.equal(world.notices.length, 1);
});
