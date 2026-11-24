import 'package:equatable/equatable.dart';

import 'package:ohara/core/shared/value_objects/money.dart';

/// How a carrier's delivery fees are settled.
enum CarrierPaymentMethod {
  /// The platform transfers the money.
  cash,

  /// The carrier keeps it out of the cash-on-delivery money it holds for us.
  offset;

  String get wire => name;
}

/// One carrier's side of the books: the delivery fees the platform owes it,
/// beside the cash-on-delivery money it is holding for the platform.
///
/// Every figure arrives finished from the server, which nets them in decimal
/// arithmetic; nothing here is added up on the client.
class CarrierPayable extends Equatable {
  const CarrierPayable({
    required this.courierId,
    required this.feesOwed,
    required this.cashHeld,
    required this.netPosition,
    this.name,
    this.phone,
  });

  final String courierId;
  final String? name;
  final String? phone;

  /// Delivery fees accrued against the carrier and not yet paid.
  final Money feesOwed;

  /// Cash it collected at the door and has not handed over yet.
  final Money cashHeld;

  /// Cash held less fees owed: positive when the carrier owes the platform.
  final Money netPosition;

  /// True when the carrier holds cash of ours it could keep against the bill.
  bool get canOffset => !cashHeld.isZero && !cashHeld.isNegative;

  @override
  List<Object?> get props => [courierId, feesOwed, cashHeld, netPosition];
}
