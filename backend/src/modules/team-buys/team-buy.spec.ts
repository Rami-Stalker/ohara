import assert from 'node:assert/strict';
import test from 'node:test';
import { discountPercent, isTeamCode, joinOutcome, newTeamCode, validTerms } from './team-buy';

/** «اشتري مع صديقاتك», as arithmetic. */

const now = new Date('2026-11-26T10:00:00Z');
const later = new Date('2026-11-27T10:00:00Z');

test('a team price must be a real saving on a real team size', () => {
  assert.equal(validTerms(100_000, { teamPrice: 80_000, teamSize: 3 }), null);
  assert.match(validTerms(100_000, { teamPrice: 98_000, teamSize: 3 })!, /5%/);
  assert.match(validTerms(100_000, { teamPrice: 80_000, teamSize: 9 })!, /2 لـ 5/);
  assert.ok(validTerms(100_000, { teamPrice: 0, teamSize: 2 }));
  assert.equal(discountPercent(100_000, 75_000), 25);
  assert.equal(discountPercent(100_000, 120_000), 0);
});

test('joining: the last seat completes, then the team is full', () => {
  const base = { status: 'OPEN' as const, expiresAt: later, size: 3, alreadyMember: false };
  assert.equal(joinOutcome({ ...base, members: 1 }, now), 'joined');
  assert.equal(joinOutcome({ ...base, members: 2 }, now), 'completes');
  assert.equal(joinOutcome({ ...base, members: 3 }, now), 'full');
  assert.equal(joinOutcome({ ...base, status: 'COMPLETE', members: 3 }, now), 'full');
  assert.equal(joinOutcome({ ...base, members: 1, alreadyMember: true }, now), 'already');
  assert.equal(joinOutcome({ ...base, members: 1, expiresAt: now }, now), 'expired');
});

test('a share code is short and URL-safe', () => {
  const code = newTeamCode();
  assert.ok(isTeamCode(code));
  assert.equal(isTeamCode('../x'), false);
});
