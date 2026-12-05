import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/shared/services/share_service.dart';
import 'package:ohara/core/utils/arabic_numerals.dart';
import 'package:ohara/features/checkout/domain/entities/order.dart';

final class _GiftLinkSource extends BaseRemoteDataSource {
  const _GiftLinkSource(super.dio);

  Future<GiftLink?> load(String orderId) async {
    try {
      return GiftLink.fromJson(
        await getJson(ApiEndpoints.orderGiftLink(orderId)),
      );
    } catch (_) {
      // Not a link gift (404), or offline: the card simply is not shown.
      return null;
    }
  }
}

/// The link for a «هدية برابط» order, or null for any other gift.
final giftLinkProvider = FutureProvider.autoDispose.family<GiftLink?, String>(
  (ref, orderId) => _GiftLinkSource(ref.watch(dioProvider)).load(orderId),
);

/// «هدية برابط» on the order: has she written her address yet, and the
/// button to send the link again. The address itself is never shown here.
class GiftLinkCard extends ConsumerWidget {
  const GiftLinkCard({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(giftLinkProvider(orderId)).value;
    if (link == null) return const SizedBox.shrink();
    final c = context.dsColors;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).languageCode;
    final (icon, color, text) = link.isClaimed
        ? (Icons.check_circle_rounded, c.success, l10n.giftLinkClaimed(link.recipientName))
        : link.isPending
        ? (Icons.hourglass_top_rounded, c.primary, l10n.giftLinkPending(link.recipientName))
        : (Icons.cancel_outlined, c.error, l10n.giftLinkExpired);

    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.lg),
      child: SurfaceCard(
        padding: const EdgeInsets.all(DsSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.link_rounded, color: c.primary),
                DsGaps.hSm,
                Text(
                  l10n.giftLinkTitle,
                  style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                ),
              ],
            ),
            DsGaps.vSm,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color, size: DsSizes.iconSm),
                DsGaps.hXs,
                Expanded(
                  child: Text(
                    text,
                    style: context.dsText.body.tint(c.onSurface),
                  ),
                ),
              ],
            ),
            if (link.isPending) ...[
              DsGaps.vXs,
              Text(
                l10n.giftLinkExpires(
                  toWesternDigits(DateFormat.yMMMd(locale).format(link.expiresAt)),
                ),
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
              DsGaps.vMd,
              PrimaryButton(
                label: l10n.giftLinkShare,
                icon: Icons.share_rounded,
                onPressed: () => ShareService.link(
                  context: context,
                  url: link.url,
                  text: l10n.giftLinkShareText(link.recipientName),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
