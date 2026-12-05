import 'package:equatable/equatable.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/shared/value_objects/money.dart';

/// «سجل السعر» — one product's price over a window, as the server summarised it.
class PriceHistory extends Equatable {
  const PriceHistory({
    required this.points,
    required this.isLowest,
    required this.belowHighPercent,
    required this.daysTracked,
    required this.suggestedTargets,
    this.current,
    this.lowest,
    this.highest,
  });

  final List<PricePoint> points;
  final Money? current;
  final Money? lowest;
  final Money? highest;

  /// Today is the lowest of the window — «أقل سعر خلال 30 يوم».
  final bool isLowest;
  final int belowHighPercent;
  final int daysTracked;
  final List<Money> suggestedTargets;

  /// Enough history to be worth a chart.
  bool get hasChart => points.length >= 2;

  @override
  List<Object?> get props => [points, current, isLowest];
}

class PricePoint extends Equatable {
  const PricePoint({required this.day, required this.low});

  final DateTime day;
  final Money low;

  @override
  List<Object?> get props => [day, low];
}

/// Her alert on one product.
class PriceAlert extends Equatable {
  const PriceAlert({
    required this.productId,
    required this.title,
    required this.target,
    required this.triggered,
    this.image,
    this.current,
  });

  final String productId;
  final String title;
  final String? image;
  final Money target;
  final Money? current;

  /// It rang and is spent; setting it again re-arms it.
  final bool triggered;

  @override
  List<Object?> get props => [productId, target, triggered, current];
}

PriceHistory priceHistoryFromJson(Map<String, dynamic> json) {
  Money? money(dynamic value) => Money.tryFromJson(value);
  return PriceHistory(
    current: money(json['current']),
    lowest: money(json['lowest']),
    highest: money(json['highest']),
    isLowest: json['is_lowest'] == true,
    belowHighPercent: (json['below_high_percent'] as num?)?.toInt() ?? 0,
    daysTracked: (json['days_tracked'] as num?)?.toInt() ?? 0,
    suggestedTargets: [
      for (final value in (json['suggested_targets'] as List?) ?? const [])
        ?Money.tryFromJson(value),
    ],
    points: [
      for (final point in (json['points'] as List?) ?? const [])
        if (point is Map<String, dynamic>)
          if (DateTime.tryParse(point['day'] as String? ?? '') case final day?)
            if (Money.tryFromJson(point['low']) case final low?)
              PricePoint(day: day, low: low),
    ],
  );
}

PriceAlert? priceAlertFromJson(Map<String, dynamic> json) {
  final target = Money.tryFromJson(json['target']);
  final id = json['product_id'] as String?;
  if (target == null || id == null) return null;
  return PriceAlert(
    productId: id,
    title: json['title'] as String? ?? '',
    image: json['image'] as String?,
    target: target,
    current: Money.tryFromJson(json['current']),
    triggered: json['triggered'] == true,
  );
}

/// `/products/:id/price-history` and `/price-alerts`.
abstract interface class PriceWatchRemoteDataSource {
  Future<PriceHistory> history(String productId, {int days});

  Future<List<PriceAlert>> alerts();

  Future<PriceAlert?> setAlert(String productId, Money target);

  Future<void> removeAlert(String productId);
}

final class PriceWatchRemoteDataSourceImpl extends BaseRemoteDataSource
    implements PriceWatchRemoteDataSource {
  const PriceWatchRemoteDataSourceImpl(super.dio);

  @override
  Future<PriceHistory> history(String productId, {int days = 30}) async =>
      priceHistoryFromJson(
        await getJson(
          ApiEndpoints.productPriceHistory(productId),
          query: {'days': days},
        ),
      );

  @override
  Future<List<PriceAlert>> alerts() async => [
    for (final row in await getList(ApiEndpoints.priceAlerts))
      if (row is Map<String, dynamic>) ?priceAlertFromJson(row),
  ];

  @override
  Future<PriceAlert?> setAlert(String productId, Money target) async =>
      priceAlertFromJson(
        await putJson(
          ApiEndpoints.priceAlert(productId),
          body: {'target_price': target.approximateValue.round()},
        ),
      );

  @override
  Future<void> removeAlert(String productId) =>
      deleteRequest(ApiEndpoints.priceAlert(productId));
}
