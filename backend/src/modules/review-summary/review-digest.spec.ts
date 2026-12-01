import assert from 'node:assert/strict';
import test from 'node:test';
import { acceptPhrasing, digest, normalise, templateSummary } from './review-digest';

/** «ملخص المراجعات», computed without a model. */

const r = (rating: number, text: string, fit: 'RUNS_SMALL' | 'TRUE_TO_SIZE' | 'RUNS_LARGE' | null = null) => ({
  rating,
  text,
  fit,
});

test('the size verdict comes from fit votes, not from guessing', () => {
  const d = digest([
    r(5, 'حلو كتير', 'RUNS_SMALL'),
    r(4, 'جميل', 'RUNS_SMALL'),
    r(4, 'ممتاز', 'TRUE_TO_SIZE'),
    r(5, 'روعة', 'RUNS_SMALL'),
  ]);
  assert.equal(d.fit?.small, 75);
  assert.match(templateSummary(d), /المقاس صغير شوي/);
});

test('aspects need two agreeing voices to be praised or criticised', () => {
  const d = digest([
    r(5, 'الخامة ممتازة واللون حلو'),
    r(4, 'القماش ناعم ورائع'),
    r(2, 'التوصيل تأخر كتير'),
    r(3, 'التوصيل متأخر بس القطعة حلوة'),
    r(5, 'اللون مثل الصورة'),
  ]);
  assert.ok(d.praised.includes('quality'));
  assert.ok(d.praised.includes('color'));
  assert.ok(d.criticised.includes('delivery'));
  const text = templateSummary(d);
  assert.match(text, /بيمدحوا/);
  assert.match(text, /التوصيل/);
});

test('normalisation folds diacritics and alef forms', () => {
  assert.equal(normalise('أَنصح'), 'انصح');
});

test('a phrasing that invents a number is refused', () => {
  const d = digest([r(5, 'حلو'), r(4, 'حلو'), r(5, 'حلو')]);
  assert.equal(d.average, 4.7);
  assert.equal(acceptPhrasing('أغلب المشتريات راضيات بتقييم 4.7 من 5 والخامة ممتازة.', d), true);
  assert.equal(acceptPhrasing('أغلب المشتريات راضيات و 90% بينصحوا فيها.', d), false);
  assert.equal(acceptPhrasing('Customers love it overall, great quality.', d), false);
});
