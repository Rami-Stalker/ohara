import assert from 'node:assert/strict';
import test from 'node:test';
import { SizeChart } from '@prisma/client';

import { serializeSizeChart } from './categories.service';

/**
 * «دليل المقاسات». JSONB hands a row's keys back in its own order, so the
 * cells must be put back under the headings they were written for — a bust
 * measurement under «الخصر» is worse than no chart.
 */
const chart = (rows: unknown[], columns: unknown[]): SizeChart => ({
  id: 'c-1',
  slug: 'women-clothing',
  nameAr: 'مقاسات الملابس النسائية',
  nameEn: 'Women clothing sizes',
  columns: columns as never,
  rows: rows as never,
});

test('cells follow the headings, whatever order the keys come back in', () => {
  const out = serializeSizeChart(
    chart(
      // As Postgres returns it: sorted by key length, then bytes.
      [{ bust: '84-88', hips: '90-94', label: 'S', waist: '66-70' }],
      ['المقاس', 'الصدر', 'الخصر', 'الأرداف'],
    ),
  );
  assert.deepEqual(out?.cells, [['S', '84-88', '66-70', '90-94']]);
  assert.deepEqual(out?.columns, ['المقاس', 'الصدر', 'الخصر', 'الأرداف']);
});

test('a shoe chart keeps its size before its length', () => {
  const out = serializeSizeChart(
    chart([{ length: '23.0', label: '36' }], ['EU', 'طول القدم (سم)']),
  );
  assert.deepEqual(out?.cells, [['36', '23.0']]);
});

test('no chart, nothing to draw; junk rows are skipped', () => {
  assert.equal(serializeSizeChart(null), null);
  const out = serializeSizeChart(chart(['junk', null, { label: 'M' }], ['المقاس']));
  assert.deepEqual(out?.cells, [['M']]);
});
