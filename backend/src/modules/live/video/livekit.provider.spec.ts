import assert from 'node:assert/strict';
import test from 'node:test';
import { JwtService } from '@nestjs/jwt';
import { ConfigService } from '@nestjs/config';

import { liveVideoProviderFactory } from '../live.module';
import { DisabledLiveVideoProvider } from './live-video.provider';
import { LiveKitProvider } from './livekit.provider';

const config = {
  url: 'wss://ohara.livekit.cloud',
  apiKey: 'APIkey123',
  apiSecret: 'a-secret-long-enough-for-hs256-signing',
  tokenTtlSeconds: 600,
};

test('a viewer token may watch but not publish, and is signed by the API key', () => {
  const provider = new LiveKitProvider(config);
  const join = provider.join({ room: 'ohara-r1', identity: 'user-1', displayName: 'ريم', canPublish: false });
  assert.equal(join.url, config.url);
  assert.equal(join.room, 'ohara-r1');
  const claims = new JwtService().verify(join.token, { secret: config.apiSecret, algorithms: ['HS256'] });
  assert.equal(claims.iss, config.apiKey);
  assert.equal(claims.sub, 'user-1');
  assert.equal(claims.name, 'ريم');
  assert.equal(claims.exp - claims.iat, 600);
  assert.deepEqual(claims.video, {
    room: 'ohara-r1',
    roomJoin: true,
    canSubscribe: true,
    canPublish: false,
    canPublishData: false,
  });
});

test('the boutique gets a publishing token for her own room', () => {
  const provider = new LiveKitProvider(config);
  const join = provider.join({ room: 'ohara-r2', identity: 'seller-9', displayName: 'بوتيك', canPublish: true });
  const claims = new JwtService().verify(join.token, { secret: config.apiSecret });
  assert.equal(claims.video.canPublish, true);
  assert.equal(join.canPublish, true);
});

test('a token signed with another secret does not verify', () => {
  const join = new LiveKitProvider(config).join({ room: 'r', identity: 'x', displayName: 'x', canPublish: false });
  assert.throws(() => new JwtService().verify(join.token, { secret: 'another-secret-entirely-xxxxxxxx' }));
});

test('without complete LiveKit settings, video is off rather than broken', () => {
  const make = (live: unknown) => liveVideoProviderFactory({ get: () => live } as unknown as ConfigService);
  assert.ok(make(undefined) instanceof DisabledLiveVideoProvider);
  assert.ok(make({ provider: 'none' }) instanceof DisabledLiveVideoProvider);
  assert.ok(make({ provider: 'livekit', url: config.url, apiKey: 'k' }) instanceof DisabledLiveVideoProvider);
  const on = make({ provider: 'livekit', ...config });
  assert.ok(on instanceof LiveKitProvider);
  assert.equal(on.enabled, true);
  assert.equal(new DisabledLiveVideoProvider().enabled, false);
});
