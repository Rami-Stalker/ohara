import 'package:ohara/features/discovery/domain/entities/product_filters.dart';

/// [ProductFilters] as the query string both `/discovery/category/:slug` and
/// `/search/products` read. Only what is set is sent, so an untouched listing
/// asks exactly what it asked before the filters existed.
Map<String, dynamic> productFiltersQuery(ProductFilters filters) => {
  'sort': ?filters.sort?.wire,
  'min_price': ?filters.price.min,
  'max_price': ?filters.price.max,
  'rating': ?filters.minRating,
};
