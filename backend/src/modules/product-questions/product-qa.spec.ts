import assert from 'node:assert/strict';
import test from 'node:test';
import { answerAuthorFor, cleanText, leaksContact, rankAnswers } from './product-qa';

/** «أسئلة وأجوبة», as rules. */

test('only the boutique or a buyer may answer, the boutique first', () => {
  assert.equal(answerAuthorFor({ sellsIt: true, boughtIt: true }), 'SELLER');
  assert.equal(answerAuthorFor({ sellsIt: false, boughtIt: true }), 'BUYER');
  assert.equal(answerAuthorFor({ sellsIt: false, boughtIt: false }), null);
});

test('contact details that move a sale off the platform are caught', () => {
  for (const text of [
    'كلميني على 0933 123 456',
    'رقمي ٠٩٣٣١٢٣٤٥٦',
    'ابعتيلي واتس',
    'https://wa.me/963933',
    'تفضلي www.shop.com',
  ]) {
    assert.ok(leaksContact(text), text);
  }
  for (const text of ['المقاس 38 مناسب لطول 165', 'القماش قطن 100%']) {
    assert.equal(leaksContact(text), false, text);
  }
});

test('text is trimmed and bounded', () => {
  assert.equal(cleanText('  هل   القماش شفاف؟ ', 5, 300), 'هل القماش شفاف؟');
  assert.equal(cleanText('هل', 5, 300), null);
});

test('answers: the boutique, then the most helpful, then the newest', () => {
  const at = (day: number) => new Date(2026, 10, day);
  const ranked = rankAnswers([
    { id: 'b-old', authorKind: 'BUYER' as const, helpfulCount: 1, createdAt: at(1) },
    { id: 'b-top', authorKind: 'BUYER' as const, helpfulCount: 5, createdAt: at(2) },
    { id: 's', authorKind: 'SELLER' as const, helpfulCount: 0, createdAt: at(3) },
    { id: 'b-new', authorKind: 'BUYER' as const, helpfulCount: 1, createdAt: at(4) },
  ]);
  assert.deepEqual(ranked.map((a) => a.id), ['s', 'b-top', 'b-new', 'b-old']);
});
