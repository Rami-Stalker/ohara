import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/admin_finance/domain/entities/carrier_payable.dart';

/// Wire → domain for `GET /finance/couriers/payables`.
class CarrierPayableModel extends CarrierPayable {
  const CarrierPayableModel({
    required super.courierId,
    required super.feesOwed,
    required super.cashHeld,
    required super.netPosition,
    super.name,
    super.phone,
  });

  factory CarrierPayableModel.fromJson(Map<String, dynamic> json) {
    final courier = json['courier'] as Map<String, dynamic>?;
    final fees = Money.fromJson(json['fees_owed']);
    return CarrierPayableModel(
      courierId:
          json['courier_id'] as String? ?? courier?['id'] as String? ?? '',
      name: courier?['displayName'] as String?,
      phone: courier?['phone'] as String?,
      feesOwed: fees,
      cashHeld: Money.fromJson(json['cash_held'], fallback: fees.currency),
      netPosition: Money.fromJson(
        json['net_position'],
        fallback: fees.currency,
      ),
    );
  }
}
