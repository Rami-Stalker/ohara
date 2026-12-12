import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/media_asset.dart';
import 'package:ohara/core/media/media_decode.dart';
import 'package:ohara/core/media/media_providers.dart';
import 'package:ohara/core/media/media_variants.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/seller_dashboard/domain/entities/seller_store_info.dart';
import 'package:ohara/features/seller_dashboard/presentation/providers/seller_dashboard_provider.dart';
import 'package:ohara/features/social/domain/repositories/social_repository.dart';
import 'package:ohara/features/social/presentation/open_stories.dart';
import 'package:ohara/features/social/presentation/providers/social_providers.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// Cover image + logo + store name + verification + description + edit CTA.
class SellerStoreHeader extends ConsumerWidget {
  const SellerStoreHeader({super.key});

  static const double _coverHeight = 200;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sellerDashboardNotifierProvider);

    if (state.isInitialLoading) {
      return SliverToBoxAdapter(
        child: DsShimmer(
          child: Column(
            children: [
              DsSkeleton.box(height: _coverHeight, borderRadius: 0.0),
              // Clears the status bar and the floating chrome above.
              const SizedBox(height: DsSizes.appBarHeight),
              Center(child: DsSkeleton.line(width: 160)),
              const SizedBox(height: DsSpacing.xs),
              Center(child: DsSkeleton.line(width: 240)),
            ],
          ),
        ),
      );
    }

    final store = state.data?.storeInfo;
    if (store == null) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }

    return SliverToBoxAdapter(
      child: _StoreHeaderBody(store: store).animate().fadeIn(duration: 400.ms),
    );
  }
}

class _StoreHeaderBody extends StatelessWidget {
  const _StoreHeaderBody({required this.store});

  final SellerStoreInfo store;

  @override
  Widget build(BuildContext context) {
    final palette = context.atelier;
    final l10n = context.l10n;
    final topPad = MediaQuery.paddingOf(context).top;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Cover image.
        SizedBox(
          height: SellerStoreHeader._coverHeight + topPad,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CachedNetworkImage(
                imageUrl: MediaVariants.at(
                  store.coverUrl,
                  MediaVariants.medium,
                ),
                memCacheWidth: MediaDecode.widthFor(
                  context,
                  MediaQuery.sizeOf(context).width,
                ),
                fit: BoxFit.cover,
                placeholder: (_, _) =>
                    ColoredBox(color: context.dsColors.shimmerBase),
                errorWidget: (_, _, _) => DecoratedBox(
                  decoration: BoxDecoration(gradient: palette.headerGradient),
                ),
              ),
              // Gradient scrim.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      palette.background.withValues(alpha: 0.86),
                    ],
                    stops: const [0.5, 1.0],
                  ),
                ),
              ),
              // Top actions.
              PositionedDirectional(
                top: topPad + DsSpacing.sm,
                end: DsSpacing.md,
                child: const _CoverActions(),
              ),
              // «غيّري الغلاف» — the box above her logo was empty with no way
              // to fill it.
              PositionedDirectional(
                bottom: DsSpacing.md,
                end: DsSpacing.md,
                child: _ChangeCoverButton(hasCover: store.coverUrl.isNotEmpty),
              ),
            ],
          ),
        ),

        // Logo avatar (overlapping cover).
        Positioned(
          top: SellerStoreHeader._coverHeight + topPad - 44,
          left: 0,
          right: 0,
          child: Center(child: _StoreLogo(logoUrl: store.logoUrl)),
        ),

        // Content below logo.
        Padding(
          padding: EdgeInsets.only(
            top: SellerStoreHeader._coverHeight + topPad + DsSpacing.huge,
          ),
          child: Column(
            children: [
              // Store name + verified badge.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        store.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: context.dsText.screenTitle.copyWith(
                          fontFamily: DsTypography.fontFamilyDisplay,
                          fontFamilyFallback: DsTypography.displayFallback,
                          fontWeight: DsTypography.bold,
                          color: palette.ink,
                        ),
                      ),
                    ),
                    if (store.isVerified)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: DsSpacing.xs,
                        ),
                        child: Icon(
                          Icons.verified_rounded,
                          size: 20,
                          color: context.dsColors.secondary,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: DsSpacing.xxs),
              // Tagline.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: DsSpacing.xxl),
                child: Text(
                  store.tagline,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.cardSubtitle.copyWith(
                    color: palette.muted,
                  ),
                ),
              ),
              const SizedBox(height: DsSpacing.md),
              // Subscription badge.
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: DsSpacing.md,
                  vertical: DsSpacing.xxs + DsSpacing.xxxs,
                ),
                decoration: BoxDecoration(
                  gradient: palette.goldGradient,
                  borderRadius: DsRadius.borderFull,
                ),
                child: Text(
                  _planLabel(l10n, store.subscriptionPlan),
                  // Deep gold ink on the champagne wash, fixed in both
                  // themes because the badge's ground is a brand gradient.
                  style: context.dsText.badge.tint(DsColors.onChampagne),
                ),
              ),
              const SizedBox(height: DsSpacing.lg),
              // Edit store button.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
                child: OutlinedButton.icon(
                  onPressed: () => context.push(RoutePaths.editProfile),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(l10n.sellerEditStore),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 44),
                    foregroundColor: palette.primary,
                    side: BorderSide(
                      color: palette.primary.withValues(alpha: 0.4),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: DsRadius.borderLg,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: DsSpacing.xs),
              // «شوفي متجركِ متل الزبونة» — her page as a customer sees it.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
                child: TextButton.icon(
                  onPressed: () => context.push(
                    '${RoutePaths.userProfileOf(store.id)}?preview=1',
                  ),
                  icon: const Icon(Icons.visibility_outlined, size: 16),
                  label: Text(l10n.sellerPreviewAsCustomer),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(double.infinity, 40),
                    foregroundColor: palette.primary,
                  ),
                ),
              ),
              const SizedBox(height: DsSpacing.xl),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChangeCoverButton extends ConsumerStatefulWidget {
  const _ChangeCoverButton({required this.hasCover});

  final bool hasCover;

  @override
  ConsumerState<_ChangeCoverButton> createState() => _ChangeCoverButtonState();
}

class _ChangeCoverButtonState extends ConsumerState<_ChangeCoverButton> {
  bool _busy = false;

  Future<void> _change() async {
    final l10n = context.l10n;
    final uploader = ref.read(mediaUploadServiceProvider);
    final picked = await uploader.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final asset = await uploader.upload(
        picked,
        purpose: MediaPurpose.storeLogo,
      );
      await ref
          .read(dioProvider)
          .patch<dynamic>(ApiEndpoints.usersMe, data: {'cover_url': asset.url});
      await ref.read(sellerDashboardNotifierProvider.notifier).refresh();
      if (mounted) {
        DsSnackbar.show(
          context,
          message: l10n.sellerCoverUpdated,
          type: DsSnackbarType.success,
        );
      }
    } catch (_) {
      if (mounted) {
        DsSnackbar.show(
          context,
          message: l10n.sellerCoverFailed,
          type: DsSnackbarType.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Material(
      color: Colors.black.withValues(alpha: 0.45),
      borderRadius: DsRadius.borderFull,
      child: InkWell(
        borderRadius: DsRadius.borderFull,
        onTap: _busy ? null : _change,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DsSpacing.md,
            vertical: DsSpacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              else
                const Icon(
                  Icons.photo_camera_outlined,
                  size: 16,
                  color: Colors.white,
                ),
              const SizedBox(width: DsSpacing.xs),
              Text(
                widget.hasCover ? l10n.sellerCoverChange : l10n.sellerCoverAdd,
                style: context.dsText.labelStrong.tint(Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverActions extends StatelessWidget {
  const _CoverActions();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _GlassIconButton(
          tooltip: context.l10n.notifications,
          icon: Icons.notifications_none_rounded,
          onTap: () => context.push(RoutePaths.notifications),
        ),
        const SizedBox(width: DsSpacing.xs),
        _GlassIconButton(
          tooltip: context.l10n.settings,
          icon: Icons.settings_outlined,
          onTap: () => context.push(RoutePaths.settings),
        ),
      ],
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;

  /// Required: this is a bare `GestureDetector` around an icon, so without a
  /// label it is invisible to a screen reader rather than merely unclear.
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      // `Tooltip` alone would not do here: this is a `GestureDetector`, not a
      // button widget, so nothing declares it tappable to a screen reader.
      // `Semantics(button: true)` is what makes it announce as one at all.
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: DsRadius.borderMd,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: DsColors.onMedia.withValues(alpha: 0.2),
                borderRadius: DsRadius.borderMd,
                border: Border.all(
                  color: DsColors.onMedia.withValues(alpha: 0.3),
                ),
              ),
              child: Icon(icon, color: DsColors.onMedia, size: 20),
            ),
          ),
        ),
      ),
    );
  }
}

/// The plan in her language. The server sends the level's name in English
/// («Premium»); shown through the template it read «باقة Premium».
String _planLabel(AppLocalizations l10n, String plan) =>
    switch (plan.toUpperCase()) {
      'BASIC' => l10n.sellerPlanBasic,
      'VERIFIED' => l10n.sellerPlanVerified,
      'PREMIUM' => l10n.sellerPlanPremium,
      _ => l10n.sellerPlanBadge(plan),
    };

/// The boutique's logo, ringed and tappable while she has a live story.
///
/// Her own page used to draw the logo as a plain picture: she posted a story,
/// tapped her portrait, and nothing opened.
class _StoreLogo extends ConsumerWidget {
  const _StoreLogo({required this.logoUrl});

  final String logoUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.atelier;
    final me = ref.watch(authNotifierProvider.select((s) => s.user?.id));
    final groups = me == null
        ? const <StoryGroup>[]
        : ref.watch(userStoriesProvider(me)).value ?? const [];
    final hasStory = groups.isNotEmpty;

    final logo = Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: hasStory ? context.storyRingGradient : palette.goldGradient,
        boxShadow: palette.shadow,
      ),
      padding: EdgeInsets.all(hasStory ? DsSpacing.xs : DsSpacing.xxs),
      child: ClipOval(
        child: CachedNetworkImage(
          imageUrl: MediaVariants.thumb(logoUrl),
          memCacheWidth: MediaDecode.widthFor(context, 88),
          fit: BoxFit.cover,
          placeholder: (_, _) =>
              ColoredBox(color: context.dsColors.shimmerBase),
          errorWidget: (_, _, _) => ColoredBox(
            color: palette.primarySoft,
            child: Icon(
              Icons.storefront_rounded,
              color: palette.primary,
              size: 38,
            ),
          ),
        ),
      ),
    );

    if (!hasStory) return logo;
    return Semantics(
      button: true,
      label: context.l10n.createStory,
      child: GestureDetector(
        onTap: () => openStoryGroups(context, groups),
        child: logo,
      ),
    );
  }
}
