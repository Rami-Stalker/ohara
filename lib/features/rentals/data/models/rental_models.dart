import 'package:ohara/core/shared/models/user_model.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';

/// Wire decoding for «تأجير الفساتين والأزياء».
///
/// Total, like the salon decoders: a missing field yields the empty value
/// rather than throwing, because a directory is a list and one malformed shop
/// should cost one card, not the page.

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

List<Map<String, dynamic>> _maps(Object? value) => value is List
    ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

int _int(Object? value) => switch (value) {
  final num n => n.toInt(),
  final String s => int.tryParse(s) ?? 0,
  _ => 0,
};

int? _intOrNull(Object? value) => value == null ? null : _int(value);

double _double(Object? value) => switch (value) {
  final num n => n.toDouble(),
  final String s => double.tryParse(s) ?? 0,
  _ => 0,
};

double? _doubleOrNull(Object? value) => value == null ? null : _double(value);

bool _bool(Object? value) => value == true || value == 'true';

String _string(Object? value) => value?.toString() ?? '';

String? _nonEmpty(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

DateTime _date(Object? value) =>
    (value is String ? DateTime.tryParse(value) : null) ??
    DateTime.fromMillisecondsSinceEpoch(0);

RentalMedia rentalMediaFromJson(Map<String, dynamic> json) => RentalMedia(
  id: _string(json['id']),
  url: _string(json['url']),
  blurHash: json['blur_hash'] as String?,
);

RentalVariant rentalVariantFromJson(Map<String, dynamic> json) => RentalVariant(
  id: _string(json['id']),
  size: _string(json['size']),
  quantity: _int(json['quantity']),
  bustCm: _intOrNull(json['bust_cm']),
  waistCm: _intOrNull(json['waist_cm']),
  hipsCm: _intOrNull(json['hips_cm']),
  lengthCm: _intOrNull(json['length_cm']),
  isActive: json['is_active'] == null ? true : _bool(json['is_active']),
);

RentalShop rentalShopFromJson(Map<String, dynamic> json) {
  final owner = json['owner'];
  return RentalShop(
    id: _string(json['id']),
    slug: _string(json['slug']),
    name: _string(json['name']),
    status: RentalShopStatus.fromWire(json['status'] as String?),
    governorate: _string(json['governorate']),
    city: _string(json['city']),
    tagline: _nonEmpty(json['tagline']),
    district: _nonEmpty(json['district']),
    logoUrl: _nonEmpty(json['logo_url']),
    coverUrl: _nonEmpty(json['cover_url']),
    rating: _double(json['rating']),
    reviewsCount: _int(json['reviews_count']),
    itemsCount: _int(json['items_count']),
    delivers: _bool(json['delivers']),
    offersAlterations: _bool(json['offers_alterations']),
    instantBooking: _bool(json['instant_booking']),
    isFeatured: _bool(json['is_featured']),
    priceFromSyp: json['price_from_syp'] as num?,
    about: _nonEmpty(json['about']),
    addressLine: _nonEmpty(json['address_line']),
    landmark: _nonEmpty(json['landmark']),
    latitude: _doubleOrNull(json['latitude']),
    longitude: _doubleOrNull(json['longitude']),
    phone: _nonEmpty(json['phone']),
    whatsapp: _nonEmpty(json['whatsapp']),
    owner: owner is Map && owner['id'] != null && owner['created_at'] != null
        ? UserModel.fromJson(Map<String, dynamic>.from(owner))
        : null,
    closedWeekdays: (json['closed_weekdays'] as List? ?? const [])
        .map(_int)
        .toList(growable: false),
    opensAt: _nonEmpty(json['opens_at']),
    closesAt: _nonEmpty(json['closes_at']),
    leadDays: json['lead_days'] == null ? 1 : _int(json['lead_days']),
    horizonDays: json['horizon_days'] == null
        ? 180
        : _int(json['horizon_days']),
    minRentalDays: json['min_rental_days'] == null
        ? 1
        : _int(json['min_rental_days']),
    maxRentalDays: json['max_rental_days'] == null
        ? 7
        : _int(json['max_rental_days']),
    cleaningBufferDays: json['cleaning_buffer_days'] == null
        ? 1
        : _int(json['cleaning_buffer_days']),
    cancellationHours: json['cancellation_hours'] == null
        ? 48
        : _int(json['cancellation_hours']),
    deliveryFee: Money.tryFromJson(json['delivery_fee']),
    rentalTerms: _nonEmpty(json['rental_terms']),
    currency: _nonEmpty(json['currency']) ?? 'SYP',
    bookingsCount: _int(json['bookings_count']),
    media: _maps(
      json['media'],
    ).map(rentalMediaFromJson).toList(growable: false),
    closures: _maps(json['closures'])
        .map(
          (c) => RentalClosure(
            date: _string(c['date']),
            reason: _nonEmpty(c['reason']),
          ),
        )
        .toList(growable: false),
    items: _maps(json['items']).map(rentalItemFromJson).toList(growable: false),
  );
}

RentalItem rentalItemFromJson(Map<String, dynamic> json) {
  final shop = json['shop'];
  final fit = _map(json['fit_summary']);
  return RentalItem(
    id: _string(json['id']),
    shopId: _string(json['shop_id']),
    title: _string(json['title']),
    category: RentalCategory.fromWire(json['category'] as String?),
    price: Money.fromJson(json['price']),
    deposit: Money.fromJson(json['deposit']),
    basePeriodDays: json['base_period_days'] == null
        ? 3
        : _int(json['base_period_days']),
    color: _nonEmpty(json['color']),
    designer: _nonEmpty(json['designer']),
    coverUrl: _nonEmpty(json['cover_url']),
    coverBlurHash: json['cover_blur_hash'] as String?,
    retailValue: Money.tryFromJson(json['retail_value']),
    rating: _double(json['rating']),
    reviewsCount: _int(json['reviews_count']),
    isActive: json['is_active'] == null ? true : _bool(json['is_active']),
    sizes: (json['sizes'] as List? ?? const [])
        .map(_string)
        .toList(growable: false),
    shop: shop is Map
        ? rentalShopFromJson(Map<String, dynamic>.from(shop))
        : null,
    description: _nonEmpty(json['description']),
    material: _nonEmpty(json['material']),
    includes: _nonEmpty(json['includes']),
    extraDayPrice: Money.tryFromJson(json['extra_day_price']),
    lateFeePerDay: Money.tryFromJson(json['late_fee_per_day']),
    sizeNotes: _nonEmpty(json['size_notes']),
    careNotes: _nonEmpty(json['care_notes']),
    bookingsCount: _int(json['bookings_count']),
    media: _maps(
      json['media'],
    ).map(rentalMediaFromJson).toList(growable: false),
    variants: _maps(
      json['variants'],
    ).map(rentalVariantFromJson).toList(growable: false),
    fitSummary: {for (final entry in fit.entries) entry.key: _int(entry.value)},
  );
}

RentalCalendar rentalCalendarFromJson(Map<String, dynamic> json) =>
    RentalCalendar(
      from: _string(json['from']),
      today: _string(json['today']),
      minRentalDays: json['min_rental_days'] == null
          ? 1
          : _int(json['min_rental_days']),
      maxRentalDays: json['max_rental_days'] == null
          ? 7
          : _int(json['max_rental_days']),
      cleaningBufferDays: json['cleaning_buffer_days'] == null
          ? 1
          : _int(json['cleaning_buffer_days']),
      basePeriodDays: json['base_period_days'] == null
          ? 3
          : _int(json['base_period_days']),
      hasExtraDays: json['has_extra_days'] == null
          ? true
          : _bool(json['has_extra_days']),
      days: _maps(json['days'])
          .map(
            (day) => RentalCalendarDay(
              date: _string(day['date']),
              open: _bool(day['open']),
              canStart: _bool(day['can_start']),
            ),
          )
          .toList(growable: false),
      variants: _maps(json['variants'])
          .map(
            (variant) => RentalCalendarVariant(
              id: _string(variant['id']),
              size: _string(variant['size']),
              quantity: _int(variant['quantity']),
              free: (variant['free'] as List? ?? const [])
                  .map(_int)
                  .toList(growable: false),
            ),
          )
          .toList(growable: false),
    );

RentalQuote rentalQuoteFromJson(Map<String, dynamic> json) => RentalQuote(
  available: _bool(json['available']),
  reason: _nonEmpty(json['reason']),
  message: _nonEmpty(json['message']),
  rentalDays: _intOrNull(json['rental_days']),
  rentalPrice: Money.tryFromJson(json['rental_price']),
  deliveryFee: Money.tryFromJson(json['delivery_fee']),
  total: Money.tryFromJson(json['total']),
  deposit: Money.tryFromJson(json['deposit']),
  lateFeePerDay: Money.tryFromJson(json['late_fee_per_day']),
  blockedUntil: _nonEmpty(json['blocked_until']),
  instant: _bool(json['instant']),
);

RentalReview rentalReviewFromJson(Map<String, dynamic> json) {
  final user = json['user'];
  return RentalReview(
    id: _string(json['id']),
    rating: _int(json['rating']),
    fit: _nonEmpty(json['fit']),
    body: _nonEmpty(json['body']),
    itemId: _nonEmpty(json['item_id']),
    user: user is Map && user['id'] != null && user['created_at'] != null
        ? UserModel.fromJson(Map<String, dynamic>.from(user))
        : null,
    shopReply: _nonEmpty(json['shop_reply']),
    createdAt: _date(json['created_at']),
  );
}

RentalBooking rentalBookingFromJson(Map<String, dynamic> json) {
  final shop = json['shop'];
  final customer = json['customer'];
  final review = json['review'];
  final address = _map(json['address']);
  return RentalBooking(
    id: _string(json['id']),
    reference: _string(json['reference']),
    status: RentalBookingStatus.fromWire(json['status'] as String?),
    shopId: _string(json['shop_id']),
    itemId: _string(json['item_id']),
    variantId: _string(json['variant_id']),
    itemTitle: _string(json['item_title']),
    size: _string(json['size']),
    startDate: _string(json['start_date']),
    endDate: _string(json['end_date']),
    rentalDays: _int(json['rental_days']),
    rentalPrice: Money.fromJson(json['rental_price']),
    deliveryFee: Money.fromJson(json['delivery_fee']),
    total: Money.fromJson(json['total']),
    deposit: Money.fromJson(json['deposit']),
    lateFee: Money.fromJson(json['late_fee']),
    depositDeduction: Money.fromJson(json['deposit_deduction']),
    fulfilment: RentalFulfilment.fromWire(json['fulfilment'] as String?),
    createdAt: _date(json['created_at']),
    shop: shop is Map
        ? rentalShopFromJson(Map<String, dynamic>.from(shop))
        : null,
    customer:
        customer is Map &&
            customer['id'] != null &&
            customer['created_at'] != null
        ? UserModel.fromJson(Map<String, dynamic>.from(customer))
        : null,
    itemCoverUrl: _nonEmpty(json['item_cover_url']),
    lateFeePerDay: Money.tryFromJson(json['late_fee_per_day']),
    depositRefund: Money.tryFromJson(json['deposit_refund']),
    addressLine: address.isEmpty
        ? null
        : [
            address['address_line'],
            address['city'],
          ].whereType<String>().where((s) => s.isNotEmpty).join('، '),
    customerNote: _nonEmpty(json['customer_note']),
    shopNote: _nonEmpty(json['shop_note']),
    cancellationReason: _nonEmpty(json['cancellation_reason']),
    cancelledLate: _bool(json['cancelled_late']),
    cancelledBy: _nonEmpty(json['cancelled_by']),
    deductionReason: _nonEmpty(json['deduction_reason']),
    lateDays: _int(json['late_days']),
    rescheduleCount: _int(json['reschedule_count']),
    isOverdue: _bool(json['is_overdue']),
    canCancel: _bool(json['can_cancel']),
    canReschedule: _bool(json['can_reschedule']),
    canReview: _bool(json['can_review']),
    review: review is Map
        ? rentalReviewFromJson(Map<String, dynamic>.from(review))
        : null,
  );
}

RentalShopSummary rentalShopSummaryFromJson(Map<String, dynamic> json) {
  final checklist = _map(json['checklist']);
  List<Money> money(Object? value) => (value as List? ?? const [])
      .map(Money.tryFromJson)
      .whereType<Money>()
      .toList(growable: false);
  return RentalShopSummary(
    status: RentalShopStatus.fromWire(json['status'] as String?),
    rating: _double(json['rating']),
    reviewsCount: _int(json['reviews_count']),
    itemsCount: _int(json['items_count']),
    requestsWaiting: _int(json['requests_waiting']),
    pickupsToday: _int(json['pickups_today']),
    returnsToday: _int(json['returns_today']),
    overdue: _int(json['overdue']),
    outNow: _int(json['out_now']),
    awaitingCheck: _int(json['awaiting_check']),
    pickupsThisWeek: _int(json['pickups_this_week']),
    completedThisMonth: _int(json['completed_this_month']),
    earnedThisMonth: money(json['earned_this_month']),
    depositsHeld: money(json['deposits_held']),
    unansweredReviews: _int(json['unanswered_reviews']),
    hasItems: _bool(checklist['has_items']),
    hasPhoto: _bool(checklist['has_photo']),
    hasTerms: _bool(checklist['has_terms']),
  );
}
