import 'package:equatable/equatable.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/features/discovery/domain/entities/product_filters.dart';

/// «بحث محفوظ» — a search she can replay and hear about.
class SavedSearch extends Equatable {
  const SavedSearch({
    required this.id,
    required this.name,
    required this.query,
    required this.notify,
    required this.newCount,
    this.minPrice,
    this.maxPrice,
    this.minRating,
  });

  final String id;
  final String name;
  final String query;
  final bool notify;

  /// Pieces that matched since she last opened it — the badge.
  final int newCount;
  final int? minPrice;
  final int? maxPrice;
  final int? minRating;

  ProductFilters get filters => ProductFilters(
    price: PriceRange(min: minPrice, max: maxPrice),
    minRating: minRating,
  );

  /// The search screen's own address for this search.
  String get searchPath => Uri(
    path: '/search',
    queryParameters: {
      if (query.isNotEmpty) 'q': query,
      if (minPrice != null) 'min_price': '$minPrice',
      if (maxPrice != null) 'max_price': '$maxPrice',
      if (minRating != null) 'rating': '$minRating',
    },
  ).toString();

  static SavedSearch? fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    if (id == null) return null;
    final filters = json['filters'] is Map<String, dynamic>
        ? json['filters'] as Map<String, dynamic>
        : const <String, dynamic>{};
    int? whole(dynamic value) => (value as num?)?.round();
    return SavedSearch(
      id: id,
      name: json['name'] as String? ?? '',
      query: json['q'] as String? ?? '',
      notify: json['notify'] != false,
      newCount: (json['new_count'] as num?)?.toInt() ?? 0,
      minPrice: whole(filters['min_price']),
      maxPrice: whole(filters['max_price']),
      minRating: whole(filters['rating']),
    );
  }

  @override
  List<Object?> get props => [id, name, notify, newCount];
}

abstract interface class SavedSearchesRemoteDataSource {
  Future<List<SavedSearch>> list();

  Future<SavedSearch?> save(String query, ProductFilters filters);

  Future<void> setNotify(String id, {required bool notify});

  Future<void> opened(String id);

  Future<void> remove(String id);
}

final class SavedSearchesRemoteDataSourceImpl extends BaseRemoteDataSource
    implements SavedSearchesRemoteDataSource {
  const SavedSearchesRemoteDataSourceImpl(super.dio);

  @override
  Future<List<SavedSearch>> list() async => [
    for (final row in await getList(ApiEndpoints.savedSearches))
      if (row is Map<String, dynamic>) ?SavedSearch.fromJson(row),
  ];

  @override
  Future<SavedSearch?> save(String query, ProductFilters filters) async =>
      SavedSearch.fromJson(
        await postJson(
          ApiEndpoints.savedSearches,
          body: {
            if (query.trim().isNotEmpty) 'q': query.trim(),
            'filters': {
              'min_price': ?filters.price.min,
              'max_price': ?filters.price.max,
              'rating': ?filters.minRating,
            },
          },
        ),
      );

  @override
  Future<void> setNotify(String id, {required bool notify}) async {
    await patchJson(ApiEndpoints.savedSearch(id), body: {'notify': notify});
  }

  @override
  Future<void> opened(String id) async {
    await postJson(ApiEndpoints.savedSearchOpened(id));
  }

  @override
  Future<void> remove(String id) => deleteRequest(ApiEndpoints.savedSearch(id));
}
