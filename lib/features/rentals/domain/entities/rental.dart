import 'package:equatable/equatable.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/core/shared/value_objects/money.dart';

/// «تأجير الفساتين والأزياء» — what the app knows about rental shops, their
/// pieces, and the rentals made from them.
///
/// The server decides every rule — what is free, what it costs, which buttons
/// a rental offers — and these types only carry its answers. Dates are local
/// calendar dates as `YYYY-MM-DD` strings, exactly as the API sends them:
/// a rental is "Thursday to Saturday", not two instants, and parsing them into
/// `DateTime`s is how a time zone sneaks in and moves a wedding by a day.

enum RentalShopStatus {
  draft,
  active,
  suspended;

  static RentalShopStatus fromWire(String? value) =>
      switch (value?.toUpperCase()) {
        'ACTIVE' => RentalShopStatus.active,
        'SUSPENDED' => RentalShopStatus.suspended,
        _ => RentalShopStatus.draft,
      };

  bool get isLive => this == RentalShopStatus.active;
}

/// The directory's vocabulary, in the order the filter draws it.
enum RentalCategory {
  weddingDress('WEDDING_DRESS'),
  eveningDress('EVENING_DRESS'),
  engagementDress('ENGAGEMENT_DRESS'),
  traditional('TRADITIONAL'),
  abaya('ABAYA'),
  kids('KIDS'),
  accessories('ACCESSORIES'),
  jewelry('JEWELRY'),
  bags('BAGS'),
  shoes('SHOES'),
  other('OTHER');

  const RentalCategory(this.wire);
  final String wire;

  static RentalCategory fromWire(String? value) =>
      RentalCategory.values.firstWhere(
        (c) => c.wire == value?.toUpperCase(),
        orElse: () => RentalCategory.other,
      );
}

enum RentalFulfilment {
  pickup('PICKUP'),
  delivery('DELIVERY');

  const RentalFulfilment(this.wire);
  final String wire;

  static RentalFulfilment fromWire(String? value) =>
      value?.toUpperCase() == 'DELIVERY'
      ? RentalFulfilment.delivery
      : RentalFulfilment.pickup;
}

enum RentalBookingStatus {
  requested,
  confirmed,
  pickedUp,
  returned,
  completed,
  cancelled,
  declined,
  noShow;

  static RentalBookingStatus fromWire(String? value) =>
      switch (value?.toUpperCase()) {
        'CONFIRMED' => RentalBookingStatus.confirmed,
        'PICKED_UP' => RentalBookingStatus.pickedUp,
        'RETURNED' => RentalBookingStatus.returned,
        'COMPLETED' => RentalBookingStatus.completed,
        'CANCELLED' => RentalBookingStatus.cancelled,
        'DECLINED' => RentalBookingStatus.declined,
        'NO_SHOW' => RentalBookingStatus.noShow,
        _ => RentalBookingStatus.requested,
      };

  /// Still holding a unit of the piece.
  bool get isLive =>
      this == RentalBookingStatus.requested ||
      this == RentalBookingStatus.confirmed ||
      this == RentalBookingStatus.pickedUp ||
      this == RentalBookingStatus.returned;

  bool get isClosed => !isLive;
}

class RentalMedia extends Equatable {
  const RentalMedia({required this.id, required this.url, this.blurHash});

  final String id;
  final String url;
  final String? blurHash;

  @override
  List<Object?> get props => [id, url, blurHash];
}

class RentalShop extends Equatable {
  const RentalShop({
    required this.id,
    required this.slug,
    required this.name,
    required this.status,
    required this.governorate,
    required this.city,
    this.tagline,
    this.district,
    this.logoUrl,
    this.coverUrl,
    this.rating = 0,
    this.reviewsCount = 0,
    this.itemsCount = 0,
    this.delivers = false,
    this.offersAlterations = false,
    this.instantBooking = false,
    this.isFeatured = false,
    this.priceFromSyp,
    this.about,
    this.addressLine,
    this.landmark,
    this.latitude,
    this.longitude,
    this.phone,
    this.whatsapp,
    this.owner,
    this.closedWeekdays = const [],
    this.opensAt,
    this.closesAt,
    this.leadDays = 1,
    this.horizonDays = 180,
    this.minRentalDays = 1,
    this.maxRentalDays = 7,
    this.cleaningBufferDays = 1,
    this.cancellationHours = 48,
    this.deliveryFee,
    this.rentalTerms,
    this.currency = 'SYP',
    this.bookingsCount = 0,
    this.media = const [],
    this.closures = const [],
    this.items = const [],
  });

  final String id;
  final String slug;
  final String name;
  final RentalShopStatus status;
  final String governorate;
  final String city;
  final String? tagline;
  final String? district;
  final String? logoUrl;
  final String? coverUrl;
  final double rating;
  final int reviewsCount;
  final int itemsCount;
  final bool delivers;
  final bool offersAlterations;
  final bool instantBooking;
  final bool isFeatured;
  final num? priceFromSyp;

  // The page's half — absent on a directory card.
  final String? about;
  final String? addressLine;
  final String? landmark;
  final double? latitude;
  final double? longitude;
  final String? phone;
  final String? whatsapp;

  /// Who a chat about a rental opens with.
  final User? owner;
  final List<int> closedWeekdays;
  final String? opensAt;
  final String? closesAt;
  final int leadDays;
  final int horizonDays;
  final int minRentalDays;
  final int maxRentalDays;
  final int cleaningBufferDays;
  final int cancellationHours;
  final Money? deliveryFee;
  final String? rentalTerms;
  final String currency;
  final int bookingsCount;
  final List<RentalMedia> media;
  final List<RentalClosure> closures;
  final List<RentalItem> items;

  String get area => [
    district,
    city,
  ].whereType<String>().where((s) => s.isNotEmpty).join('، ');

  @override
  List<Object?> get props => [
    id,
    slug,
    name,
    status,
    rating,
    reviewsCount,
    itemsCount,
  ];
}

class RentalClosure extends Equatable {
  const RentalClosure({required this.date, this.reason});

  final String date;
  final String? reason;

  @override
  List<Object?> get props => [date, reason];
}

/// One size of a piece and how many of it the shop owns.
class RentalVariant extends Equatable {
  const RentalVariant({
    required this.id,
    required this.size,
    required this.quantity,
    this.bustCm,
    this.waistCm,
    this.hipsCm,
    this.lengthCm,
    this.isActive = true,
  });

  final String id;
  final String size;
  final int quantity;
  final int? bustCm;
  final int? waistCm;
  final int? hipsCm;
  final int? lengthCm;
  final bool isActive;

  bool get hasMeasurements =>
      bustCm != null || waistCm != null || hipsCm != null || lengthCm != null;

  @override
  List<Object?> get props => [
    id,
    size,
    quantity,
    isActive,
    bustCm,
    waistCm,
    hipsCm,
    lengthCm,
  ];
}

class RentalItem extends Equatable {
  const RentalItem({
    required this.id,
    required this.shopId,
    required this.title,
    required this.category,
    required this.price,
    required this.deposit,
    this.basePeriodDays = 3,
    this.color,
    this.designer,
    this.coverUrl,
    this.coverBlurHash,
    this.retailValue,
    this.rating = 0,
    this.reviewsCount = 0,
    this.isActive = true,
    this.sizes = const [],
    this.shop,
    this.description,
    this.material,
    this.includes,
    this.extraDayPrice,
    this.lateFeePerDay,
    this.sizeNotes,
    this.careNotes,
    this.bookingsCount = 0,
    this.media = const [],
    this.variants = const [],
    this.fitSummary = const {},
  });

  final String id;
  final String shopId;
  final String title;
  final RentalCategory category;
  final Money price;
  final Money deposit;
  final int basePeriodDays;
  final String? color;
  final String? designer;
  final String? coverUrl;
  final String? coverBlurHash;
  final Money? retailValue;
  final double rating;
  final int reviewsCount;
  final bool isActive;

  /// The sizes a shopper can rent, for a card. The page has [variants].
  final List<String> sizes;
  final RentalShop? shop;

  final String? description;
  final String? material;
  final String? includes;
  final Money? extraDayPrice;
  final Money? lateFeePerDay;
  final String? sizeNotes;
  final String? careNotes;
  final int bookingsCount;
  final List<RentalMedia> media;
  final List<RentalVariant> variants;

  /// How the size ran for the women who wore it: `small`, `true`, `large`.
  final Map<String, int> fitSummary;

  List<RentalVariant> get rentableVariants => variants
      .where((variant) => variant.isActive && variant.quantity > 0)
      .toList(growable: false);

  @override
  List<Object?> get props => [id, title, price, isActive, variants, media];
}

/// The piece's calendar: per day whether a pickup may start, per size how many
/// units are free.
class RentalCalendar extends Equatable {
  const RentalCalendar({
    required this.from,
    required this.today,
    required this.days,
    required this.variants,
    this.minRentalDays = 1,
    this.maxRentalDays = 7,
    this.cleaningBufferDays = 1,
    this.basePeriodDays = 3,
    this.hasExtraDays = true,
  });

  final String from;
  final String today;
  final List<RentalCalendarDay> days;
  final List<RentalCalendarVariant> variants;
  final int minRentalDays;
  final int maxRentalDays;
  final int cleaningBufferDays;
  final int basePeriodDays;
  final bool hasExtraDays;

  /// The longest a rental of this piece may run, from the shop's limit and the
  /// piece's own cap when it has no extra-day price.
  int get longestRental => hasExtraDays
      ? maxRentalDays
      : (basePeriodDays < maxRentalDays ? basePeriodDays : maxRentalDays);

  int indexOf(String date) => days.indexWhere((day) => day.date == date);

  /// Whether one unit of [variantId] is free for every day of the held range
  /// `[start, end + cleaning]`, as far as this calendar can see.
  bool isFree(String variantId, String start, String end) {
    final variant = variants.where((v) => v.id == variantId).firstOrNull;
    if (variant == null) return false;
    final from = indexOf(start);
    final to = indexOf(end);
    if (from < 0 || to < 0 || to < from) return false;
    final last = (to + cleaningBufferDays).clamp(0, variant.free.length - 1);
    for (var i = from; i <= last; i += 1) {
      if (variant.free[i] < 1) return false;
    }
    return true;
  }

  @override
  List<Object?> get props => [from, days, variants];
}

class RentalCalendarDay extends Equatable {
  const RentalCalendarDay({
    required this.date,
    required this.open,
    required this.canStart,
  });

  final String date;
  final bool open;
  final bool canStart;

  @override
  List<Object?> get props => [date, open, canStart];
}

class RentalCalendarVariant extends Equatable {
  const RentalCalendarVariant({
    required this.id,
    required this.size,
    required this.quantity,
    required this.free,
  });

  final String id;
  final String size;
  final int quantity;
  final List<int> free;

  @override
  List<Object?> get props => [id, size, quantity, free];
}

/// What a range would cost, and whether it can be had. Asked, never computed.
class RentalQuote extends Equatable {
  const RentalQuote({
    required this.available,
    this.reason,
    this.message,
    this.rentalDays,
    this.rentalPrice,
    this.deliveryFee,
    this.total,
    this.deposit,
    this.lateFeePerDay,
    this.blockedUntil,
    this.instant = false,
  });

  final bool available;
  final String? reason;
  final String? message;
  final int? rentalDays;
  final Money? rentalPrice;
  final Money? deliveryFee;
  final Money? total;
  final Money? deposit;
  final Money? lateFeePerDay;
  final String? blockedUntil;
  final bool instant;

  @override
  List<Object?> get props => [available, reason, rentalDays, total];
}

class RentalBooking extends Equatable {
  const RentalBooking({
    required this.id,
    required this.reference,
    required this.status,
    required this.shopId,
    required this.itemId,
    required this.variantId,
    required this.itemTitle,
    required this.size,
    required this.startDate,
    required this.endDate,
    required this.rentalDays,
    required this.rentalPrice,
    required this.deliveryFee,
    required this.total,
    required this.deposit,
    required this.lateFee,
    required this.depositDeduction,
    required this.fulfilment,
    required this.createdAt,
    this.shop,
    this.customer,
    this.itemCoverUrl,
    this.lateFeePerDay,
    this.depositRefund,
    this.addressLine,
    this.customerNote,
    this.shopNote,
    this.cancellationReason,
    this.cancelledLate = false,
    this.cancelledBy,
    this.deductionReason,
    this.lateDays = 0,
    this.rescheduleCount = 0,
    this.isOverdue = false,
    this.canCancel = false,
    this.canReschedule = false,
    this.canReview = false,
    this.review,
  });

  final String id;
  final String reference;
  final RentalBookingStatus status;
  final String shopId;
  final String itemId;
  final String variantId;
  final String itemTitle;
  final String size;
  final String startDate;
  final String endDate;
  final int rentalDays;
  final Money rentalPrice;
  final Money deliveryFee;
  final Money total;
  final Money deposit;
  final Money lateFee;
  final Money depositDeduction;
  final RentalFulfilment fulfilment;
  final DateTime createdAt;
  final RentalShop? shop;

  /// Present only on the shop's copy.
  final User? customer;
  final String? itemCoverUrl;
  final Money? lateFeePerDay;
  final Money? depositRefund;
  final String? addressLine;
  final String? customerNote;
  final String? shopNote;
  final String? cancellationReason;
  final bool cancelledLate;
  final String? cancelledBy;
  final String? deductionReason;
  final int lateDays;
  final int rescheduleCount;
  final bool isOverdue;
  final bool canCancel;
  final bool canReschedule;
  final bool canReview;
  final RentalReview? review;

  @override
  List<Object?> get props => [
    id,
    status,
    startDate,
    endDate,
    canCancel,
    canReschedule,
    canReview,
  ];
}

class RentalReview extends Equatable {
  const RentalReview({
    required this.id,
    required this.rating,
    required this.createdAt,
    this.fit,
    this.body,
    this.user,
    this.shopReply,
    this.itemId,
  });

  final String id;
  final int rating;
  final String? fit;
  final String? body;
  final User? user;
  final String? shopReply;
  final String? itemId;
  final DateTime createdAt;

  @override
  List<Object?> get props => [id, rating, fit, body, shopReply];
}

/// The workspace's first screen, as the server summarised it.
class RentalShopSummary extends Equatable {
  const RentalShopSummary({
    required this.status,
    this.rating = 0,
    this.reviewsCount = 0,
    this.itemsCount = 0,
    this.requestsWaiting = 0,
    this.pickupsToday = 0,
    this.returnsToday = 0,
    this.overdue = 0,
    this.outNow = 0,
    this.awaitingCheck = 0,
    this.pickupsThisWeek = 0,
    this.completedThisMonth = 0,
    this.earnedThisMonth = const [],
    this.depositsHeld = const [],
    this.unansweredReviews = 0,
    this.hasItems = false,
    this.hasPhoto = false,
    this.hasTerms = false,
  });

  final RentalShopStatus status;
  final double rating;
  final int reviewsCount;
  final int itemsCount;
  final int requestsWaiting;
  final int pickupsToday;
  final int returnsToday;
  final int overdue;
  final int outNow;
  final int awaitingCheck;
  final int pickupsThisWeek;
  final int completedThisMonth;
  final List<Money> earnedThisMonth;
  final List<Money> depositsHeld;
  final int unansweredReviews;
  final bool hasItems;
  final bool hasPhoto;
  final bool hasTerms;

  /// What the shop has to act on now.
  int get needsAttention =>
      requestsWaiting + pickupsToday + returnsToday + overdue + awaitingCheck;

  @override
  List<Object?> get props => [
    status,
    requestsWaiting,
    pickupsToday,
    returnsToday,
    overdue,
    outNow,
  ];
}

/// Directory filters. Every field narrows; the empty filter is every shop.
class RentalFilters extends Equatable {
  const RentalFilters({
    this.query,
    this.category,
    this.size,
    this.governorate,
    this.city,
    this.startDate,
    this.endDate,
    this.maxPrice,
    this.sort,
  });

  final String? query;
  final RentalCategory? category;
  final String? size;
  final String? governorate;
  final String? city;
  final String? startDate;
  final String? endDate;
  final num? maxPrice;
  final String? sort;

  bool get isEmpty =>
      (query?.isEmpty ?? true) &&
      category == null &&
      (size?.isEmpty ?? true) &&
      city == null &&
      startDate == null &&
      maxPrice == null &&
      sort == null;

  /// The fields `GET /rentals/items` takes. The API refuses any it does not
  /// know, so the two queries are built separately rather than sharing one.
  Map<String, dynamic> toItemQuery() => {
    if (query != null && query!.trim().isNotEmpty) 'q': query!.trim(),
    if (category != null) 'category': category!.wire,
    if (size != null && size!.trim().isNotEmpty) 'size': size!.trim(),
    'governorate': ?governorate,
    'city': ?city,
    if (startDate != null && endDate != null) ...{
      'start_date': startDate,
      'end_date': endDate,
    },
    'max_price': ?maxPrice,
    if (sort != null && _itemSorts.contains(sort)) 'sort': sort,
  };

  /// The fields `GET /rentals` (the shops) takes.
  Map<String, dynamic> toShopQuery() => {
    if (query != null && query!.trim().isNotEmpty) 'q': query!.trim(),
    if (category != null) 'category': category!.wire,
    'governorate': ?governorate,
    'city': ?city,
    if (sort != null && _shopSorts.contains(sort)) 'sort': sort,
  };

  static const _itemSorts = {
    'popular',
    'newest',
    'price_asc',
    'price_desc',
    'rating',
  };
  static const _shopSorts = {
    'rating',
    'reviews',
    'newest',
    'price_asc',
    'price_desc',
  };

  RentalFilters copyWith({
    String? query,
    RentalCategory? category,
    String? size,
    String? city,
    String? startDate,
    String? endDate,
    num? maxPrice,
    String? sort,
    bool clearCategory = false,
    bool clearDates = false,
    bool clearSize = false,
    bool clearPrice = false,
  }) {
    return RentalFilters(
      query: query ?? this.query,
      category: clearCategory ? null : (category ?? this.category),
      size: clearSize ? null : (size ?? this.size),
      governorate: governorate,
      city: city ?? this.city,
      startDate: clearDates ? null : (startDate ?? this.startDate),
      endDate: clearDates ? null : (endDate ?? this.endDate),
      maxPrice: clearPrice ? null : (maxPrice ?? this.maxPrice),
      sort: sort ?? this.sort,
    );
  }

  @override
  List<Object?> get props => [
    query,
    category,
    size,
    governorate,
    city,
    startDate,
    endDate,
    maxPrice,
    sort,
  ];
}
