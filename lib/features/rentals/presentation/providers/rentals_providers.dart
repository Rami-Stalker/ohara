import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:ohara/core/domain/pagination/paginated_data.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/rentals/data/datasources/rentals_remote_datasource.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';

final rentalsDataSourceProvider = Provider<RentalsRemoteDataSource>(
  (ref) => RentalsRemoteDataSourceImpl(ref.watch(dioProvider)),
);

// ── The directory ─────────────────────────────────────────────────────────

/// The directory has two faces — pieces and shops — over one set of filters,
/// so switching between them never loses her size and her dates.
enum RentalDirectoryView { pieces, shops }

class RentalDirectoryState {
  const RentalDirectoryState({
    this.view = RentalDirectoryView.pieces,
    this.filters = const RentalFilters(),
    this.items = const [],
    this.shops = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = false,
    this.page = 1,
    this.error,
  });

  final RentalDirectoryView view;
  final RentalFilters filters;
  final List<RentalItem> items;
  final List<RentalShop> shops;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final int page;
  final Object? error;

  bool get isEmpty =>
      !isLoading &&
      error == null &&
      (view == RentalDirectoryView.pieces ? items.isEmpty : shops.isEmpty);

  RentalDirectoryState copyWith({
    RentalDirectoryView? view,
    RentalFilters? filters,
    List<RentalItem>? items,
    List<RentalShop>? shops,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    int? page,
    Object? error,
    bool clearError = false,
  }) {
    return RentalDirectoryState(
      view: view ?? this.view,
      filters: filters ?? this.filters,
      items: items ?? this.items,
      shops: shops ?? this.shops,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      page: page ?? this.page,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class RentalDirectoryNotifier extends StateNotifier<RentalDirectoryState> {
  RentalDirectoryNotifier(this._api) : super(const RentalDirectoryState());

  final RentalsRemoteDataSource _api;

  /// Bumped by every fresh load, so a slow answer to an old filter cannot
  /// overwrite the answer to the new one.
  int _generation = 0;

  Future<void> load({RentalFilters? filters, RentalDirectoryView? view}) async {
    final generation = ++_generation;
    state = state.copyWith(
      filters: filters,
      view: view,
      isLoading: true,
      clearError: true,
      page: 1,
    );
    try {
      if (state.view == RentalDirectoryView.pieces) {
        final page = await _api.items(filters: state.filters);
        if (generation != _generation) return;
        state = state.copyWith(
          items: page.items,
          hasMore: page.hasNextPage,
          isLoading: false,
        );
      } else {
        final page = await _api.shops(filters: state.filters);
        if (generation != _generation) return;
        state = state.copyWith(
          shops: page.items,
          hasMore: page.hasNextPage,
          isLoading: false,
        );
      }
    } catch (error) {
      if (generation != _generation) return;
      state = state.copyWith(isLoading: false, error: error);
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final generation = _generation;
    final next = state.page + 1;
    state = state.copyWith(isLoadingMore: true);
    try {
      if (state.view == RentalDirectoryView.pieces) {
        final page = await _api.items(filters: state.filters, page: next);
        if (generation != _generation) return;
        state = state.copyWith(
          items: [...state.items, ...page.items],
          hasMore: page.hasNextPage,
          page: next,
          isLoadingMore: false,
        );
      } else {
        final page = await _api.shops(filters: state.filters, page: next);
        if (generation != _generation) return;
        state = state.copyWith(
          shops: [...state.shops, ...page.items],
          hasMore: page.hasNextPage,
          page: next,
          isLoadingMore: false,
        );
      }
    } catch (_) {
      if (generation != _generation) return;
      state = state.copyWith(isLoadingMore: false);
    }
  }

  Future<void> setView(RentalDirectoryView view) =>
      view == state.view ? Future.value() : load(view: view);

  Future<void> apply(RentalFilters filters) => load(filters: filters);

  Future<void> search(String query) =>
      load(filters: state.filters.copyWith(query: query));
}

final rentalDirectoryProvider =
    StateNotifierProvider.autoDispose<
      RentalDirectoryNotifier,
      RentalDirectoryState
    >(
      (ref) =>
          RentalDirectoryNotifier(ref.watch(rentalsDataSourceProvider))..load(),
    );

final rentalShopProvider = FutureProvider.autoDispose
    .family<RentalShop, String>(
      (ref, idOrSlug) => ref.watch(rentalsDataSourceProvider).shop(idOrSlug),
    );

final rentalItemProvider = FutureProvider.autoDispose
    .family<RentalItem, String>(
      (ref, id) => ref.watch(rentalsDataSourceProvider).item(id),
    );

final rentalShopReviewsProvider = FutureProvider.autoDispose
    .family<PaginatedData<RentalReview>, String>(
      (ref, shopId) => ref.watch(rentalsDataSourceProvider).reviews(shopId),
    );

/// Ninety days from today: wedding season is booked months ahead, and the
/// piece's page has to be able to show it.
final rentalCalendarProvider = FutureProvider.autoDispose
    .family<RentalCalendar, String>(
      (ref, itemId) => ref.watch(rentalsDataSourceProvider).calendar(itemId),
    );

/// One quote request. A record, so equal requests share one fetch.
typedef RentalQuoteKey = ({
  String itemId,
  String variantId,
  String startDate,
  String endDate,
  RentalFulfilment fulfilment,
});

final rentalQuoteProvider = FutureProvider.autoDispose
    .family<RentalQuote, RentalQuoteKey>(
      (ref, key) => ref
          .watch(rentalsDataSourceProvider)
          .quote(
            key.itemId,
            variantId: key.variantId,
            startDate: key.startDate,
            endDate: key.endDate,
            fulfilment: key.fulfilment,
          ),
    );

// ── Her rentals ───────────────────────────────────────────────────────────

final myRentalsProvider = FutureProvider.autoDispose
    .family<PaginatedData<RentalBooking>, String>((ref, filter) {
      // A different account on the same phone sees its own list, not the last one.
      ref.watch(authNotifierProvider.select((s) => s.user?.id));
      return ref.watch(rentalsDataSourceProvider).myBookings(filter: filter);
    });

final rentalBookingProvider = FutureProvider.autoDispose
    .family<RentalBooking, String>(
      (ref, id) => ref.watch(rentalsDataSourceProvider).booking(id),
    );

// ── Her shop ──────────────────────────────────────────────────────────────

final myRentalShopProvider = FutureProvider.autoDispose<RentalShop?>((ref) {
  ref.watch(authNotifierProvider.select((s) => s.user?.id));
  return ref.watch(rentalsDataSourceProvider).myShop();
});

final rentalSummaryProvider = FutureProvider.autoDispose<RentalShopSummary>((
  ref,
) {
  ref.watch(authNotifierProvider.select((s) => s.user?.id));
  return ref.watch(rentalsDataSourceProvider).summary();
});

final myRentalItemsProvider = FutureProvider.autoDispose<List<RentalItem>>(
  (ref) => ref.watch(rentalsDataSourceProvider).ownItems(),
);

final rentalQueueProvider = FutureProvider.autoDispose
    .family<PaginatedData<RentalBooking>, String>(
      (ref, filter) =>
          ref.watch(rentalsDataSourceProvider).queue(filter: filter),
    );

final rentalOwnReviewsProvider = FutureProvider.autoDispose
    .family<PaginatedData<RentalReview>, bool>(
      (ref, unanswered) => ref
          .watch(rentalsDataSourceProvider)
          .ownReviews(unanswered: unanswered),
    );

/// Every write, in one place, so each one invalidates exactly what it changed
/// and no screen shows a rental in the state it was in before she pressed.
class RentalActions {
  RentalActions(this._ref);

  final Ref _ref;

  RentalsRemoteDataSource get _api => _ref.read(rentalsDataSourceProvider);

  // Her side.

  Future<RentalBooking> book(String itemId, RentalRequest request) async {
    final booking = await _api.book(itemId, request);
    _ref
      ..invalidate(myRentalsProvider)
      ..invalidate(rentalCalendarProvider(itemId));
    return booking;
  }

  Future<RentalBooking> cancel(String id, {String? reason}) =>
      _changed(id, () => _api.cancel(id, reason: reason));

  Future<RentalBooking> reschedule(
    String id,
    String startDate,
    String endDate,
  ) => _changed(
    id,
    () => _api.reschedule(id, startDate: startDate, endDate: endDate),
  );

  Future<RentalReview> review(
    String id, {
    required int rating,
    String? fit,
    String? body,
  }) async {
    final review = await _api.review(id, rating: rating, fit: fit, body: body);
    _ref
      ..invalidate(rentalBookingProvider(id))
      ..invalidate(myRentalsProvider);
    return review;
  }

  // The shop's side.

  Future<RentalBooking> confirm(String id) =>
      _changed(id, () => _api.shopAction(id, 'confirm'));

  Future<RentalBooking> decline(String id, String reason) => _changed(
    id,
    () => _api.shopAction(id, 'decline', body: {'reason': reason}),
  );

  Future<RentalBooking> pickedUp(String id) =>
      _changed(id, () => _api.shopAction(id, 'picked-up'));

  Future<RentalBooking> returned(String id) =>
      _changed(id, () => _api.shopAction(id, 'returned'));

  Future<RentalBooking> complete(
    String id, {
    num deduction = 0,
    String? reason,
    bool waiveLateFee = false,
  }) => _changed(
    id,
    () => _api.shopAction(
      id,
      'complete',
      body: {
        if (deduction > 0) 'deposit_deduction': deduction,
        if (deduction > 0 && reason != null) 'deduction_reason': reason,
        if (waiveLateFee) 'waive_late_fee': true,
      },
    ),
  );

  Future<RentalBooking> noShow(String id) =>
      _changed(id, () => _api.shopAction(id, 'no-show'));

  Future<RentalShop?> saveShop(RentalShopDraft draft) async {
    final shop = await _api.saveShop(draft);
    _ref
      ..invalidate(myRentalShopProvider)
      ..invalidate(rentalSummaryProvider);
    return shop;
  }

  Future<void> setShopMedia(List<String> urls) async {
    await _api.setShopMedia(urls);
    _ref.invalidate(myRentalShopProvider);
  }

  Future<RentalItem> saveItem(String? itemId, RentalItemDraft draft) async {
    final item = await _api.saveItem(itemId, draft);
    _ref
      ..invalidate(myRentalItemsProvider)
      ..invalidate(rentalSummaryProvider)
      ..invalidate(rentalItemProvider(item.id))
      ..invalidate(rentalCalendarProvider(item.id));
    return item;
  }

  Future<void> deactivateItem(String itemId) async {
    await _api.deactivateItem(itemId);
    _ref
      ..invalidate(myRentalItemsProvider)
      ..invalidate(rentalSummaryProvider);
  }

  Future<void> addClosure(String date, {String? reason}) async {
    await _api.addClosure(date, reason: reason);
    _ref.invalidate(myRentalShopProvider);
  }

  Future<void> removeClosure(String date) async {
    await _api.removeClosure(date);
    _ref.invalidate(myRentalShopProvider);
  }

  Future<RentalReview> reply(String reviewId, String body) async {
    final review = await _api.reply(reviewId, body);
    _ref
      ..invalidate(rentalOwnReviewsProvider)
      ..invalidate(rentalSummaryProvider);
    return review;
  }

  Future<RentalBooking> _changed(
    String id,
    Future<RentalBooking> Function() action,
  ) async {
    final booking = await action();
    _ref
      ..invalidate(rentalBookingProvider(id))
      ..invalidate(myRentalsProvider)
      ..invalidate(rentalQueueProvider)
      ..invalidate(rentalSummaryProvider)
      ..invalidate(rentalCalendarProvider(booking.itemId));
    return booking;
  }
}

final rentalActionsProvider = Provider<RentalActions>(RentalActions.new);
