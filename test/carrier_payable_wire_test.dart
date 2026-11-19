import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/admin_finance/data/models/carrier_payable_model.dart';
import 'package:ohara/features/admin_finance/domain/entities/carrier_payable.dart';

/// `GET /finance/couriers/payables`, as the API sends it.
void main() {
  test('a carrier we owe more than it holds reads as owed by us', () {
    final payable = CarrierPayableModel.fromJson({
      'courier': {
        'id': 'c1',
        'displayName': 'توصيل الشام',
        'phone': '+963944000001',
      },
      'courier_id': 'c1',
      'fees_owed': {'amount': '30000.0000', 'currency': 'SYP'},
      'cash_held': {'amount': '20000.0000', 'currency': 'SYP'},
      'net_position': {'amount': '-10000.0000', 'currency': 'SYP'},
    });

    expect(payable.courierId, 'c1');
    expect(payable.name, 'توصيل الشام');
    expect(payable.phone, '+963944000001');
    expect(payable.feesOwed.raw, '30000.0000');
    expect(payable.feesOwed.currency, Currency.syp);
    expect(payable.netPosition.isNegative, isTrue);
    expect(payable.canOffset, isTrue);
  });

  test('a carrier holding none of our cash cannot be paid by offset', () {
    final payable = CarrierPayableModel.fromJson({
      'courier': null,
      'courier_id': 'c2',
      'fees_owed': {'amount': '5000.0000', 'currency': 'SYP'},
      'cash_held': {'amount': '0.0000', 'currency': 'SYP'},
      'net_position': {'amount': '-5000.0000', 'currency': 'SYP'},
    });

    expect(payable.name, isNull);
    expect(payable.canOffset, isFalse);
  });

  test('the payment method goes over the wire as the API expects', () {
    expect(CarrierPaymentMethod.cash.wire, 'cash');
    expect(CarrierPaymentMethod.offset.wire, 'offset');
  });
}
