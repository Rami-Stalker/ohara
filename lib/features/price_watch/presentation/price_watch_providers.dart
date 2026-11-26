import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/price_watch/data/price_watch_remote_datasource.dart';

final priceWatchDataSourceProvider = Provider<PriceWatchRemoteDataSource>(
  (ref) => PriceWatchRemoteDataSourceImpl(ref.watch(dioProvider)),
);

/// The 30-day history for one product. A failure hides the card rather than
/// putting an error on the product page.
final priceHistoryProvider = FutureProvider.autoDispose
    .family<PriceHistory?, String>((ref, productId) async {
      try {
        return await ref.watch(priceWatchDataSourceProvider).history(productId);
      } catch (_) {
        return null;
      }
    });

/// Her alerts; empty for a guest, without asking the server.
final priceAlertsProvider = FutureProvider.autoDispose<List<PriceAlert>>((
  ref,
) async {
  final userId = ref.watch(authNotifierProvider.select((s) => s.user?.id));
  if (userId == null) return const [];
  try {
    return await ref.watch(priceWatchDataSourceProvider).alerts();
  } catch (_) {
    return const [];
  }
});

class PriceWatchActions {
  PriceWatchActions(this._ref);

  final Ref _ref;

  Future<void> set(String productId, Money target) async {
    await _ref.read(priceWatchDataSourceProvider).setAlert(productId, target);
    _ref.invalidate(priceAlertsProvider);
  }

  Future<void> remove(String productId) async {
    await _ref.read(priceWatchDataSourceProvider).removeAlert(productId);
    _ref.invalidate(priceAlertsProvider);
  }
}

final priceWatchActionsProvider = Provider<PriceWatchActions>(
  PriceWatchActions.new,
);
