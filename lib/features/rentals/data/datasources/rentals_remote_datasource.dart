import 'package:ohara/core/domain/pagination/paginated_data.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/features/rentals/data/models/rental_models.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';

/// What she asks the shop for.
class RentalRequest {
  const RentalRequest({
    required this.variantId,
    required this.startDate,
    required this.endDate,
    this.fulfilment = RentalFulfilment.pickup,
    this.addressId,
    this.note,
  });

  final String variantId;
  final String startDate;
  final String endDate;
  final RentalFulfilment fulfilment;
  final String? addressId;
  final String? note;

  Map<String, dynamic> toJson() => {
        'variant_id': variantId,
        'start_date': startDate,
        'end_date': endDate,
        'fulfilment': fulfilment.wire,
        'address_id': ?addressId,
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      };
}

/// The shop's own description of itself.
class RentalShopDraft {
  const RentalShopDraft({
    required this.name,
    required this.governorate,
    required this.city,
    required this.addressLine,
    this.tagline,
    this.about,
    this.district,
    this.landmark,
    this.phone,
    this.whatsapp,
    this.logoUrl,
    this.coverUrl,
    this.closedWeekdays,
    this.opensAt,
    this.closesAt,
    this.leadDays,
    this.minRentalDays,
    this.maxRentalDays,
    this.cleaningBufferDays,
    this.cancellationHours,
    this.instantBooking,
    this.delivers,
    this.deliveryFee,
    this.offersAlterations,
    this.rentalTerms,
    this.publish,
  });

  final String name;
  final String governorate;
  final String city;
  final String addressLine;
  final String? tagline;
  final String? about;
  final String? district;
  final String? landmark;
  final String? phone;
  final String? whatsapp;
  final String? logoUrl;
  final String? coverUrl;
  final List<int>? closedWeekdays;
  final String? opensAt;
  final String? closesAt;
  final int? leadDays;
  final int? minRentalDays;
  final int? maxRentalDays;
  final int? cleaningBufferDays;
  final int? cancellationHours;
  final bool? instantBooking;
  final bool? delivers;
  final num? deliveryFee;
  final bool? offersAlterations;
  final String? rentalTerms;

  /// True moves it to ACTIVE, false back to DRAFT, null leaves it alone.
  final bool? publish;

  Map<String, dynamic> toJson() => {
        'name': name,
        'governorate': governorate,
        'city': city,
        'address_line': addressLine,
        'tagline': ?tagline,
        'about': ?about,
        'district': ?district,
        'landmark': ?landmark,
        'phone': ?phone,
        'whatsapp': ?whatsapp,
        'logo_url': ?logoUrl,
        'cover_url': ?coverUrl,
        'closed_weekdays': ?closedWeekdays,
        'opens_at': ?opensAt,
        'closes_at': ?closesAt,
        'lead_days': ?leadDays,
        'min_rental_days': ?minRentalDays,
        'max_rental_days': ?maxRentalDays,
        'cleaning_buffer_days': ?cleaningBufferDays,
        'cancellation_hours': ?cancellationHours,
        'instant_booking': ?instantBooking,
        'delivers': ?delivers,
        'delivery_fee': ?deliveryFee,
        'offers_alterations': ?offersAlterations,
        'rental_terms': ?rentalTerms,
        if (publish != null) 'status': publish! ? 'ACTIVE' : 'DRAFT',
      };
}

class RentalVariantDraft {
  const RentalVariantDraft({
    required this.size,
    required this.quantity,
    this.id,
    this.bustCm,
    this.waistCm,
    this.hipsCm,
    this.lengthCm,
  });

  final String? id;
  final String size;
  final int quantity;
  final int? bustCm;
  final int? waistCm;
  final int? hipsCm;
  final int? lengthCm;

  Map<String, dynamic> toJson() => {
        'id': ?id,
        'size': size.trim(),
        'quantity': quantity,
        'bust_cm': ?bustCm,
        'waist_cm': ?waistCm,
        'hips_cm': ?hipsCm,
        'length_cm': ?lengthCm,
      };
}

class RentalItemDraft {
  const RentalItemDraft({
    required this.title,
    required this.category,
    required this.price,
    required this.variants,
    this.description,
    this.color,
    this.designer,
    this.material,
    this.includes,
    this.basePeriodDays,
    this.extraDayPrice,
    this.deposit,
    this.lateFeePerDay,
    this.retailValue,
    this.sizeNotes,
    this.careNotes,
    this.isActive,
    this.mediaUrls,
  });

  final String title;
  final RentalCategory category;
  final num price;
  final List<RentalVariantDraft> variants;
  final String? description;
  final String? color;
  final String? designer;
  final String? material;
  final String? includes;
  final int? basePeriodDays;
  final num? extraDayPrice;
  final num? deposit;
  final num? lateFeePerDay;
  final num? retailValue;
  final String? sizeNotes;
  final String? careNotes;
  final bool? isActive;

  /// The whole gallery, in order. Null leaves it as it is.
  final List<String>? mediaUrls;

  Map<String, dynamic> toJson() => {
        'title': title.trim(),
        'category': category.wire,
        'price': price,
        'variants': variants.map((v) => v.toJson()).toList(growable: false),
        'description': ?description,
        'color': ?color,
        'designer': ?designer,
        'material': ?material,
        'includes': ?includes,
        'base_period_days': ?basePeriodDays,
        // Sent even when null: clearing it is a decision (the base period
        // becomes the longest rental), and omitting it would mean "unchanged".
        'extra_day_price': extraDayPrice,
        'deposit': ?deposit,
        'late_fee_per_day': lateFeePerDay,
        'retail_value': retailValue,
        'size_notes': ?sizeNotes,
        'care_notes': ?careNotes,
        'is_active': ?isActive,
        if (mediaUrls != null)
          'media': mediaUrls!.map((url) => {'url': url}).toList(growable: false),
      };
}

abstract interface class RentalsRemoteDataSource {
  // Browsing
  Future<PaginatedData<RentalShop>> shops({RentalFilters filters, int page});
  Future<PaginatedData<RentalItem>> items({RentalFilters filters, String? shopId, int page});
  Future<RentalShop> shop(String idOrSlug);
  Future<RentalItem> item(String id);
  Future<PaginatedData<RentalReview>> reviews(String shopId, {int page});
  Future<RentalCalendar> calendar(String itemId, {String? from, int days});
  Future<RentalQuote> quote(
    String itemId, {
    required String variantId,
    required String startDate,
    required String endDate,
    RentalFulfilment fulfilment,
  });

  // Renting
  Future<RentalBooking> book(String itemId, RentalRequest request);
  Future<PaginatedData<RentalBooking>> myBookings({String? filter, int page});
  Future<RentalBooking> booking(String id);
  Future<RentalBooking> cancel(String id, {String? reason});
  Future<RentalBooking> reschedule(String id, {required String startDate, required String endDate});
  Future<RentalReview> review(String id, {required int rating, String? fit, String? body});

  // Running a shop
  Future<RentalShop?> myShop();
  Future<RentalShopSummary> summary();
  Future<RentalShop?> saveShop(RentalShopDraft draft);
  Future<RentalShop?> setShopMedia(List<String> urls);
  Future<List<RentalItem>> ownItems();
  Future<RentalItem> saveItem(String? itemId, RentalItemDraft draft);
  Future<void> deactivateItem(String itemId);
  Future<void> addClosure(String date, {String? reason});
  Future<void> removeClosure(String date);
  Future<PaginatedData<RentalBooking>> queue({String? filter, String? date, int page});
  Future<RentalBooking> shopAction(String id, String verb, {Map<String, dynamic>? body});
  Future<PaginatedData<RentalReview>> ownReviews({bool unanswered, int page});
  Future<RentalReview> reply(String reviewId, String body);
}

final class RentalsRemoteDataSourceImpl extends BaseRemoteDataSource
    implements RentalsRemoteDataSource {
  const RentalsRemoteDataSourceImpl(super.dio);

  @override
  Future<PaginatedData<RentalShop>> shops({
    RentalFilters filters = const RentalFilters(),
    int page = 1,
  }) =>
      getPaginated(
        ApiEndpoints.rentals,
        query: {...filters.toShopQuery(), 'page': page, 'limit': 20},
        itemFromJson: rentalShopFromJson,
      );

  @override
  Future<PaginatedData<RentalItem>> items({
    RentalFilters filters = const RentalFilters(),
    String? shopId,
    int page = 1,
  }) =>
      getPaginated(
        ApiEndpoints.rentalItems,
        query: {...filters.toItemQuery(), 'shop_id': ?shopId, 'page': page, 'limit': 20},
        itemFromJson: rentalItemFromJson,
      );

  @override
  Future<RentalShop> shop(String idOrSlug) =>
      getDecoded(ApiEndpoints.rentalShop(idOrSlug), decode: rentalShopFromJson);

  @override
  Future<RentalItem> item(String id) =>
      getDecoded(ApiEndpoints.rentalItem(id), decode: rentalItemFromJson);

  @override
  Future<PaginatedData<RentalReview>> reviews(String shopId, {int page = 1}) => getPaginated(
        ApiEndpoints.rentalShopReviews(shopId),
        query: {'page': page, 'limit': 20},
        itemFromJson: rentalReviewFromJson,
      );

  @override
  Future<RentalCalendar> calendar(String itemId, {String? from, int days = 90}) => getDecoded(
        ApiEndpoints.rentalItemCalendar(itemId),
        query: {'from': ?from, 'days': days},
        decode: rentalCalendarFromJson,
      );

  @override
  Future<RentalQuote> quote(
    String itemId, {
    required String variantId,
    required String startDate,
    required String endDate,
    RentalFulfilment fulfilment = RentalFulfilment.pickup,
  }) =>
      getDecoded(
        ApiEndpoints.rentalItemQuote(itemId),
        query: {
          'variant_id': variantId,
          'start_date': startDate,
          'end_date': endDate,
          'fulfilment': fulfilment.wire,
        },
        decode: rentalQuoteFromJson,
      );

  @override
  Future<RentalBooking> book(String itemId, RentalRequest request) async =>
      rentalBookingFromJson(
        await postJson(ApiEndpoints.rentalItemBook(itemId), body: request.toJson()),
      );

  @override
  Future<PaginatedData<RentalBooking>> myBookings({String? filter, int page = 1}) => getPaginated(
        ApiEndpoints.rentalBookings,
        query: {'filter': ?filter, 'page': page, 'limit': 20},
        itemFromJson: rentalBookingFromJson,
      );

  @override
  Future<RentalBooking> booking(String id) =>
      getDecoded(ApiEndpoints.rentalBooking(id), decode: rentalBookingFromJson);

  @override
  Future<RentalBooking> cancel(String id, {String? reason}) async => rentalBookingFromJson(
        await postJson(
          ApiEndpoints.rentalBookingAction(id, 'cancel'),
          body: {if (reason != null && reason.isNotEmpty) 'reason': reason},
        ),
      );

  @override
  Future<RentalBooking> reschedule(
    String id, {
    required String startDate,
    required String endDate,
  }) async =>
      rentalBookingFromJson(
        await postJson(
          ApiEndpoints.rentalBookingAction(id, 'reschedule'),
          body: {'start_date': startDate, 'end_date': endDate},
        ),
      );

  @override
  Future<RentalReview> review(String id, {required int rating, String? fit, String? body}) async =>
      rentalReviewFromJson(
        await postJson(
          ApiEndpoints.rentalBookingAction(id, 'review'),
          body: {
            'rating': rating,
            'fit': ?fit,
            if (body != null && body.trim().isNotEmpty) 'body': body.trim(),
          },
        ),
      );

  @override
  Future<RentalShop?> myShop() async {
    final json = await getJson(ApiEndpoints.rentalMine);
    // Null is the ordinary answer for an account that has not opened one.
    return json.isEmpty || json['id'] == null ? null : rentalShopFromJson(json);
  }

  @override
  Future<RentalShopSummary> summary() =>
      getDecoded(ApiEndpoints.rentalSummary, decode: rentalShopSummaryFromJson);

  @override
  Future<RentalShop?> saveShop(RentalShopDraft draft) async {
    final json = await putJson(ApiEndpoints.rentals, body: draft.toJson());
    return json['id'] == null ? null : rentalShopFromJson(json);
  }

  @override
  Future<RentalShop?> setShopMedia(List<String> urls) async {
    final json = await putJson(
      ApiEndpoints.rentalShopMedia,
      body: {'items': urls.map((url) => {'url': url}).toList(growable: false)},
    );
    return json['id'] == null ? null : rentalShopFromJson(json);
  }

  @override
  Future<List<RentalItem>> ownItems() async {
    final json = await getJson(ApiEndpoints.rentalOwnItems);
    return (json['data'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => rentalItemFromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  @override
  Future<RentalItem> saveItem(String? itemId, RentalItemDraft draft) async {
    final json = itemId == null
        ? await postJson(ApiEndpoints.rentalItemsWrite, body: draft.toJson())
        : await patchJson(ApiEndpoints.rentalItemWrite(itemId), body: draft.toJson());
    return rentalItemFromJson(json);
  }

  @override
  Future<void> deactivateItem(String itemId) => deleteRequest(ApiEndpoints.rentalItemWrite(itemId));

  @override
  Future<void> addClosure(String date, {String? reason}) async {
    await postJson(ApiEndpoints.rentalClosures, body: {'date': date, 'reason': ?reason});
  }

  @override
  Future<void> removeClosure(String date) => deleteRequest(ApiEndpoints.rentalClosure(date));

  @override
  Future<PaginatedData<RentalBooking>> queue({String? filter, String? date, int page = 1}) =>
      getPaginated(
        ApiEndpoints.rentalQueue,
        query: {'filter': ?filter, 'date': ?date, 'page': page, 'limit': 30},
        itemFromJson: rentalBookingFromJson,
      );

  @override
  Future<RentalBooking> shopAction(String id, String verb, {Map<String, dynamic>? body}) async =>
      rentalBookingFromJson(
        await postJson(ApiEndpoints.rentalBookingAction(id, verb), body: body ?? const {}),
      );

  @override
  Future<PaginatedData<RentalReview>> ownReviews({bool unanswered = false, int page = 1}) =>
      getPaginated(
        ApiEndpoints.rentalOwnReviews,
        query: {if (unanswered) 'unanswered': true, 'page': page, 'limit': 20},
        itemFromJson: rentalReviewFromJson,
      );

  @override
  Future<RentalReview> reply(String reviewId, String body) async => rentalReviewFromJson(
        await postJson(ApiEndpoints.rentalReviewReply(reviewId), body: {'body': body}),
      );
}
