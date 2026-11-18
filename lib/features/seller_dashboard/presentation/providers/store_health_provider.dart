import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/features/seller_dashboard/presentation/providers/seller_dashboard_provider.dart';
import 'package:ohara/features/seller_intelligence/domain/entities/intelligence.dart';
import 'package:ohara/features/seller_intelligence/presentation/providers/intelligence_providers.dart';

/// The one store-health reading the seller app shows.
@immutable
class StoreHealthView {
  const StoreHealthView({
    required this.score,
    required this.band,
    this.fulfillment,
    this.responsiveness,
    this.quality,
  });

  final int score;
  final HealthBand band;

  /// The three dimensions the dashboard has always shown, null when
  /// unmeasured — drawn as a dash, never as zero.
  final int? fulfillment;
  final int? responsiveness;
  final int? quality;

  /// Not enough history to judge. Said plainly rather than shown as a score
  /// that looks like a verdict.
  bool get isProvisional => band.isProvisional;
}

/// Her shop's health, from one source wherever it is drawn.
///
/// The home's header chip and gauge read the dashboard's `store_score`; the
/// intelligence card and the health page read Seller Intelligence, computed
/// fresh. Two numbers for one shop, on one screen — and the dashboard's came
/// from a column a second formula kept overwriting on every review.
///
/// The live health score wins whenever it has loaded. The dashboard's figure
/// stands in only until then, or if the health call fails, and is graded on
/// the same ladder.
final storeHealthProvider = Provider.autoDispose<StoreHealthView?>((ref) {
  final live = ref.watch(sellerHealthProvider).value;
  if (live != null) {
    int? dimension(String key) {
      for (final d in live.dimensions) {
        if (d.key == key) return d.counted ? d.score?.round() : null;
      }
      return null;
    }

    return StoreHealthView(
      score: live.score.round(),
      band: live.band,
      // The same three Seller Intelligence writes back onto the shop's
      // reputation row, so the bars mean what they always meant.
      fulfillment: dimension('reliability'),
      responsiveness: dimension('responsiveness'),
      quality: dimension('satisfaction'),
    );
  }

  final fallback = ref.watch(
    sellerDashboardNotifierProvider.select((s) => s.data?.storeScore),
  );
  if (fallback == null) return null;
  return StoreHealthView(
    score: fallback.overall,
    band: HealthBand.forScore(fallback.overall),
    fulfillment: fallback.fulfillment,
    responsiveness: fallback.responsiveness,
    quality: fallback.productQuality,
  );
});
