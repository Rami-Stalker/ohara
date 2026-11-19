import assert from 'node:assert/strict';
import test from 'node:test';
import { ExecutionContext, HttpException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';

import { validateEnv } from '../../config/env.validation';
import {
  AppVersionGuard,
  compareAppVersions,
  parseAppVersion,
} from './app-version';

test('a version is its numbers; a build or pre-release tag is not part of it', () => {
  assert.deepEqual(parseAppVersion('1.0.1'), [1, 0, 1]);
  assert.deepEqual(parseAppVersion('1.0.1+7'), [1, 0, 1]);
  assert.deepEqual(parseAppVersion(' 2.4 '), [2, 4]);
  assert.deepEqual(parseAppVersion('1.3.0-rc1'), [1, 3, 0]);
  for (const junk of ['', 'latest', '1..2', 'v1.2', '1.2.3.4.5', '١.٢']) {
    assert.equal(parseAppVersion(junk), null, junk);
  }
});

test('versions compare by number, not as text', () => {
  const cmp = (a: string, b: string) =>
    Math.sign(compareAppVersions(parseAppVersion(a)!, parseAppVersion(b)!));
  assert.equal(cmp('1.10.0', '1.9.0'), 1, '10 is newer than 9, though "1" < "9"');
  assert.equal(cmp('1.2', '1.2.0'), 0);
  assert.equal(cmp('1.2.0', '1.2.1'), -1);
  assert.equal(cmp('2.0.0', '1.99.99'), 1);
});

// ── The guard ────────────────────────────────────────────────────────────

const guardWith = (minimum: string) =>
  new AppVersionGuard({
    get: (key: string) =>
      key === 'appVersion.minimum'
        ? minimum
        : key === 'appVersion.storeUrls'
          ? { android: 'https://play.example/ohara', ios: '' }
          : undefined,
  } as unknown as ConfigService);

const call = (path: string, headers: Record<string, string> = {}) =>
  ({
    getType: () => 'http',
    switchToHttp: () => ({ getRequest: () => ({ path, headers }) }),
  }) as unknown as ExecutionContext;

const refusal = (guard: AppVersionGuard, context: ExecutionContext) => {
  try {
    guard.canActivate(context);
    return null;
  } catch (error) {
    assert.ok(error instanceof HttpException);
    return { status: error.getStatus(), body: error.getResponse() as Record<string, unknown> };
  }
};

test('an older build is told to update, with its own store', () => {
  const result = refusal(
    guardWith('1.2.0'),
    call('/v1/products', { 'x-app-version': '1.1.9+40', 'x-app-platform': 'android' }),
  );
  assert.equal(result?.status, 426);
  assert.equal(result?.body.code, 'UPGRADE_REQUIRED');
  assert.equal(result?.body.error, 'Upgrade Required');
  assert.equal(result?.body.min_version, '1.2.0');
  assert.equal(result?.body.store_url, 'https://play.example/ohara');

  // A platform with no store configured still gets the refusal, without a link.
  const ios = refusal(guardWith('1.2.0'), call('/products', { 'x-app-version': '1.0.0', 'x-app-platform': 'ios' }));
  assert.equal(ios?.status, 426);
  assert.equal(ios?.body.store_url, null);
});

test('the current build and newer ones pass', () => {
  for (const version of ['1.2.0', '1.2.0+99', '1.10.0', '2.0.0']) {
    assert.equal(refusal(guardWith('1.2.0'), call('/v1/products', { 'x-app-version': version })), null, version);
  }
});

test('what cannot be judged is let through', () => {
  const guard = guardWith('1.2.0');
  // Every build shipped before the header existed sends none.
  assert.equal(refusal(guard, call('/products')), null);
  assert.equal(refusal(guard, call('/products', { 'x-app-version': 'nonsense' })), null);
  // A load balancer is not an app, whatever it sends.
  assert.equal(refusal(guard, call('/health', { 'x-app-version': '0.1.0' })), null);
  assert.equal(refusal(guard, call('/v1/health/ready', { 'x-app-version': '0.1.0' })), null);
});

test('with no minimum configured nothing is enforced', () => {
  assert.equal(refusal(guardWith(''), call('/products', { 'x-app-version': '0.0.1' })), null);
});

test('a minimum that is not a version stops the server from starting', () => {
  // Everything else valid is borrowed from the test environment itself.
  assert.throws(
    () => validateEnv({ ...process.env, MIN_APP_VERSION: 'latest' }),
    /MIN_APP_VERSION "latest" is not a version/,
  );
});
