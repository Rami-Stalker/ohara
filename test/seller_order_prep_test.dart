// A parcel says when it has to be ready, and whether it already should be.
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/features/seller_orders/data/models/seller_order_models.dart';
import 'package:ohara/features/seller_orders/domain/entities/seller_order.dart';

void main() {
  test('the deadline and its state come through from the queue', () {
    final order = SellerOrderMapper.summaryFromJson({
      'id': 'so-1',
      'number': 'SO-1',
      'status': 'preparing',
      'prepare_by': '2026-11-13T12:00:00.000Z',
      'prep_state': 'late',
    });
    expect(order.prepState, PrepState.late);
    expect(order.prepareBy, isNotNull);
  });

  test('a parcel that has left her hands has no deadline', () {
    final order = SellerOrderMapper.summaryFromJson({
      'id': 'so-2',
      'status': 'in_transit',
      'prepare_by': null,
      'prep_state': null,
    });
    expect(order.prepState, isNull);
    expect(order.prepareBy, isNull);
  });
}
