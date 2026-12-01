import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/live/data/live_remote_datasource.dart';
import 'package:ohara/features/live/presentation/live_providers.dart';
import 'package:ohara/features/live/presentation/widgets/live_thumb.dart';

/// «بث مباشر» — what is on now, then what is coming with «ذكّريني».
class LiveFeedScreen extends ConsumerWidget {
  const LiveFeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final feed = ref.watch(liveFeedProvider);
    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.liveTitle),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(liveFeedProvider.future),
        child: feed.when(
          loading: () => const Center(child: DsLoadingIndicator()),
          error: (_, _) => DsErrorState(
            message: l10n.liveLoadFailed,
            onRetry: () => ref.invalidate(liveFeedProvider),
          ),
          data: (streams) {
            if (streams.isEmpty) {
              return ListView(
                children: [
                  DsEmptyState(
                    icon: Icons.videocam_outlined,
                    title: l10n.liveEmptyTitle,
                    message: l10n.liveEmptyMessage,
                  ),
                ],
              );
            }
            final now = streams.where((s) => s.isLive).toList();
            final soon = streams.where((s) => !s.isLive).toList();
            return ListView(
              padding: const EdgeInsets.all(DsSpacing.md),
              children: [
                if (now.isNotEmpty) ...[
                  _Heading(l10n.liveNowSection),
                  for (final stream in now) LiveStreamTile(stream: stream),
                ],
                if (soon.isNotEmpty) ...[
                  _Heading(l10n.liveSoonSection),
                  for (final stream in soon) LiveStreamTile(stream: stream),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: DsSpacing.xs),
    child: Text(
      text,
      style: context.dsText.sectionTitle.tint(context.dsColors.onSurface),
    ),
  );
}

/// One stream on the feed: tapping it opens the stream.
class LiveStreamTile extends ConsumerWidget {
  const LiveStreamTile({super.key, required this.stream});

  final LiveStream stream;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final when = stream.scheduledAt;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.sm),
      child: SurfaceCard(
        padding: const EdgeInsets.all(DsSpacing.sm),
        onTap: () => context.push(RoutePaths.liveStreamOf(stream.id)),
        child: Row(
          children: [
            LiveThumb(url: stream.cardImage, size: DsSizes.thumbLg),
            DsGaps.hSm,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (stream.isLive)
                    LiveBadge(label: l10n.liveBadge)
                  else if (when != null)
                    Text(
                      formatScheduleTime(l10n, when),
                      style: context.dsText.captionStrong.tint(c.primary),
                    ),
                  DsGaps.vXxs,
                  Text(
                    stream.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.dsText.cardTitle.tint(c.onSurface),
                  ),
                  DsGaps.vXxxs,
                  Text(
                    stream.sellerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.dsText.caption.tint(c.onSurfaceVariant),
                  ),
                  if (stream.liveOffer case final offer?)
                    Padding(
                      padding: const EdgeInsets.only(top: DsSpacing.xxs),
                      child: DsBadge(
                        label: l10n.liveOfferBadge(offer.discountPercent),
                        tone: DsBadgeTone.success,
                      ),
                    ),
                ],
              ),
            ),
            if (!stream.isLive && !stream.isMine) _RemindButton(stream: stream),
          ],
        ),
      ),
    );
  }
}

class _RemindButton extends ConsumerWidget {
  const _RemindButton({required this.stream});

  final LiveStream stream;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return DsIconButton(
      icon: stream.reminded
          ? Icons.notifications_active_rounded
          : Icons.notifications_none_rounded,
      tooltip: stream.reminded ? l10n.liveReminded : l10n.liveRemindMe,
      onPressed: () => toggleLiveReminder(context, ref, stream.id),
    );
  }
}

/// «ذكّريني» — shared by the feed and the stream screen.
Future<void> toggleLiveReminder(
  BuildContext context,
  WidgetRef ref,
  String streamId,
) async {
  final l10n = context.l10n;
  if (!ref.read(authNotifierProvider).isAuthenticated) {
    DsSnackbar.error(context, l10n.liveSignIn);
    return;
  }
  try {
    final on = await ref.read(liveDataSourceProvider).toggleReminder(streamId);
    ref.invalidate(liveFeedProvider);
    if (context.mounted) {
      DsSnackbar.success(
        context,
        on ? l10n.liveReminderOn : l10n.liveReminderOff,
      );
    }
  } catch (error) {
    if (context.mounted) {
      DsSnackbar.error(
        context,
        error is AppException ? error.message : l10n.liveActionFailed,
      );
    }
  }
}
