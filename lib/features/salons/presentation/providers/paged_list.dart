import 'package:flutter_riverpod/legacy.dart';

import 'package:ohara/core/domain/pagination/paginated_data.dart';

/// One list that pages: her bookings, the salon's queue, a salon's reviews.
///
/// These used to be a single `FutureProvider` each, which fetched page one and
/// stopped. A busy salon with thirty requests waiting saw twenty, and the
/// other ten were cancelled by the scheduler before anyone knew they existed.
class PagedListState<T> {
  const PagedListState({
    this.items = const [],
    this.isLoading = true,
    this.isLoadingMore = false,
    this.hasMore = false,
    this.hasError = false,
    this.page = 0,
  });

  final List<T> items;

  /// Page one in flight — nothing to show yet.
  final bool isLoading;

  /// A later page in flight, under the items already on screen.
  final bool isLoadingMore;

  final bool hasMore;

  /// Page one failed. A failed *later* page is not an error state: she still
  /// has what is above it, and reaching the end again retries.
  final bool hasError;

  final int page;

  bool get isEmpty => !isLoading && !hasError && items.isEmpty;

  PagedListState<T> copyWith({
    List<T>? items,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    bool? hasError,
    int? page,
  }) => PagedListState<T>(
    items: items ?? this.items,
    isLoading: isLoading ?? this.isLoading,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    hasMore: hasMore ?? this.hasMore,
    hasError: hasError ?? this.hasError,
    page: page ?? this.page,
  );
}

class PagedListNotifier<T> extends StateNotifier<PagedListState<T>> {
  PagedListNotifier(this._fetch) : super(PagedListState<T>()) {
    refresh();
  }

  final Future<PaginatedData<T>> Function(int page) _fetch;

  /// Bumped on every refresh, so a slow page from before a pull-to-refresh
  /// cannot land on top of the fresh list.
  int _generation = 0;

  Future<void> refresh() async {
    final generation = ++_generation;
    state = state.copyWith(isLoading: true, hasError: false);
    try {
      final first = await _fetch(1);
      if (!mounted || generation != _generation) return;
      state = PagedListState<T>(
        items: first.items,
        isLoading: false,
        hasMore: first.hasNextPage,
        page: 1,
      );
    } catch (_) {
      if (!mounted || generation != _generation) return;
      state = state.copyWith(isLoading: false, hasError: true);
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final generation = _generation;
    state = state.copyWith(isLoadingMore: true);
    try {
      final next = await _fetch(state.page + 1);
      if (!mounted || generation != _generation) return;
      state = state.copyWith(
        items: [...state.items, ...next.items],
        isLoadingMore: false,
        hasMore: next.hasNextPage,
        page: state.page + 1,
      );
    } catch (_) {
      if (!mounted || generation != _generation) return;
      state = state.copyWith(isLoadingMore: false);
    }
  }
}
