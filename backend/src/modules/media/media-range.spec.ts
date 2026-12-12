import { test } from 'node:test';
import assert from 'node:assert/strict';

import { parseRange } from './media.controller';

test('a voice note can be fetched in byte ranges, as players ask for it', () => {
  assert.equal(parseRange(undefined, 100), null);
  assert.equal(parseRange('items=0-1', 100), null);
  assert.deepEqual(parseRange('bytes=0-1', 100), [0, 1]);
  assert.deepEqual(parseRange('bytes=10-', 100), [10, 99]);
  assert.deepEqual(parseRange('bytes=90-500', 100), [90, 99]);
  assert.deepEqual(parseRange('bytes=-20', 100), [80, 99]);
  assert.equal(parseRange('bytes=100-', 100), 'unsatisfiable');
  assert.equal(parseRange('bytes=5-2', 100), 'unsatisfiable');
});
