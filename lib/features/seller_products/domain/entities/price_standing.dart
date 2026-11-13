import 'package:equatable/equatable.dart';

import 'package:ohara/core/shared/value_objects/money.dart';

/// Where her price sits against the other boutiques selling the same piece.
enum PricePosition {
  /// Nobody live is cheaper.
  cheapest,

  /// At least one rival is cheaper.
  above,

  /// Far under the cheapest rival: she could charge more and stay cheapest.
  roomToRaise;

  static PricePosition? fromWire(String? value) => switch (value) {
    'cheapest' => PricePosition.cheapest,
    'above' => PricePosition.above,
    'room_to_raise' => PricePosition.roomToRaise,
    _ => null,
  };
}

/// «سعرك قدّام السوق» for one of her live listings. Prices only — the server
/// never says who the rivals are.
class PriceStanding extends Equatable {
  const PriceStanding({
    required this.offerId,
    required this.position,
    required this.rivals,
    required this.cheaperRivals,
    required this.gapPercent,
    required this.rivalLow,
    this.suggestedPrice,
  });

  /// Null when the row is unreadable or names a position this build does not
  /// know, so a newer server never puts a wrong pill on her card.
  static PriceStanding? tryFromJson(Map<String, dynamic> json) {
    final offerId = json['offer_id'];
    final position = PricePosition.fromWire(json['position'] as String?);
    final low = json['rival_low'];
    if (offerId is! String || position == null || low == null) return null;
    final currency = Currency.fromWire(json['currency'] as String?);
    final suggested = json['suggested_price'];
    return PriceStanding(
      offerId: offerId,
      position: position,
      rivals: (json['rivals'] as num?)?.toInt() ?? 0,
      cheaperRivals: (json['cheaper_rivals'] as num?)?.toInt() ?? 0,
      gapPercent: (json['gap_percent'] as num?)?.toDouble() ?? 0,
      rivalLow: Money(raw: '$low', currency: currency),
      suggestedPrice: suggested == null
          ? null
          : Money(raw: '$suggested', currency: currency),
    );
  }

  final String offerId;
  final PricePosition position;
  final int rivals;
  final int cheaperRivals;

  /// Signed: positive when she is dearer than the cheapest rival.
  final double gapPercent;

  /// The cheapest rival's price, in her currency.
  final Money rivalLow;

  /// For [PricePosition.roomToRaise]: a price still under every rival.
  final Money? suggestedPrice;

  @override
  List<Object?> get props => [
    offerId,
    position,
    rivals,
    cheaperRivals,
    gapPercent,
    rivalLow,
    suggestedPrice,
  ];
}
