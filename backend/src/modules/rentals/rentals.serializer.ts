import {
  Address,
  RentalBooking,
  RentalBookingStatus,
  RentalClosure,
  RentalItem,
  RentalItemMedia,
  RentalItemVariant,
  RentalReview,
  RentalShop,
  RentalShopMedia,
  User,
} from '@prisma/client';
import { Money } from '../../common/money';
import { serializePublicUser } from '../../common/serializers/user.serializer';
import { formatDate } from './rental-dates';

/**
 * The wire shapes for «تأجير الفساتين والأزياء». The platform's two rules hold
 * here as everywhere: snake_case keys, and money as `{ amount, currency }`.
 */

type MediaRow = Pick<RentalShopMedia, 'id' | 'url' | 'type' | 'blurHash' | 'sortOrder'>;

function serializeMedia(media: MediaRow) {
  return {
    id: media.id,
    url: media.url,
    type: media.type,
    blur_hash: media.blurHash,
    sort_order: media.sortOrder,
  };
}

const money = (amount: { toString(): string } | null | undefined, currency: RentalShop['currency']) =>
  amount === null || amount === undefined ? null : Money.of(amount.toString(), currency).toJSON();

export function serializeRentalShopCard(shop: RentalShop) {
  return {
    id: shop.id,
    slug: shop.slug,
    name: shop.name,
    tagline: shop.tagline,
    status: shop.status,
    governorate: shop.governorate,
    city: shop.city,
    district: shop.district,
    logo_url: shop.logoUrl,
    cover_url: shop.coverUrl,
    rating: shop.rating,
    reviews_count: shop.reviewsCount,
    items_count: shop.itemsCount,
    delivers: shop.delivers,
    offers_alterations: shop.offersAlterations,
    instant_booking: shop.instantBooking,
    is_featured: shop.isFeatured,
    /// The cheapest live piece, in SYP, so a card can say «من …» and the
    /// directory can sort by it.
    price_from_syp: shop.minPriceSyp ? Number(shop.minPriceSyp) : null,
  };
}

type ShopWithRelations = RentalShop & {
  owner?: User | null;
  media?: RentalShopMedia[];
  closures?: RentalClosure[];
  items?: ItemWithRelations[];
};

export function serializeRentalShop(shop: ShopWithRelations) {
  return {
    ...serializeRentalShopCard(shop),
    about: shop.about,
    address_line: shop.addressLine,
    landmark: shop.landmark,
    latitude: shop.latitude,
    longitude: shop.longitude,
    phone: shop.phone,
    whatsapp: shop.whatsapp,
    /// Who a chat about a rental opens with. The shop has no inbox of its own.
    owner: shop.owner ? serializePublicUser(shop.owner) : null,
    closed_weekdays: shop.closedWeekdays,
    opens_at: shop.opensAt,
    closes_at: shop.closesAt,
    lead_days: shop.leadDays,
    horizon_days: shop.horizonDays,
    min_rental_days: shop.minRentalDays,
    max_rental_days: shop.maxRentalDays,
    cleaning_buffer_days: shop.cleaningBufferDays,
    cancellation_hours: shop.cancellationHours,
    delivery_fee: money(shop.deliveryFee, shop.currency),
    rental_terms: shop.rentalTerms,
    currency: shop.currency,
    bookings_count: shop.bookingsCount,
    media: (shop.media ?? []).map(serializeMedia),
    closures: (shop.closures ?? []).map((closure) => ({
      date: formatDate(closure.date),
      reason: closure.reason,
    })),
    items: (shop.items ?? []).map((item) => serializeRentalItemCard(item)),
  };
}

export function serializeVariant(variant: RentalItemVariant) {
  return {
    id: variant.id,
    size: variant.size,
    quantity: variant.quantity,
    bust_cm: variant.bustCm,
    waist_cm: variant.waistCm,
    hips_cm: variant.hipsCm,
    length_cm: variant.lengthCm,
    is_active: variant.isActive,
    sort_order: variant.sortOrder,
  };
}

type ItemWithRelations = RentalItem & {
  media?: RentalItemMedia[];
  variants?: RentalItemVariant[];
  shop?: RentalShop | null;
};

/** A piece on a grid: one photograph, the price, the sizes. */
export function serializeRentalItemCard(item: ItemWithRelations) {
  const cover = item.media?.[0] ?? null;
  return {
    id: item.id,
    shop_id: item.shopId,
    title: item.title,
    category: item.category,
    color: item.color,
    designer: item.designer,
    cover_url: cover?.url ?? null,
    cover_blur_hash: cover?.blurHash ?? null,
    price: Money.of(item.price.toString(), item.currency).toJSON(),
    base_period_days: item.basePeriodDays,
    deposit: Money.of(item.deposit.toString(), item.currency).toJSON(),
    retail_value: money(item.retailValue, item.currency),
    rating: item.rating,
    reviews_count: item.reviewsCount,
    is_active: item.isActive,
    sizes: (item.variants ?? [])
      .filter((variant) => variant.isActive && variant.quantity > 0)
      .map((variant) => variant.size),
    shop: item.shop ? serializeRentalShopCard(item.shop) : null,
  };
}

export function serializeRentalItem(item: ItemWithRelations) {
  return {
    ...serializeRentalItemCard(item),
    description: item.description,
    material: item.material,
    includes: item.includes,
    extra_day_price: money(item.extraDayPrice, item.currency),
    late_fee_per_day: money(item.lateFeePerDay, item.currency),
    size_notes: item.sizeNotes,
    care_notes: item.careNotes,
    sort_order: item.sortOrder,
    bookings_count: item.bookingsCount,
    media: (item.media ?? []).map(serializeMedia),
    variants: (item.variants ?? []).map(serializeVariant),
  };
}

/** Statuses that still hold a unit of the piece. */
export const LIVE_RENTAL_STATUSES: RentalBookingStatus[] = [
  RentalBookingStatus.REQUESTED,
  RentalBookingStatus.CONFIRMED,
  RentalBookingStatus.PICKED_UP,
  RentalBookingStatus.RETURNED,
];

type BookingWithRelations = RentalBooking & {
  shop?: RentalShop | null;
  item?: (RentalItem & { media?: RentalItemMedia[] }) | null;
  customer?: User | null;
  address?: Address | null;
  review?: RentalReview | null;
};

/**
 * One rental. `today` is the shop's local date, passed in so the flags below
 * are computed against the same day the rules that enforce them use.
 */
export function serializeRentalBooking(booking: BookingWithRelations, today: Date) {
  const c = booking.currency;
  const startsInFuture = booking.startDate.getTime() > today.getTime();
  const overdue =
    booking.status === RentalBookingStatus.PICKED_UP &&
    booking.endDate.getTime() < today.getTime();
  const total = booking.rentalPrice.add(booking.deliveryFee);
  return {
    id: booking.id,
    reference: booking.reference,
    status: booking.status,
    shop_id: booking.shopId,
    shop: booking.shop ? serializeRentalShopCard(booking.shop) : null,
    /// Present on the shop's copy only: she knows who she is.
    customer: booking.customer ? serializePublicUser(booking.customer) : null,
    item_id: booking.itemId,
    variant_id: booking.variantId,
    item_title: booking.itemTitle,
    item_cover_url: booking.item?.media?.[0]?.url ?? null,
    size: booking.size,
    start_date: formatDate(booking.startDate),
    end_date: formatDate(booking.endDate),
    rental_days: booking.rentalDays,
    rental_price: Money.of(booking.rentalPrice.toString(), c).toJSON(),
    delivery_fee: Money.of(booking.deliveryFee.toString(), c).toJSON(),
    /// What she pays at the counter for the rental itself.
    total: Money.of(total.toString(), c).toJSON(),
    /// Held at pickup, returned at check-in less any deduction.
    deposit: Money.of(booking.deposit.toString(), c).toJSON(),
    late_fee_per_day: money(booking.lateFeePerDay, c),
    fulfilment: booking.fulfilment,
    address: booking.address
      ? {
          id: booking.address.id,
          label: booking.address.label,
          governorate: booking.address.governorate,
          city: booking.address.city,
          address_line: booking.address.addressLine,
          landmark: booking.address.landmark,
        }
      : null,
    customer_note: booking.customerNote,
    shop_note: booking.shopNote,
    confirmed_at: booking.confirmedAt?.toISOString() ?? null,
    picked_up_at: booking.pickedUpAt?.toISOString() ?? null,
    returned_at: booking.returnedAt?.toISOString() ?? null,
    completed_at: booking.completedAt?.toISOString() ?? null,
    cancelled_at: booking.cancelledAt?.toISOString() ?? null,
    cancelled_by: booking.cancelledBy,
    cancellation_reason: booking.cancellationReason,
    cancelled_late: booking.cancelledLate,
    late_days: booking.lateDays,
    late_fee: Money.of(booking.lateFee.toString(), c).toJSON(),
    deposit_deduction: Money.of(booking.depositDeduction.toString(), c).toJSON(),
    deposit_refund:
      booking.status === RentalBookingStatus.COMPLETED
        ? Money.of(booking.deposit.sub(booking.depositDeduction).toString(), c).toJSON()
        : null,
    deduction_reason: booking.deductionReason,
    rescheduled_at: booking.rescheduledAt?.toISOString() ?? null,
    reschedule_count: booking.rescheduleCount,
    is_overdue: overdue,
    /// The buttons, decided here so the screen and the rules cannot disagree.
    can_cancel:
      (booking.status === RentalBookingStatus.REQUESTED ||
        booking.status === RentalBookingStatus.CONFIRMED) &&
      booking.startDate.getTime() >= today.getTime(),
    can_reschedule:
      (booking.status === RentalBookingStatus.REQUESTED ||
        booking.status === RentalBookingStatus.CONFIRMED) &&
      startsInFuture,
    can_review: booking.status === RentalBookingStatus.COMPLETED && !booking.review,
    review: booking.review ? serializeRentalReview(booking.review) : null,
    created_at: booking.createdAt.toISOString(),
  };
}

export function serializeRentalReview(review: RentalReview & { user?: User | null }) {
  return {
    id: review.id,
    shop_id: review.shopId,
    item_id: review.itemId,
    booking_id: review.bookingId,
    rating: review.rating,
    fit: review.fit,
    body: review.body,
    /// Only a completed rental can be reviewed, so every review is verified.
    verified: true,
    user: review.user ? serializePublicUser(review.user) : null,
    shop_reply: review.shopReply,
    shop_replied_at: review.shopRepliedAt?.toISOString() ?? null,
    created_at: review.createdAt.toISOString(),
  };
}
