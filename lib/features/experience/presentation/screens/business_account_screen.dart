import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/core/shared/services/share_links.dart';
import 'package:ohara/core/shared/services/share_service.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/salons/presentation/providers/salons_providers.dart';

/// «حسابي» in the salon app and the rental shop app.
///
/// The business — its page, its link, its details — and then the account
/// that runs it: messages, notifications, settings, the application, signing
/// out. Deliberately not the boutique's store profile: a salon has no payouts,
/// no shipping and no catalogue, and offering those screens to it was the
/// whole reason it needed an app of its own.
class BusinessAccountScreen extends ConsumerWidget {
  const BusinessAccountScreen({super.key, required this.kind});

  final BusinessKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final user = ref.watch(authNotifierProvider.select((s) => s.user));
    final isSalon = kind == BusinessKind.salon;

    // The business's own identity, from whichever side this app runs.
    final ({String name, String? slug, bool live})? business = isSalon
        ? ref
              .watch(mySalonProvider)
              .value
              .let(
                (s) => (name: s.name, slug: s.slug, live: s.status.isLive),
              )
        : ref
              .watch(myRentalShopProvider)
              .value
              .let(
                (s) => (name: s.name, slug: s.slug, live: s.status.isLive),
              );

    Widget tile(
      IconData icon,
      String title,
      VoidCallback onTap, {
      String? subtitle,
    }) => SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Row(
        children: [
          Icon(icon, color: c.primary),
          const SizedBox(width: DsSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: context.dsText.caption.tint(c.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          Icon(
            Icons.arrow_forward_ios_rounded,
            size: 14,
            color: c.onSurfaceVariant,
          ),
        ],
      ),
    );

    final editPath = isSalon
        ? RoutePaths.salonEditor
        : RoutePaths.rentalShopEditor;
    final verified = user?.sellerVerifiedAt != null;

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.businessAccount, showBack: false),
      body: ListView(
        padding: const EdgeInsets.all(DsSpacing.lg),
        children: [
          SurfaceCard(
            padding: const EdgeInsets.all(DsSpacing.md),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: c.primary.withValues(alpha: 0.12),
                  child: Icon(
                    isSalon
                        ? Icons.content_cut_rounded
                        : Icons.checkroom_rounded,
                    color: c.primary,
                  ),
                ),
                const SizedBox(width: DsSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        business?.name ?? user?.name ?? '',
                        style: context.dsText.cardTitle.tint(c.onSurface),
                      ),
                      Text(
                        isSalon
                            ? l10n.businessKindSalon
                            : l10n.businessKindRental,
                        style: context.dsText.caption.tint(c.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                DsBadge(
                  label: verified
                      ? l10n.businessApproved
                      : l10n.businessPendingApproval,
                  tone: verified ? DsBadgeTone.success : DsBadgeTone.warning,
                ),
              ],
            ),
          ),
          if (!verified) ...[
            DsGaps.vSm,
            Text(
              l10n.businessPendingBody,
              style: context.dsText.caption.tint(c.onSurfaceVariant),
            ),
          ],
          DsGaps.vLg,
          tile(
            Icons.storefront_outlined,
            isSalon ? l10n.businessEditSalon : l10n.businessEditShop,
            () => unawaited(context.push(editPath)),
          ),
          if (isSalon) ...[
            DsGaps.vSm,
            tile(
              Icons.schedule_rounded,
              l10n.salonWorkingHours,
              () => unawaited(context.push(RoutePaths.salonHoursEditor)),
            ),
          ],
          if (business?.slug != null) ...[
            DsGaps.vSm,
            tile(
              Icons.visibility_outlined,
              l10n.businessPreview,
              () => unawaited(
                context.push(
                  isSalon
                      ? RoutePaths.salonOf(business!.slug!)
                      : RoutePaths.rentalShopOf(business!.slug!),
                ),
              ),
            ),
            if (business!.live) ...[
              DsGaps.vSm,
              tile(
                Icons.ios_share_rounded,
                l10n.businessShareLink,
                () => unawaited(
                  ShareService.link(
                    context: context,
                    url: isSalon
                        ? ShareLinks.salon(business.slug!)
                        : ShareLinks.rentalShop(business.slug!),
                    text: business.name,
                  ),
                ),
                subtitle: l10n.businessShareLinkHelp,
              ),
            ],
          ],
          DsGaps.vLg,
          tile(
            Icons.chat_bubble_outline_rounded,
            l10n.businessMessages,
            () => unawaited(context.push(RoutePaths.chats)),
          ),
          DsGaps.vSm,
          tile(
            Icons.notifications_none_rounded,
            l10n.businessNotifications,
            () => unawaited(context.push(RoutePaths.notifications)),
          ),
          DsGaps.vSm,
          tile(
            Icons.badge_outlined,
            l10n.businessApplication,
            () => unawaited(context.push(RoutePaths.sellerVerification)),
          ),
          DsGaps.vSm,
          tile(
            Icons.settings_outlined,
            l10n.businessSettings,
            () => unawaited(context.push(RoutePaths.settings)),
          ),
          DsGaps.vLg,
          DsButton(
            label: l10n.businessSignOut,
            icon: Icons.logout_rounded,
            variant: DsButtonVariant.ghost,
            onPressed: () =>
                unawaited(ref.read(authNotifierProvider.notifier).logout()),
          ),
        ],
      ),
    );
  }
}

extension<T> on T? {
  R? let<R>(R? Function(T value) fn) {
    final value = this;
    return value == null ? null : fn(value);
  }
}
