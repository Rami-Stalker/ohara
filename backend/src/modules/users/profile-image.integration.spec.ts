import assert from 'node:assert/strict';
import test from 'node:test';
import { EventEmitter2 } from '@nestjs/event-emitter';
import { MediaAssetStatus, PrismaClient, UserRole } from '@prisma/client';

import { MediaService } from '../media/media.service';
import { PrismaService } from '../../prisma/prisma.service';
import { UsersRepository } from './users.repository';
import { UsersService } from './users.service';

/**
 * Her profile photograph is her own upload, served from here.
 *
 * `image_url` accepted any `http(s)` URL, so a profile could show a picture
 * from a server its owner ran — which then saw the address of everyone who
 * opened her page or a review she wrote, and could swap the picture whenever
 * it liked. Checked against real `MediaAsset` rows with the real media
 * service, inside a transaction that is rolled back.
 */

const prisma = new PrismaClient();
const ORIGIN = 'https://api.ohara.test';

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

test.after(() => prisma.$disconnect());

function dbTest(name: string, body: (tx: Tx, users: UsersService) => Promise<void>) {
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
            const db = tx as unknown as PrismaService;
            const media = new MediaService(
              db,
              // An origin is configured, as production requires (MEDIA_PUBLIC_ORIGIN).
              {
                get: (key: string) =>
                  key === 'media.publicOrigin' ? ORIGIN : undefined,
              } as never,
              { name: 'local', publicUrl: (key: string) => `/media/files/${key}` } as never,
              {} as never,
            );
            await body(
              tx,
              new UsersService(new UsersRepository(db), db, media, new EventEmitter2()),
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

const uniq = (tag: string) =>
  `${tag}${Date.now().toString(36)}${Math.random().toString(36).slice(2, 7)}`;

function makeUser(tx: Tx, tag: string, imageUrl: string | null = null) {
  return tx.user.create({
    data: {
      name: `avatar-${tag}`,
      username: `av_${uniq(tag)}`,
      phone: `+9638${Math.floor(10000000 + Math.random() * 89999999)}`,
      passwordHash: 'x',
      role: UserRole.CUSTOMER,
      imageUrl,
    },
  });
}

/** An avatar she uploaded — the URL the upload endpoint answered with. */
async function avatarOf(tx: Tx, ownerId: string): Promise<string> {
  const key = `test/${uniq('avatar')}.jpg`;
  await tx.mediaAsset.create({
    data: {
      ownerId,
      driver: 'local',
      storageKey: key,
      mimeType: 'image/jpeg',
      byteSize: 1000,
      checksum: uniq('sum'),
      variants: [],
      purpose: 'avatar',
    },
  });
  return `/media/files/${key}`;
}

const notUploaded = (error: { response?: { code?: string } }) =>
  error.response?.code === 'MEDIA_NOT_UPLOADED';

dbTest('a photograph from somebody else’s server is refused', async (tx, users) => {
  const her = await makeUser(tx, 'her');
  const other = await makeUser(tx, 'other');

  for (const url of [
    'https://tracker.example/pixel.jpg',
    'http://192.168.1.4:3000/elsewhere.jpg',
    // Another woman's upload is not hers to wear.
    await avatarOf(tx, other.id),
    // Her own key, on a host that is not ours.
    `https://evil.example${await avatarOf(tx, her.id)}`,
  ]) {
    await assert.rejects(users.updateMe(her.id, { image_url: url }), notUploaded, url);
  }
  const row = await tx.user.findUniqueOrThrow({ where: { id: her.id } });
  assert.equal(row.imageUrl, null, 'nothing was saved by a refused attempt');
});

dbTest('her own upload is saved and claimed', async (tx, users) => {
  const her = await makeUser(tx, 'her');
  const url = await avatarOf(tx, her.id);

  const saved = await users.updateMe(her.id, { image_url: url });
  assert.equal(saved.image_url, url);
  // The same upload at the absolute address this platform serves it from.
  const absolute = `${ORIGIN}${url}`;
  assert.equal((await users.updateMe(her.id, { image_url: absolute })).image_url, absolute);
  const asset = await tx.mediaAsset.findFirstOrThrow({
    where: { storageKey: url.replace('/media/files/', '') },
  });
  assert.equal(asset.status, MediaAssetStatus.ATTACHED, 'claimed, so the sweeper keeps it');
});

dbTest('the photo she already has may be sent back with the rest of the form', async (tx, users) => {
  // Set at sign-up, before this rule, from a provider's address.
  const legacy = 'https://lh3.googleusercontent.example/a/photo.jpg';
  const her = await makeUser(tx, 'her', legacy);

  const saved = await users.updateMe(her.id, { name: 'اسم جديد', image_url: legacy });
  assert.equal(saved.image_url, legacy);
  // Clearing it needs no upload.
  const cleared = await users.updateMe(her.id, { image_url: null });
  assert.equal(cleared.image_url, null);
  // …and once it is gone, it cannot be put back from outside.
  await assert.rejects(users.updateMe(her.id, { image_url: legacy }), notUploaded);
});
