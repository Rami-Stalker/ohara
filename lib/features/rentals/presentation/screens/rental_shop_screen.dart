import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/authorized_media_image.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/services/share_links.dart';
import 'package:ohara/core/shared/services/share_service.dart';
import 'package:ohara/features/chat/domain/entities/chat_start_request.dart';
import 'package:ohara/features/chat/presentation/widgets/message_seller_button.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

/// One rental shop: who they are, how they lend, and the wardrobe.
///
/// The shop's terms are on its page, not buried behind the booking: the
/// deposit, the cleaning days and the late fee are what a renter compares
/// shops on, and finding them only at checkout would read as a trick.
class RentalShopScreen extends ConsumerWidget {
  const RentalShopScreen({super.key, required this.shopId});

  final String shopId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final async = ref.watch(rentalShopProvider(shopId));
    return Scaffold(
      backgroundColor: c.background,
      body: async.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => Scaffold(
          appBar: const OharaAppBar(title: ''),
          body: DsErrorState(
            message: context.l10n.rentalShopLoadError,
            onRetry: () => ref.invalidate(rentalShopProvider(shopId)),
          ),
        ),
        data: (shop) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(rentalShopProvider(shopId)),
          child: _Body(shop: shop),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.shop});

  final RentalShop shop;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final cover = shop.coverUrl ?? shop.logoUrl;
    return CustomScrollView(
      slivers: [
        SliverAppBar(
          pinned: true,
          expandedHeight: 220,
          backgroundColor: c.background,
          flexibleSpace: FlexibleSpaceBar(
            title: Text(
              shop.name,
              style: context.dsText.cardTitle.tint(c.onSurface),
            ),
            background: cover == null
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: context.primaryGradient,
                    ),
                  )
                : AuthorizedMediaImage(
                    url: cover,
                    fallback: ColoredBox(color: c.surfaceVariant),
                  ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(DsSpacing.lg),
          sliver: SliverList.list(
            children: [
              if (!shop.status.isLive)
                Padding(
                  padding: const EdgeInsets.only(bottom: DsSpacing.sm),
                  child: DsBadge(
                    label: l10n.rentalShopDraftPreview,
                    tone: DsBadgeTone.warning,
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        shop.area,
                        shop.governorate,
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: context.dsText.body.tint(c.onSurfaceVariant),
                    ),
                  ),
                  RatingPill(rating: shop.rating, count: shop.reviewsCount),
                ],
              ),
              if (shop.tagline != null) ...[
                DsGaps.vXs,
                Text(
                  shop.tagline!,
                  style: context.dsText.body.tint(c.onSurface),
                ),
              ],
              DsGaps.vSm,
              Wrap(
                spacing: DsSpacing.xs,
                runSpacing: DsSpacing.xxs,
                children: [
                  if (shop.instantBooking)
                    DsBadge(
                      label: l10n.rentalInstant,
                      tone: DsBadgeTone.success,
                    ),
                  if (shop.delivers) DsBadge(label: l10n.rentalDelivers),
                  if (shop.offersAlterations)
                    DsBadge(
                      label: l10n.rentalAlterations,
                      tone: DsBadgeTone.accent,
                    ),
                ],
              ),
              DsGaps.vMd,
              _Actions(shop: shop),
              if (shop.about != null) ...[
                DsGaps.vLg,
                Text(shop.about!, style: context.dsText.body.tint(c.onSurface)),
              ],
              DsGaps.vLg,
              _HowItWorks(shop: shop),
              if (shop.addressLine != null) ...[
                DsGaps.vMd,
                _Location(shop: shop),
              ],
              DsGaps.vLg,
              Text(
                l10n.rentalWardrobe,
                style: context.dsText.sectionTitle.tint(c.onSurface),
              ),
              DsGaps.vSm,
              if (shop.items.isEmpty)
                DsEmptyState(
                  icon: Icons.checkroom_outlined,
                  title: l10n.rentalShopNoPieces,
                  message: l10n.rentalShopNoPiecesBody,
                ),
            ],
          ),
        ),
        if (shop.items.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              DsSpacing.lg,
              0,
              DsSpacing.lg,
              DsSpacing.lg,
            ),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 240,
                mainAxisSpacing: DsSpacing.md,
                crossAxisSpacing: DsSpacing.md,
                childAspectRatio: 0.62,
              ),
              itemCount: shop.items.length,
              itemBuilder: (context, index) {
                final item = shop.items[index];
                return RentalItemCard(
                  item: item,
                  showShop: false,
                  onTap: () =>
                      unawaited(context.push(RoutePaths.rentalItemOf(item.id))),
                );
              },
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            DsSpacing.lg,
            0,
            DsSpacing.lg,
            DsSpacing.xxxl,
          ),
          sliver: SliverToBoxAdapter(child: _Reviews(shopId: shop.id)),
        ),
      ],
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.shop});

  final RentalShop shop;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      children: [
        if (shop.owner != null)
          Expanded(
            child: MessageSellerButton(
              label: l10n.rentalMessageShop,
              variant: DsButtonVariant.tonal,
              request: ChatStartRequest.peer(peerId: shop.owner!.id),
            ),
          ),
        if (shop.phone != null) ...[
          const SizedBox(width: DsSpacing.sm),
          DsIconButton(
            icon: Icons.call_outlined,
            tooltip: l10n.rentalCall,
            variant: DsIconButtonVariant.surface,
            onPressed: () =>
                unawaited(launchUrl(Uri.parse('tel:${shop.phone}'))),
          ),
        ],
        const SizedBox(width: DsSpacing.sm),
        DsIconButton(
          icon: Icons.ios_share_rounded,
          tooltip: l10n.rentalShare,
          variant: DsIconButtonVariant.surface,
          onPressed: () => unawaited(
            ShareService.link(
              context: context,
              url: ShareLinks.rentalShop(shop.slug),
              text: '${shop.name} — ${shop.area}',
              imageUrl: shop.coverUrl ?? shop.logoUrl,
            ),
          ),
        ),
      ],
    );
  }
}

/// The shop's rules in plain words: how far ahead, how long, the cleaning
/// days, cancellation, the counter's days and hours, and its own terms.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks({required this.shop});

  final RentalShop shop;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final closed = shop.closedWeekdays
        .map((d) => RentalLabels.weekday(l10n, d))
        .join('، ');
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: c.primary),
          const SizedBox(width: DsSpacing.sm),
          Expanded(
            child: Text(text, style: context.dsText.body.tint(c.onSurface)),
          ),
        ],
      ),
    );
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.rentalHowItWorks,
            style: context.dsText.cardTitle.tint(c.onSurface),
          ),
          DsGaps.vSm,
          line(
            Icons.event_rounded,
            l10n.rentalRuleLength(shop.minRentalDays, shop.maxRentalDays),
          ),
          line(
            Icons.hourglass_bottom_rounded,
            l10n.rentalRuleLead(shop.leadDays),
          ),
          if (shop.cleaningBufferDays > 0)
            line(
              Icons.dry_cleaning_rounded,
              l10n.rentalRuleCleaning(shop.cleaningBufferDays),
            ),
          line(
            Icons.event_busy_rounded,
            l10n.rentalRuleCancellation(shop.cancellationHours),
          ),
          if (shop.opensAt != null && shop.closesAt != null)
            line(
              Icons.schedule_rounded,
              l10n.rentalRuleHours(shop.opensAt!, shop.closesAt!),
            ),
          if (closed.isNotEmpty)
            line(Icons.door_front_door_outlined, l10n.rentalRuleClosed(closed)),
          if (shop.delivers && shop.deliveryFee != null)
            line(
              Icons.local_shipping_outlined,
              l10n.rentalRuleDelivery(shop.deliveryFee!.format()),
            ),
          if (shop.rentalTerms != null) ...[
            DsGaps.vXs,
            Text(
              l10n.rentalTerms,
              style: context.dsText.tileTitle.semibold.tint(c.onSurface),
            ),
            DsGaps.vXxs,
            Text(
              shop.rentalTerms!,
              style: context.dsText.body.tint(c.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _Location extends StatelessWidget {
  const _Location({required this.shop});

  final RentalShop shop;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final address = [
      shop.addressLine,
      shop.landmark,
      shop.area,
    ].whereType<String>().where((s) => s.isNotEmpty).join('، ');
    final hasPin = shop.latitude != null && shop.longitude != null;
    final query = hasPin
        ? '${shop.latitude},${shop.longitude}'
        : Uri.encodeComponent('$address ${shop.governorate}');
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Row(
        children: [
          Icon(Icons.place_rounded, size: 18, color: c.primary),
          const SizedBox(width: DsSpacing.xs),
          Expanded(
            child: Text(address, style: context.dsText.body.tint(c.onSurface)),
          ),
          DsIconButton(
            icon: Icons.map_outlined,
            tooltip: context.l10n.rentalOpenMap,
            variant: DsIconButtonVariant.surface,
            onPressed: () => unawaited(
              launchUrl(
                Uri.parse(
                  'https://www.google.com/maps/search/?api=1&query=$query',
                ),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Reviews extends ConsumerWidget {
  const _Reviews({required this.shopId});

  final String shopId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(rentalShopReviewsProvider(shopId));
    return async.maybeWhen(
      data: (page) {
        if (page.items.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DsGaps.vLg,
            Text(
              l10n.rentalReviews,
              style: context.dsText.sectionTitle.tint(c.onSurface),
            ),
            DsGaps.vSm,
            for (final review in page.items.take(10)) ...[
              RentalReviewTile(review: review),
              DsGaps.vSm,
            ],
          ],
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}

/// One verified review, with how the size ran and the shop's answer.
class RentalReviewTile extends StatelessWidget {
  const RentalReviewTile({super.key, required this.review, this.onReply});

  final RentalReview review;
  final VoidCallback? onReply;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (var i = 1; i <= 5; i += 1)
                Icon(
                  i <= review.rating
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  size: 16,
                  color: c.warning,
                ),
              const SizedBox(width: DsSpacing.xs),
              Expanded(
                child: Text(
                  review.user?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.caption.semibold.tint(c.onSurface),
                ),
              ),
              DsBadge(
                label: l10n.rentalVerifiedRental,
                tone: DsBadgeTone.success,
              ),
            ],
          ),
          if (review.fit != null) ...[
            DsGaps.vXxs,
            Text(
              l10n.rentalFitWas(RentalLabels.fit(l10n, review.fit!)),
              style: context.dsText.caption.tint(c.primary),
            ),
          ],
          if (review.body != null) ...[
            DsGaps.vXs,
            Text(review.body!, style: context.dsText.body.tint(c.onSurface)),
          ],
          if (review.shopReply != null) ...[
            DsGaps.vSm,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(DsSpacing.sm),
              decoration: BoxDecoration(
                color: c.surfaceVariant,
                borderRadius: DsRadius.borderMd,
              ),
              child: Text(
                l10n.rentalShopReplied(review.shopReply!),
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
            ),
          ],
          if (onReply != null) ...[
            DsGaps.vXs,
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: DsButton(
                label: review.shopReply == null
                    ? l10n.rentalReply
                    : l10n.rentalEditReply,
                size: DsButtonSize.sm,
                isExpanded: false,
                variant: DsButtonVariant.ghost,
                onPressed: onReply,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
