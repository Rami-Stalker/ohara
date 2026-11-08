/// How she has narrowed a product listing — a department or a search.
///
/// Both endpoints have long accepted a sort, a price range and a minimum
/// rating; the app sent none of them, so «الأرخص أولاً» or «لحد ٢٥ ألف» had
/// to be done by scrolling. Prices are in Syrian pounds, the currency the
/// server's price roll-up is normalised to.
library;

/// The orderings a listing offers besides its own default — «الأنسب», which
/// is the marketplace ranking on a department and match quality in a search.
enum ProductSort {
  newest('newest'),
  bestSelling('best_selling'),
  priceAsc('price_asc'),
  priceDesc('price_desc'),
  rating('rating');

  const ProductSort(this.wire);

  final String wire;
}

/// A price window. Either end may be open.
class PriceRange {
  const PriceRange({this.min, this.max});

  final int? min;
  final int? max;

  bool get isOpen => min == null && max == null;

  @override
  bool operator ==(Object other) =>
      other is PriceRange && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min, max);
}

class ProductFilters {
  const ProductFilters({
    this.sort,
    this.price = const PriceRange(),
    this.minRating,
  });

  static const none = ProductFilters();

  /// Null keeps the listing's own default order.
  final ProductSort? sort;
  final PriceRange price;

  /// Stars, 1–5. Null for no floor.
  final int? minRating;

  /// Anything that narrows the results, as opposed to reordering them — what
  /// decides whether an empty page offers «امسحي الفلاتر».
  bool get narrows => !price.isOpen || minRating != null;

  bool get isActive => sort != null || narrows;

  ProductFilters copyWith({
    ProductSort? Function()? sort,
    PriceRange? price,
    int? Function()? minRating,
  }) => ProductFilters(
    sort: sort != null ? sort() : this.sort,
    price: price ?? this.price,
    minRating: minRating != null ? minRating() : this.minRating,
  );

  @override
  bool operator ==(Object other) =>
      other is ProductFilters &&
      other.sort == sort &&
      other.price == price &&
      other.minRating == minRating;

  @override
  int get hashCode => Object.hash(sort, price, minRating);
}
