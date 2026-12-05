/**
 * «ملخص المراجعات» — what the reviews say, computed without a model.
 *
 * Every number on the card comes from here: the average, the share of women
 * who said the size runs small, which aspects are praised and which are
 * complained about. A language model may later rewrite the sentence, but it
 * is handed these facts and may not add one (see `acceptPhrasing`).
 */

/** Below this there is nothing to summarise that the reviews do not say. */
export const MIN_REVIEWS_FOR_SUMMARY = 3;

export type FitVote = 'RUNS_SMALL' | 'TRUE_TO_SIZE' | 'RUNS_LARGE';

export interface ReviewInput {
  readonly rating: number;
  readonly text: string;
  readonly fit: FitVote | null;
}

export type AspectKey = 'quality' | 'size' | 'color' | 'delivery' | 'value' | 'comfort' | 'scent';

/** Words that say an aspect is being talked about. Arabic first, then English. */
const ASPECTS: Readonly<Record<AspectKey, readonly string[]>> = {
  quality: ['جودة', 'جوده', 'خامة', 'خامه', 'قماش', 'نوعية', 'نوعيه', 'صناعة', 'quality', 'fabric'],
  size: ['مقاس', 'قياس', 'المقاس', 'size'],
  color: ['لون', 'اللون', 'الالوان', 'الألوان', 'color', 'colour'],
  delivery: ['توصيل', 'التوصيل', 'شحن', 'وصل', 'وصلت', 'delivery', 'shipping'],
  value: ['سعر', 'السعر', 'يستاهل', 'بيستاهل', 'غالي', 'رخيص', 'price', 'worth'],
  comfort: ['مريح', 'مريحة', 'راحة', 'ناعم', 'ناعمة', 'comfortable'],
  scent: ['ريحة', 'رائحة', 'الريحة', 'ثبات', 'ثابت', 'scent', 'smell'],
};

const POSITIVE = [
  'حلو', 'حلوة', 'حلوه', 'رائع', 'رائعة', 'ممتاز', 'ممتازة', 'جميل', 'جميلة', 'روعة', 'روعه',
  'يجنن', 'بيجنن', 'بتجنن', 'مريح', 'ناعم', 'متل الصورة', 'مثل الصورة', 'أنصح', 'انصح',
  'يستاهل', 'بيستاهل', 'سريع', 'ثابت', 'great', 'love', 'perfect', 'excellent',
];
const NEGATIVE = [
  'سيء', 'سيئ', 'سيئة', 'رديء', 'رديئة', 'ما عجبني', 'ماعجبني', 'مو متل الصورة', 'مش متل الصورة',
  'مخيب', 'باهت', 'تأخر', 'تاخر', 'متأخر', 'غالي', 'خفيف', 'ضعيف', 'بيخزق', 'انقطع',
  'bad', 'poor', 'late', 'cheap quality',
];

export interface AspectTally {
  readonly key: AspectKey;
  readonly positive: number;
  readonly negative: number;
}

export interface ReviewDigest {
  readonly count: number;
  readonly average: number;
  /** Share (0–100) of fit votes, or null with too few votes to say. */
  readonly fit: { readonly small: number; readonly trueToSize: number; readonly large: number; readonly votes: number } | null;
  readonly praised: readonly AspectKey[];
  readonly criticised: readonly AspectKey[];
  readonly aspects: readonly AspectTally[];
}

/** Lowercased, diacritics and tatweel removed, alef/ya/ta-marbuta folded. */
export function normalise(text: string): string {
  return text
    .toLowerCase()
    .replace(/[ً-ْـ]/g, '')
    .replace(/[أإآ]/g, 'ا')
    .replace(/ى/g, 'ي');
}

const has = (text: string, words: readonly string[]) =>
  words.some((word) => text.includes(normalise(word)));

/**
 * The sentiment of one mention: the words in the clause that names the
 * aspect, and the star rating when the words are silent.
 */
function sentimentOf(clause: string, rating: number): 1 | -1 | 0 {
  const positive = has(clause, POSITIVE);
  const negative = has(clause, NEGATIVE);
  if (positive && !negative) return 1;
  if (negative && !positive) return -1;
  if (rating >= 4) return 1;
  if (rating <= 2) return -1;
  return 0;
}

export function digest(reviews: readonly ReviewInput[]): ReviewDigest {
  const count = reviews.length;
  const average = count
    ? Math.round((reviews.reduce((sum, row) => sum + row.rating, 0) / count) * 10) / 10
    : 0;

  const votes = reviews.filter((row) => row.fit !== null);
  const pct = (kind: FitVote) =>
    Math.round((votes.filter((row) => row.fit === kind).length / votes.length) * 100);
  const fit =
    votes.length >= MIN_REVIEWS_FOR_SUMMARY
      ? {
          small: pct('RUNS_SMALL'),
          trueToSize: pct('TRUE_TO_SIZE'),
          large: pct('RUNS_LARGE'),
          votes: votes.length,
        }
      : null;

  const tallies = new Map<AspectKey, { positive: number; negative: number }>();
  for (const review of reviews) {
    // «بس» and «لكن» ("but") turn the sentence: each side is its own clause.
    const clauses = normalise(review.text).split(/[.!؟?،,\n]+| بس | لكن | but /);
    for (const key of Object.keys(ASPECTS) as AspectKey[]) {
      const clause = clauses.find((part) => has(part, ASPECTS[key]));
      if (clause === undefined) continue;
      const sentiment = sentimentOf(clause, review.rating);
      const tally = tallies.get(key) ?? { positive: 0, negative: 0 };
      if (sentiment > 0) tally.positive += 1;
      if (sentiment < 0) tally.negative += 1;
      tallies.set(key, tally);
    }
  }
  const aspects = [...tallies.entries()]
    .map(([key, tally]) => ({ key, ...tally }))
    .sort((a, b) => b.positive + b.negative - (a.positive + a.negative));
  // An aspect is "praised" or "criticised" only when two or more women say so
  // and they mostly agree — one voice is an anecdote.
  const praised = aspects
    .filter((a) => a.positive >= 2 && a.positive >= a.negative * 2)
    .map((a) => a.key);
  const criticised = aspects
    .filter((a) => a.negative >= 2 && a.negative >= a.positive)
    .map((a) => a.key);

  return { count, average, fit, praised, criticised, aspects };
}

export const ASPECT_AR: Readonly<Record<AspectKey, string>> = {
  quality: 'الخامة والجودة',
  size: 'المقاس',
  color: 'اللون',
  delivery: 'التوصيل',
  value: 'السعر',
  comfort: 'الراحة',
  scent: 'الريحة وثباتها',
};

/** The rules-written summary, in the app's voice. */
export function templateSummary(d: ReviewDigest): string {
  const parts: string[] = [];
  if (d.average >= 4.3) parts.push(`معظم اللي اشتروها راضيين (${d.average} من 5).`);
  else if (d.average >= 3.5) parts.push(`الآراء إيجابية بشكل عام (${d.average} من 5).`);
  else parts.push(`الآراء متفاوتة (${d.average} من 5).`);

  if (d.fit) {
    if (d.fit.small >= 40) parts.push('المقاس صغير شوي — كتير بنات نصحوا بمقاس أكبر.');
    else if (d.fit.large >= 40) parts.push('المقاس كبير شوي — فكّري بمقاس أصغر.');
    else if (d.fit.trueToSize >= 60) parts.push('المقاس مضبوط حسب أغلب التقييمات.');
  }
  if (d.praised.length) {
    parts.push(`بيمدحوا ${d.praised.map((k) => ASPECT_AR[k]).join(' و')}.`);
  }
  if (d.criticised.length) {
    parts.push(`انتبهي: في ملاحظات على ${d.criticised.map((k) => ASPECT_AR[k]).join(' و')}.`);
  }
  return parts.join(' ');
}

/**
 * Whether a model-written summary may replace the template: Arabic, short,
 * and quoting no number the digest did not contain. A warm sentence with an
 * invented figure is worse than a plain one with the right figure.
 */
export function acceptPhrasing(text: string, d: ReviewDigest): boolean {
  const value = text.trim();
  if (value.length < 20 || value.length > 450) return false;
  if (!/[؀-ۿ]/.test(value)) return false;
  const allowed = new Set<string>(
    [
      d.count,
      d.average,
      5,
      ...(d.fit ? [d.fit.small, d.fit.trueToSize, d.fit.large, d.fit.votes] : []),
    ].map(String),
  );
  const folded = value.replace(/[٠-٩]/g, (digit) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(digit)));
  const numbers: string[] = folded.match(/\d+(?:[.,]\d+)?/g) ?? [];
  return numbers.every((n) => allowed.has(n.replace(',', '.')));
}
