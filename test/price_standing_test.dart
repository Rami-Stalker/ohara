import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/seller_products/domain/entities/price_standing.dart';

void main() {
  test('a standing reads in her own currency', () {
    final standing = PriceStanding.tryFromJson({
      'offer_id': 'o1',
      'currency': 'USD',
      'position': 'room_to_raise',
      'rivals': 1,
      'cheaper_rivals': 0,
      'gap_percent': -37.5,
      'rival_low': '8',
      'suggested_price': '7.76',
    })!;
    expect(standing.position, PricePosition.roomToRaise);
    expect(standing.rivalLow.currency, Currency.usd);
    expect(standing.suggestedPrice?.raw, '7.76');
    expect(standing.gapPercent, -37.5);
  });

  test('an unknown position from a newer server is dropped, not guessed', () {
    expect(
      PriceStanding.tryFromJson({
        'offer_id': 'o1',
        'position': 'something_new',
        'rival_low': '1',
      }),
      isNull,
    );
    expect(PriceStanding.tryFromJson({'position': 'above'}), isNull);
  });
}
