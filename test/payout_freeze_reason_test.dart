// A paused withdrawal says why, so a change she did not make reads as one.
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/features/seller_earnings/data/models/seller_earnings_model.dart';
import 'package:ohara/features/seller_earnings/domain/entities/seller_earnings.dart';

void main() {
  test('the freeze names the change that set it', () {
    final availability = SellerEarningsModel.availabilityFromJson({
      'currency': 'SYP',
      'claimable': {'amount': '0', 'currency': 'SYP'},
      'can_request': false,
      'blocked_by': 'payout_frozen',
      'frozen_until': '2026-11-16T09:00:00.000Z',
      'freeze_reason': 'payout_account_changed',
    });
    expect(availability.blockedBy, PayoutBlocker.frozen);
    expect(availability.freezeReason, PayoutFreezeReason.payoutAccountChanged);
    expect(availability.frozenUntil, isNotNull);
  });

  test('a reason this build does not know is no reason, not a crash', () {
    final availability = SellerEarningsModel.availabilityFromJson({
      'currency': 'SYP',
      'blocked_by': 'payout_frozen',
      'freeze_reason': 'something_new',
    });
    expect(availability.freezeReason, isNull);
  });
}
