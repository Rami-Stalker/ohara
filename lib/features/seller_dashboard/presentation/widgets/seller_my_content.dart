import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/media_decode.dart';
import 'package:ohara/core/media/media_variants.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/social/domain/entities/content.dart';
import 'package:ohara/features/social/presentation/providers/social_providers.dart';

/// «منشوراتي / ريلزاتي» on her own storefront.
///
/// She could publish a post or a reel and then had nowhere to see it again:
/// her public page has the tabs but nothing in her interface led there. This
/// reads `myContentProvider`, so it also shows what is under review or was
/// taken down — which the public page never would.
class SellerMyContent extends ConsumerStatefulWidget {
  const SellerMyContent({super.key});

  @override
  ConsumerState<SellerMyContent> createState() => _SellerMyContentState();
}

class _SellerMyContentState extends ConsumerState<SellerMyContent> {
  ContentFormat _format = ContentFormat.post;

  /// The server's content-type key for each tab.
  static String _wireType(ContentFormat format) =>
      format == ContentFormat.reel ? 'reel' : 'product_post';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = myContentProvider(_wireType(_format));
    final state = ref.watch(provider);
    // The server filters by type; deleted rows are hers to forget.
    final items = [
      for (final item in state.items)
        if (item.status != ContentStatus.deleted) item,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.sellerMyContentTitle, style: context.dsText.sectionTitle),
        DsGaps.vSm,
        Row(
          children: [
            DsChip(
              label: l10n.profilePosts,
              icon: Icons.grid_view_rounded,
              selected: _format == ContentFormat.post,
              onTap: () => setState(() => _format = ContentFormat.post),
            ),
            DsGaps.hSm,
            DsChip(
              label: l10n.profileTabReels,
              icon: Icons.play_circle_rounded,
              selected: _format == ContentFormat.reel,
              onTap: () => setState(() => _format = ContentFormat.reel),
            ),
          ],
        ),
        DsGaps.vMd,
        if (state.isLoading && state.items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(DsSpacing.xl),
            child: DsLoadingIndicator(),
          )
        else if (state.items.isEmpty && state.failure != null)
          DsErrorState(onRetry: () => ref.invalidate(provider))
        else if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: DsSpacing.xl),
            child: Text(
              _format == ContentFormat.reel
                  ? l10n.profileEmptyReels
                  : l10n.profileEmptyPosts,
              textAlign: TextAlign.center,
              style: context.dsText.body.copyWith(
                color: context.dsColors.onSurfaceVariant,
              ),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: DsSpacing.xs,
              crossAxisSpacing: DsSpacing.xs,
              childAspectRatio: _format == ContentFormat.reel ? 9 / 16 : 1,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) =>
                _ContentTile(content: items[index]),
          ),
        if (state.hasNextPage) ...[
          DsGaps.vSm,
          Center(
            child: DsButton(
              label: l10n.showMore,
              variant: DsButtonVariant.tonal,
              size: DsButtonSize.sm,
              onPressed: state.isLoadingMore
                  ? null
                  : () => ref.read(provider.notifier).loadMore(),
            ),
          ),
        ],
      ],
    );
  }
}

class _ContentTile extends StatelessWidget {
  const _ContentTile({required this.content});

  final Content content;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final cover = content.cover;
    final image = cover?.thumbnailUrl ?? cover?.url;
    final pending =
        content.moderationState == ContentModerationState.underReview ||
        content.status == ContentStatus.inReview;
    final removed =
        content.moderationState == ContentModerationState.removed ||
        content.status == ContentStatus.removed ||
        content.status == ContentStatus.rejected;

    return Semantics(
      button: true,
      label: content.caption.isEmpty ? null : content.caption,
      child: GestureDetector(
        onTap: () =>
            unawaited(context.push(RoutePaths.contentDetailOf(content.id))),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DsRadius.sm),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image != null)
                CachedNetworkImage(
                  imageUrl: MediaVariants.thumb(image),
                  memCacheWidth: MediaDecode.widthFor(context, 130),
                  fit: BoxFit.cover,
                  placeholder: (_, _) => ColoredBox(color: c.shimmerBase),
                  errorWidget: (_, _, _) => ColoredBox(color: c.shimmerBase),
                )
              else
                ColoredBox(color: c.shimmerBase),
              if (content.format == ContentFormat.reel)
                const PositionedDirectional(
                  top: DsSpacing.xs,
                  end: DsSpacing.xs,
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: DsColors.onMedia,
                    size: 20,
                  ),
                ),
              if (pending || removed)
                PositionedDirectional(
                  bottom: DsSpacing.xs,
                  start: DsSpacing.xs,
                  end: DsSpacing.xs,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DsSpacing.xs,
                      vertical: DsSpacing.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: (removed ? c.error : c.warning).withValues(
                        alpha: 0.9,
                      ),
                      borderRadius: BorderRadius.circular(DsRadius.xs),
                    ),
                    child: Text(
                      removed
                          ? context.l10n.sellerContentRemoved
                          : context.l10n.contentUnderReview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: context.dsText.micro.copyWith(
                        color: DsColors.onMedia,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
