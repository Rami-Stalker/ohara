import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/chat/domain/entities/chat_message_entity.dart';
import 'package:ohara/features/checkout/presentation/providers/applied_coupon_provider.dart';

/// «عرض خاص» — a boutique's private discount, drawn as a ticket under the
/// piece it is for.
///
/// The customer gets one action: «اطلبيها بالعرض». It opens the piece (where
/// she picks her size and adds it to her basket) and hands the code to
/// checkout, which fills it in for her; the code is also copied, in case she
/// pays from somewhere else. The server decides at checkout whether it still
/// holds — her own, this piece, once, in time.
class ChatOfferCard extends ConsumerWidget {
  const ChatOfferCard({
    super.key,
    required this.offer,
    required this.isMe,
    this.productId,
  });

  final ChatOfferRef offer;

  /// Hers to send (the boutique's side): no action, only the record.
  final bool isMe;
  final String? productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    final expired = offer.isExpiredAt(DateTime.now());
    final accent = expired ? colors.onSurfaceVariant : colors.primary;

    return Align(
      alignment: isMe
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: DsSizes.maxFormWidth * 0.7),
        child: Container(
          padding: const EdgeInsets.all(DsSpacing.md),
          decoration: BoxDecoration(
            color: expired
                ? colors.surfaceVariant
                : colors.primaryContainer.withValues(alpha: 0.7),
            borderRadius: DsRadius.borderLg,
            border: Border.all(color: accent.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.local_offer_rounded,
                    size: DsSizes.iconSm,
                    color: accent,
                  ),
                  DsGaps.hXs,
                  Flexible(
                    child: Text(
                      isMe ? l10n.chatOfferSentTitle : l10n.chatOfferTitle,
                      style: context.dsText.captionStrong.tint(accent),
                    ),
                  ),
                ],
              ),
              DsGaps.vXs,
              Text(
                l10n.chatOfferDiscount(offer.discountPercent),
                style: context.dsText.sectionTitle.bold.tint(accent),
              ),
              DsGaps.vXxs,
              Text(
                expired
                    ? l10n.chatOfferExpired
                    : l10n.chatOfferEnds(
                        formatScheduleTime(l10n, offer.expiresAt),
                      ),
                style: context.dsText.caption.tint(colors.onSurfaceVariant),
              ),
              DsGaps.vXxs,
              SelectableText(
                l10n.chatOfferCode(offer.code),
                style: context.dsText.caption.tint(colors.onSurfaceVariant),
              ),
              if (!isMe && !expired && productId != null) ...[
                DsGaps.vSm,
                DsButton(
                  label: l10n.chatOfferBuy,
                  icon: Icons.shopping_bag_outlined,
                  size: DsButtonSize.sm,
                  isExpanded: false,
                  onPressed: () => _buy(context, ref),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _buy(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    ref.read(pendingOfferCodeProvider.notifier).state = offer.code;
    // A convenience for paying elsewhere — checkout already has the code —
    // so it is not waited on: a slow or missing clipboard is no reason to
    // keep her from the piece.
    unawaited(
      Clipboard.setData(
        ClipboardData(text: offer.code),
      ).catchError((Object _) {}),
    );
    DsSnackbar.show(
      context,
      message: l10n.chatOfferCodeReady,
      type: DsSnackbarType.success,
    );
    await context.push(RoutePaths.productDetailsOf(productId!));
  }
}
