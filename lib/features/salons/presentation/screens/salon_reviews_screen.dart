import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/salons/domain/entities/salon.dart';
import 'package:ohara/features/salons/presentation/providers/salons_providers.dart';

/// «التقييمات» in the salon app: what clients said after a visit, and the
/// salon's answer under each — the reply endpoint existed and nothing called
/// it, so a salon could not answer a single review.
class SalonReviewsScreen extends StatelessWidget {
  const SalonReviewsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: context.dsColors.background,
        appBar: OharaAppBar(
          title: l10n.salonReviewsTitle,
          showBack: false,
          bottom: TabBar(
            tabs: [
              Tab(text: l10n.rentalReviewsUnanswered),
              Tab(text: l10n.rentalReviewsAll),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_List(unanswered: true), _List(unanswered: false)],
        ),
      ),
    );
  }
}

class _List extends ConsumerWidget {
  const _List({required this.unanswered});

  final bool unanswered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(salonOwnReviewsProvider(unanswered));
    return async.when(
      loading: () => const Center(child: DsLoadingIndicator()),
      error: (_, _) => DsErrorState(
        message: l10n.salonWorkspaceLoadError,
        onRetry: () => ref.invalidate(salonOwnReviewsProvider(unanswered)),
      ),
      data: (page) => RefreshIndicator(
        onRefresh: () async =>
            ref.invalidate(salonOwnReviewsProvider(unanswered)),
        child: page.items.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: DsSpacing.xxxl),
                  DsEmptyState(
                    icon: Icons.reviews_outlined,
                    title: unanswered
                        ? l10n.rentalReviewsAllAnswered
                        : l10n.rentalReviewsNone,
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.all(DsSpacing.lg),
                itemCount: page.items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: DsSpacing.sm),
                itemBuilder: (context, index) =>
                    _Tile(review: page.items[index]),
              ),
      ),
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile({required this.review});

  final SalonReview review;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
            ],
          ),
          if ((review.body ?? '').isNotEmpty) ...[
            DsGaps.vXs,
            Text(review.body!, style: context.dsText.body.tint(c.onSurface)),
          ],
          if ((review.salonReply ?? '').isNotEmpty) ...[
            DsGaps.vSm,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(DsSpacing.sm),
              decoration: BoxDecoration(
                color: c.surfaceVariant,
                borderRadius: DsRadius.borderMd,
              ),
              child: Text(
                review.salonReply!,
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
            ),
          ],
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DsButton(
              label: (review.salonReply ?? '').isEmpty
                  ? l10n.rentalReply
                  : l10n.rentalEditReply,
              size: DsButtonSize.sm,
              isExpanded: false,
              variant: DsButtonVariant.ghost,
              onPressed: () => unawaited(_reply(context, ref)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _reply(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final body = await DsDialog.prompt(
      context,
      title: l10n.rentalReply,
      initialValue: review.salonReply,
      hintText: l10n.rentalReplyHint,
      maxLines: 4,
      maxLength: 1000,
    );
    if (body == null || body.trim().isEmpty || !context.mounted) return;
    try {
      await ref
          .read(salonOwnerActionsProvider)
          .replyToReview(review.id, body.trim());
      if (context.mounted) DsSnackbar.success(context, l10n.rentalSaved);
    } on AppException catch (error) {
      if (context.mounted) DsSnackbar.error(context, error.message);
    }
  }
}
