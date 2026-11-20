import assert from 'node:assert/strict';
import test from 'node:test';
import { landingAliasFor, qualityOf, wantsLandingPage } from './share-negotiation';

function request(headers: Record<string, string>, method = 'GET') {
  return { method, headers };
}

test('Accept quality: the most specific range decides', () => {
  assert.equal(qualityOf('text/html;q=0.5, */*', 'text', 'html'), 0.5);
  assert.equal(qualityOf('*/*;q=0.8', 'application', 'json'), 0.8);
  assert.equal(qualityOf('application/json', 'text', 'html'), 0);
});

const BROWSER =
  'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8';

test('a browser opening a shared salon link gets the landing page', () => {
  assert.equal(wantsLandingPage(request({ accept: BROWSER })), true);
});

test("WhatsApp's crawler gets the landing page whatever it accepts", () => {
  assert.equal(
    wantsLandingPage(request({ accept: '*/*', 'user-agent': 'WhatsApp/2.23.20.0 A' })),
    true,
  );
  assert.equal(
    wantsLandingPage(request({ 'user-agent': 'facebookexternalhit/1.1' })),
    true,
  );
});

test('the app, asking for JSON, keeps the API', () => {
  assert.equal(
    wantsLandingPage(request({ accept: 'application/json', 'user-agent': 'Dart/3.11 (dart:io)' })),
    false,
  );
});

test('a bare */* client keeps the API', () => {
  assert.equal(wantsLandingPage(request({ accept: '*/*', 'user-agent': 'curl/8' })), false);
});

test('writes are never rewritten', () => {
  assert.equal(wantsLandingPage(request({ accept: BROWSER }, 'POST')), false);
});

test('only a shop or salon address is negotiated, never an API literal', () => {
  assert.equal(landingAliasFor('/salons/salwn-lma'), '/l/salons/salwn-lma');
  assert.equal(landingAliasFor('/rentals/bayt-alfasatin'), '/l/rentals/bayt-alfasatin');
  assert.equal(landingAliasFor('/rentals/items'), null);
  assert.equal(landingAliasFor('/salons/categories'), null);
  assert.equal(landingAliasFor('/salons/mine'), null);
  assert.equal(landingAliasFor('/salons/abc/availability'), null);
  assert.equal(landingAliasFor('/product/abc'), null);
});
