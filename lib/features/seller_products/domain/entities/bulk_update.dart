import 'package:ohara/features/seller_products/domain/entities/managed_product.dart';

/// One change applied to several listings at once. Stock is moved, never set:
/// a set would overwrite units a checkout claimed in the meantime.
class BulkChange {
  const BulkChange({this.pricePercent = 0, this.stockDelta = 0});

  /// −50…+100.
  final double pricePercent;

  /// −10,000…+10,000.
  final int stockDelta;

  static const minPercent = -50.0;
  static const maxPercent = 100.0;
  static const maxStockDelta = 10000;

  bool get isEmpty => pricePercent == 0 && stockDelta == 0;

  bool get isValid =>
      !isEmpty &&
      pricePercent >= minPercent &&
      pricePercent <= maxPercent &&
      stockDelta.abs() <= maxStockDelta;
}

/// What a bulk change did.
class BulkOutcome {
  const BulkOutcome({
    required this.updated,
    required this.clearedCompareAt,
    required this.offers,
  });

  final int updated;

  /// Listings whose crossed-out "was" price was reached by a raise, and so
  /// stopped showing a discount.
  final int clearedCompareAt;

  /// The offers as they now stand — the offer half only.
  final List<ManagedProduct> offers;
}
