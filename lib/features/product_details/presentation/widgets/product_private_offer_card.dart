import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/checkout/presentation/providers/applied_coupon_provider.dart';

/// A «عرض خاص» a boutique sent her in a conversation, on one piece.
class PrivateOffer {
  const PrivateOffer({
    required this.code,
    required this.discountPercent,
    required this.expiresAt,
  });

  final String code;
  final double discountPercent;
  final DateTime expiresAt;
}

/// Her live private offer on a product, or null. Read from the server, so the
/// page shows it however she reached the piece — not only from the chat card.
final privateOfferProvider = FutureProvider.autoDispose
    .family<PrivateOffer?, String>((ref, productId) async {
      if (!ref.watch(authNotifierProvider.select((s) => s.isAuthenticated))) {
        return null;
      }
      try {
        final response = await ref
            .read(dioProvider)
            .get<Map<String, dynamic>>('/chats/offers/products/$productId');
        final raw = response.data?['offer'];
        if (raw is! Map<String, dynamic>) return null;
        final expires = DateTime.tryParse(raw['expires_at'] as String? ?? '');
        final code = raw['code'] as String?;
        if (expires == null || code == null) return null;
        return PrivateOffer(
          code: code,
          discountPercent: (raw['discount_percent'] as num?)?.toDouble() ?? 0,
          expiresAt: expires.toLocal(),
        );
      } catch (_) {
        // A missing offer must never break the product page.
        return null;
      }
    });

/// «عندكِ عرض خاص» — under the price, with what she will pay. Hides itself
/// when she has none. While shown, checkout is primed with the code.
class ProductPrivateOfferCard extends ConsumerWidget {
  const ProductPrivateOfferCard({
    super.key,
    required this.productId,
    required this.price,
  });

  final String productId;
  final Money? price;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(privateOfferProvider(productId), (_, next) {
      final offer = next.value;
      if (offer != null) {
        ref.read(pendingOfferCodeProvider.notifier).state = offer.code;
      }
    });
    final offer = ref.watch(privateOfferProvider(productId)).value;
    if (offer == null || offer.expiresAt.isBefore(DateTime.now())) {
      return const SizedBox.shrink();
    }

    final l10n = context.l10n;
    final c = context.dsColors;
    final base = price;
    final after = base == null
        ? null
        : Money(
            raw: (base.approximateValue * (1 - offer.discountPercent / 100))
                .toStringAsFixed(base.currency.fractionDigits),
            currency: base.currency,
          );
    final percent = offer.discountPercent % 1 == 0
        ? offer.discountPercent.toInt().toString()
        : offer.discountPercent.toStringAsFixed(1);

    return Padding(
      padding: const EdgeInsets.only(top: DsSpacing.sm),
      child: Container(
        padding: const EdgeInsets.all(DsSpacing.md),
        decoration: BoxDecoration(
          color: c.primaryContainer,
          borderRadius: DsRadius.borderXxl,
          border: Border.all(color: c.primary.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.local_offer_rounded, color: c.primary),
            DsGaps.hSm,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.productPrivateOfferTitle,
                    style: context.dsText.labelStrong,
                  ),
                  DsGaps.vXxs,
                  Text(
                    l10n.productPrivateOfferBody(
                      percent,
                      after?.format() ?? '—',
                    ),
                    style: context.dsText.body,
                  ),
                  DsGaps.vXxs,
                  Text(
                    l10n.productPrivateOfferEnds(
                      formatScheduleTime(l10n, offer.expiresAt),
                    ),
                    style: context.dsText.caption.tint(c.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
