import assert from 'node:assert/strict';
import test from 'node:test';
import { AddressInfo } from 'node:net';
import { Controller, Get, INestApplication, Module, Version } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';

import {
  canonicalPath,
  enableApiVersioning,
  requestedApiVersion,
} from './api-versioning';

// ── The path every route-reasoning check is given ───────────────────────

test('a versioned path is the same route as the bare one', () => {
  assert.equal(canonicalPath('/v1/seller/orders', ''), '/seller/orders');
  assert.equal(canonicalPath('/seller/orders', ''), '/seller/orders');
  assert.equal(canonicalPath('/v12/a/b?x=1', ''), '/a/b');
  assert.equal(canonicalPath('/v1', ''), '/');
  assert.equal(canonicalPath('/v1/orders/:id/cancel', ''), '/orders/:id/cancel');
});

test('the global prefix comes off first, then the version', () => {
  assert.equal(canonicalPath('/api/v1/seller/orders', 'api'), '/seller/orders');
  assert.equal(canonicalPath('/api/seller/orders', '/api/'), '/seller/orders');
  // Only a leading prefix: a route that merely contains the word keeps it.
  assert.equal(canonicalPath('/seller/api/v1', 'api'), '/seller/api/v1');
});

test('only a real version segment is removed', () => {
  // A route that happens to begin with "v" is not a version.
  assert.equal(canonicalPath('/value/plans', ''), '/value/plans');
  assert.equal(canonicalPath('/visual-search', ''), '/visual-search');
  assert.equal(canonicalPath('/v1beta/x', ''), '/v1beta/x');
  // Nor is a version further down the path.
  assert.equal(canonicalPath('/media/v1/file', ''), '/media/v1/file');
});

test('the requested version is read the same way', () => {
  assert.equal(requestedApiVersion('/v1/products', ''), '1');
  assert.equal(requestedApiVersion('/api/v2/products', 'api'), '2');
  assert.equal(requestedApiVersion('/products', ''), null);
  assert.equal(requestedApiVersion('/value/plans', ''), null);
});

// ── The routing contract, on a real HTTP server ──────────────────────────

@Controller('things')
class ThingsController {
  @Get()
  list() {
    return { shape: 'original' };
  }

  // What a breaking change later looks like: a second handler for v2 only.
  @Version('2')
  @Get()
  listV2() {
    return { shape: 'new' };
  }

  @Get('plain')
  plain() {
    return { ok: true };
  }
}

@Module({ controllers: [ThingsController] })
class ThingsModule {}

async function serve(prefix?: string): Promise<{ app: INestApplication; base: string }> {
  const app = await NestFactory.create(ThingsModule, { logger: false });
  if (prefix) app.setGlobalPrefix(prefix);
  enableApiVersioning(app);
  await app.listen(0, '127.0.0.1');
  const { port } = app.getHttpServer().address() as AddressInfo;
  return { app, base: `http://127.0.0.1:${port}` };
}

async function get(url: string): Promise<{ status: number; body: unknown }> {
  const response = await fetch(url);
  const text = await response.text();
  return { status: response.status, body: text ? JSON.parse(text) : null };
}

test('every route answers at the bare path and at /v1, identically', async () => {
  const { app, base } = await serve();
  try {
    for (const path of ['/things/plain', '/v1/things/plain']) {
      assert.deepEqual(await get(`${base}${path}`), { status: 200, body: { ok: true } }, path);
    }
    // A version nobody declared does not exist.
    assert.equal((await get(`${base}/v3/things/plain`)).status, 404);
  } finally {
    await app.close();
  }
});

test('a v2 handler changes /v2 only — the shipped shapes stay put', async () => {
  const { app, base } = await serve();
  try {
    assert.deepEqual((await get(`${base}/things`)).body, { shape: 'original' });
    assert.deepEqual((await get(`${base}/v1/things`)).body, { shape: 'original' });
    assert.deepEqual((await get(`${base}/v2/things`)).body, { shape: 'new' });
    // A route with no v2 handler is not silently served at /v2.
    assert.equal((await get(`${base}/v2/things/plain`)).status, 404);
  } finally {
    await app.close();
  }
});

test('behind a global prefix the version sits after it', async () => {
  const { app, base } = await serve('api');
  try {
    assert.equal((await get(`${base}/api/things/plain`)).status, 200);
    assert.equal((await get(`${base}/api/v1/things/plain`)).status, 200);
    assert.equal((await get(`${base}/v1/api/things/plain`)).status, 404);
  } finally {
    await app.close();
  }
});
