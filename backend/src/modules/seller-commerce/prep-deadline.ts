import { SellerOrderStatus } from '@prisma/client';

/** Statuses in which the parcel is still hers to prepare. */
export const PREPARING_STATUSES: readonly SellerOrderStatus[] = [
  SellerOrderStatus.NEW,
  SellerOrderStatus.AWAITING_SELLER_CONFIRMATION,
  SellerOrderStatus.PREPARING,
];

/** How close a deadline is before it is called «due soon». */
export const DUE_SOON_MS = 12 * 60 * 60_000;

export type PrepState = 'late' | 'due_soon' | 'on_time';

/**
 * When a parcel has to be ready by: the moment she took it on — or, before
 * she has, the moment it arrived — plus the longest preparation time among
 * its pieces. Each listing promises its own `handlingDays` on the product
 * page, so the slowest piece in the parcel is the promise the customer holds.
 */
export function prepareBy(parcel: {
  createdAt: Date;
  confirmedAt: Date | null;
  items: ReadonlyArray<{ offer: { handlingDays: number } | null }>;
}): Date {
  const days = Math.max(
    1,
    ...parcel.items.map((item) => item.offer?.handlingDays ?? 1),
  );
  const from = parcel.confirmedAt ?? parcel.createdAt;
  return new Date(from.getTime() + days * 24 * 60 * 60_000);
}

/** Null once the parcel has left her hands, or ended. */
export function prepStateOf(
  parcel: { status: SellerOrderStatus },
  deadline: Date,
  now = new Date(),
): PrepState | null {
  if (!PREPARING_STATUSES.includes(parcel.status)) return null;
  const left = deadline.getTime() - now.getTime();
  if (left < 0) return 'late';
  if (left <= DUE_SOON_MS) return 'due_soon';
  return 'on_time';
}
