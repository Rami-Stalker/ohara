import assert from 'node:assert/strict';
import test from 'node:test';
import {
  MAX_STICKERS_PER_STORY,
  buildStickers,
  percentages,
  readStickers,
  viewerSticker,
} from './story-stickers';

/** Story stickers, as data — no database. */

const NOW = new Date('2026-11-26T10:00:00Z');
let n = 0;
const ids = () => `s${(n += 1)}`;

test('a poll, a question and a countdown are built with ids and placement', () => {
  const stickers = buildStickers(
    [
      { kind: 'poll', question: ' أي لون أحلى؟ ', options: ['الأسود', 'الخمري'] },
      { kind: 'question', prompt: 'اسأليني عن المقاسات', x: 2, y: -1 },
      { kind: 'countdown', title: 'إطلاق المجموعة', ends_at: '2026-12-01T18:00:00Z' },
    ],
    NOW,
    ids,
  );
  assert.equal(stickers.length, 3);
  assert.equal(stickers[0].kind, 'poll');
  assert.equal((stickers[0] as { question: string }).question, 'أي لون أحلى؟');
  // Out-of-range placement is clamped onto the frame.
  assert.equal(stickers[1].x, 1);
  assert.equal(stickers[1].y, 0);
  assert.equal(
    (stickers[2] as { endsAt: string }).endsAt,
    '2026-12-01T18:00:00.000Z',
  );
  assert.ok(new Set(stickers.map((s) => s.id)).size === 3);
});

test('invalid stickers are refused whole', () => {
  const cases = [
    [{ kind: 'poll', question: 'q', options: ['one'] }],
    [{ kind: 'poll', question: 'q', options: ['a', 'a'] }],
    [{ kind: 'poll', question: '  ', options: ['a', 'b'] }],
    [{ kind: 'question', prompt: '' }],
    [{ kind: 'countdown', title: 't', ends_at: '2026-11-25T00:00:00Z' }],
    [{ kind: 'countdown', title: 't', ends_at: '2027-06-01T00:00:00Z' }],
    [{ kind: 'countdown', title: 't', ends_at: 'soon' }],
    Array.from({ length: MAX_STICKERS_PER_STORY + 1 }, () => ({
      kind: 'question',
      prompt: 'p',
    })),
  ] as const;
  for (const input of cases) {
    assert.throws(() => buildStickers(input as never, NOW, ids), JSON.stringify(input));
  }
});

test('stories written before stickers read as having none', () => {
  assert.deepEqual(readStickers({ frames: [] }), []);
  assert.deepEqual(readStickers(null), []);
  assert.deepEqual(readStickers({ stickers: [{ kind: 'poll' }, 'x'] }), []);
});

test('percentages add up to exactly 100', () => {
  assert.deepEqual(percentages([1, 1, 1]), [34, 33, 33]);
  assert.deepEqual(percentages([2, 1]), [67, 33]);
  assert.deepEqual(percentages([0, 0]), [0, 0]);
  for (const votes of [[3, 7, 11], [1, 2, 3, 4], [5, 0, 0]]) {
    assert.equal(percentages(votes).reduce((a, b) => a + b, 0), 100);
  }
});

test('a poll tally is hidden until she votes, and always shown to the author', () => {
  const [poll] = buildStickers(
    [{ kind: 'poll', question: 'q', options: ['a', 'b'] }],
    NOW,
    () => 'p1',
  );
  const responses = [
    { stickerId: 'p1', userId: 'u1', optionIndex: 0 },
    { stickerId: 'p1', userId: 'u2', optionIndex: 0 },
    { stickerId: 'p1', userId: 'u3', optionIndex: 1 },
  ];
  const stranger = viewerSticker(poll, responses, 'u9', false) as {
    results: number[] | null;
    my_vote: number | null;
  };
  assert.equal(stranger.results, null);
  assert.equal(stranger.my_vote, null);

  const voter = viewerSticker(poll, responses, 'u3', false) as {
    results: number[];
    my_vote: number;
    total_votes: number;
  };
  assert.deepEqual(voter.results, [67, 33]);
  assert.equal(voter.my_vote, 1);
  assert.equal(voter.total_votes, 3);

  const author = viewerSticker(poll, responses, 'author', true) as {
    results: number[];
  };
  assert.deepEqual(author.results, [67, 33]);
});

test('question answers and reminder counts are the author’s alone', () => {
  const [question, countdown] = buildStickers(
    [
      { kind: 'question', prompt: 'p' },
      { kind: 'countdown', title: 't', ends_at: '2026-12-01T00:00:00Z' },
    ],
    NOW,
    ids,
  );
  const responses = [
    { stickerId: question.id, userId: 'u1', optionIndex: null },
    { stickerId: countdown.id, userId: 'u2', optionIndex: null },
  ];
  const viewer = viewerSticker(question, responses, 'u1', false) as {
    answered: boolean;
    answers_count: number | null;
  };
  assert.equal(viewer.answered, true);
  assert.equal(viewer.answers_count, null);
  const author = viewerSticker(countdown, responses, 'a', true) as {
    reminders_count: number;
  };
  assert.equal(author.reminders_count, 1);
});
