import assert from 'node:assert/strict';
import test from 'node:test';
import {
  claimDeadline,
  firstName,
  isGiftToken,
  newGiftToken,
  samePhone,
  sweepAction,
} from './gift-claim';

/** «هدية برابط», as arithmetic. */

const DAY = 86_400_000;

test('a token is long, URL-safe and recognised', () => {
  const token = newGiftToken();
  assert.ok(isGiftToken(token));
  assert.ok(token.length >= 20);
  assert.notEqual(newGiftToken(), token);
  assert.equal(isGiftToken('../etc/passwd'), false);
  assert.equal(isGiftToken('short'), false);
});

test('the same phone written three ways is the same phone', () => {
  assert.ok(samePhone('+963912345678', '0912345678'));
  assert.ok(samePhone('0912 345 678', '+963-912-345-678'));
  assert.equal(samePhone('+963912345678', '+963912345679'), false);
  // Too short to prove anything.
  assert.equal(samePhone('12345', '12345'), false);
});

test('the claim window is seven days', () => {
  const from = new Date('2026-11-26T10:00:00Z');
  assert.equal(claimDeadline(from).getTime() - from.getTime(), 7 * DAY);
});

test('the sweep reminds two days before, once, and expires at the deadline', () => {
  const expiresAt = new Date('2026-12-03T10:00:00Z');
  const at = (days: number) => new Date(expiresAt.getTime() + days * DAY);
  const pending = { status: 'PENDING' as const, expiresAt, reminderSentAt: null };

  assert.equal(sweepAction(pending, at(-3)), null);
  assert.equal(sweepAction(pending, at(-2)), 'remind');
  assert.equal(sweepAction({ ...pending, reminderSentAt: at(-2) }, at(-1)), null);
  assert.equal(sweepAction(pending, at(0)), 'expire');
  assert.equal(sweepAction({ ...pending, status: 'CLAIMED' }, at(5)), null);
});

test('the recipient is greeted by her first name', () => {
  assert.equal(firstName('  ريم  الأحمد '), 'ريم');
  assert.equal(firstName(''), null);
});

test('the browser claim page escapes what people wrote and posts to itself', async () => {
  const { renderGiftClaimPage } = await import('../../links/landing-page');
  const html = renderGiftClaimPage({
    canonicalUrl: 'https://ohara.example/gift/abc',
    action: '/gift/abcdefghijklmnop',
    preview: {
      status: 'pending',
      recipient_first_name: 'لينا',
      from_name: '<script>alert(1)</script>',
      message: 'كل عام "وأنتِ" بخير',
      governorate: 'دمشق',
      expires_at: '2026-12-03T10:00:00Z',
      items: [{ title: 'عطر', image: null, variant: null, quantity: 2 }],
    },
    error: null,
    values: { city: '"><img src=x>' },
  });
  assert.ok(!html.includes('<script>alert'));
  assert.ok(!html.includes('"><img'));
  assert.ok(html.includes('method="post" action="/gift/abcdefghijklmnop"'));
  assert.ok(html.includes('× 2'));
  // A claimed gift shows no form.
  const done = renderGiftClaimPage({
    canonicalUrl: 'x',
    action: '/gift/x',
    preview: {
      status: 'claimed',
      recipient_first_name: null,
      from_name: null,
      message: null,
      governorate: 'حلب',
      expires_at: '',
      items: [],
    },
    error: null,
    values: {},
  });
  assert.ok(!done.includes('<form'));
});
