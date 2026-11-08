import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';

import 'package:ohara/core/config/app_env.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «قيّمي التطبيق» — the store's own rating sheet, asked at a happy moment.
///
/// Both stores ration this sheet themselves (Apple shows it at most three
/// times a year) and never say whether it appeared, so it is spent only when
/// she has just shown she is pleased: a four- or five-star review of a piece
/// she received. Never after a complaint, a cancellation or a refund, and at
/// most once every [cooldown] from our side.
class StoreReview {
  StoreReview([InAppReview? review]) : _review = review ?? InAppReview.instance;

  final InAppReview _review;

  static const Duration cooldown = Duration(days: 120);
  static const _askedAtKey = 'store_review_asked_at';

  /// Whether «قيّمي التطبيق» has a listing to open on this build.
  static bool get canOpenListing {
    if (kIsWeb) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => AppEnv.iosAppStoreId.isNotEmpty,
      TargetPlatform.android => AppEnv.playStoreListed,
      _ => false,
    };
  }

  /// After a review: asks the store when she was pleased and it has not been
  /// asked recently. Fails silently — this must never interrupt anything.
  Future<void> afterReview({required int stars}) async {
    if (stars < 4 || kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(_askedAtKey);
      if (last != null &&
          DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(last)) <
              cooldown) {
        return;
      }
      if (!await _review.isAvailable()) return;
      await prefs.setInt(_askedAtKey, DateTime.now().millisecondsSinceEpoch);
      await _review.requestReview();
    } catch (_) {
      // No store on this build, or the platform declined: nothing to do.
    }
  }

  /// The row in settings: always opens the listing, where she can write a
  /// review of her own, rather than the rationed sheet.
  Future<void> openListing() async {
    try {
      await _review.openStoreListing(appStoreId: AppEnv.iosAppStoreId);
    } catch (_) {}
  }
}
