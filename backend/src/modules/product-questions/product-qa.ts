/**
 * «أسئلة وأجوبة» on a product — the rules, as pure functions.
 *
 * Kept free of the database so the limits the client shows, the checks the
 * service runs and the tests agree.
 */

export const QUESTION_MIN = 5;
export const QUESTION_MAX = 300;
export const ANSWER_MIN = 2;
export const ANSWER_MAX = 600;
/** Questions one account may ask in a day — enough to shop, not to spam. */
export const QUESTIONS_PER_DAY = 10;

export type AnswerAuthor = 'SELLER' | 'BUYER';

/**
 * Who may answer: a boutique that lists the piece, or a woman who received it.
 * Anyone else's answer would be a guess presented as knowledge.
 */
export function answerAuthorFor(facts: {
  sellsIt: boolean;
  boughtIt: boolean;
}): AnswerAuthor | null {
  if (facts.sellsIt) return 'SELLER';
  if (facts.boughtIt) return 'BUYER';
  return null;
}

/**
 * A phone number, a WhatsApp or Telegram handle, or a link — what moves a
 * sale off the platform, where neither buyer nor seller is protected. Digits
 * are folded first, so Arabic-Indic numerals do not slip through.
 */
export function leaksContact(text: string): boolean {
  const folded = text.replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)));
  const digits = folded.replace(/[\s\-().+]/g, '');
  if (/\d{8,}/.test(digits)) return true;
  if (/(wa\.me|whatsapp|t\.me|telegram|واتس|واتساب|تلغرام|تيليغرام)/i.test(folded)) {
    return true;
  }
  return /https?:\/\/|www\./i.test(folded);
}

/** Trims and collapses whitespace; null when the length is out of bounds. */
export function cleanText(text: string, min: number, max: number): string | null {
  const value = text.trim().replace(/\s+/g, ' ');
  if (value.length < min || value.length > max) return null;
  return value;
}

/**
 * The order answers are shown in: the boutique first (she knows the piece),
 * then the most helpful, then the newest.
 */
export function rankAnswers<
  T extends { authorKind: AnswerAuthor; helpfulCount: number; createdAt: Date },
>(answers: readonly T[]): T[] {
  return [...answers].sort((a, b) => {
    if (a.authorKind !== b.authorKind) return a.authorKind === 'SELLER' ? -1 : 1;
    if (a.helpfulCount !== b.helpfulCount) return b.helpfulCount - a.helpfulCount;
    return b.createdAt.getTime() - a.createdAt.getTime();
  });
}
