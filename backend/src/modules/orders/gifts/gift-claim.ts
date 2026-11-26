import { randomBytes } from 'node:crypto';

/**
 * «هدية برابط» — a gift sent without knowing the address, as arithmetic.
 *
 * The buyer picks the recipient's governorate (that is what prices the
 * delivery) and her phone number; the recipient opens a link and writes the
 * rest of the address herself. Pure functions only, so the rules the claim
 * page, the API and the expiry sweep follow are provably one set.
 */

/** How long the recipient has to write her address. */
export const GIFT_CLAIM_DAYS = 7;

/** The buyer is nudged this long before the link expires. */
export const GIFT_REMINDER_BEFORE_DAYS = 2;

/** What the order's address says until the recipient writes hers. */
export const GIFT_PENDING_ADDRESS = 'بانتظار عنوان المستلمة';

/** 128 random bits, URL-safe — the link is the only secret. */
export function newGiftToken(): string {
  return randomBytes(16).toString('base64url');
}

/** A token a client could have sent: shape only, never a database hit. */
export function isGiftToken(value: string): boolean {
  return /^[A-Za-z0-9_-]{16,64}$/.test(value);
}

export function claimDeadline(from: Date): Date {
  return new Date(from.getTime() + GIFT_CLAIM_DAYS * 86_400_000);
}

/**
 * The last digits are what proves she is the person the gift was meant for:
 * the link may be forwarded, the phone number in it may not be known to the
 * person forwarded to. Compared on the national number so +963 9xx and
 * 09xx are the same phone.
 */
export function samePhone(a: string, b: string): boolean {
  const national = (value: string) => {
    const digits = value.replace(/\D+/g, '');
    return digits.slice(-9);
  };
  const left = national(a);
  return left.length === 9 && left === national(b);
}

export type ClaimState = 'PENDING' | 'CLAIMED' | 'EXPIRED';

/** What the expiry sweep should do with one pending claim right now. */
export function sweepAction(
  claim: { status: ClaimState; expiresAt: Date; reminderSentAt: Date | null },
  now: Date,
): 'expire' | 'remind' | null {
  if (claim.status !== 'PENDING') return null;
  if (claim.expiresAt.getTime() <= now.getTime()) return 'expire';
  const remindFrom =
    claim.expiresAt.getTime() - GIFT_REMINDER_BEFORE_DAYS * 86_400_000;
  if (!claim.reminderSentAt && now.getTime() >= remindFrom) return 'remind';
  return null;
}

/** Shown to the recipient: the first name only, never the full name. */
export function firstName(name: string | null | undefined): string | null {
  const first = (name ?? '').trim().split(/\s+/)[0];
  return first ? first : null;
}
