import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/stories/domain/entities/sticker_results.dart';
import 'package:ohara/features/stories/presentation/providers/stories_providers.dart';

/// The author's view of her story's stickers: each poll's tally and who
/// voted what, every question she was asked, and how many want reminding.
class StickerResultsSheet extends ConsumerWidget {
  const StickerResultsSheet({super.key, required this.storyId});

  final String storyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(storyStickerResultsProvider(storyId));
    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(DsSpacing.xl),
        child: Center(child: DsLoadingIndicator()),
      ),
      error: (_, _) => DsErrorState(
        message: context.l10n.storyStickerFailed,
        onRetry: () => ref.invalidate(storyStickerResultsProvider(storyId)),
      ),
      data: (results) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final result in results) ...[
            _ResultCard(result: result),
            DsGaps.vMd,
          ],
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});

  final StickerResults result;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final (icon, kindLabel) = switch (result.kind) {
      'poll' => (Icons.poll_outlined, l10n.storyStickerPoll),
      'question' => (Icons.question_answer_outlined, l10n.storyStickerQuestion),
      _ => (Icons.timer_outlined, l10n.storyStickerCountdown),
    };

    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, color: c.primary, size: DsSizes.iconSm),
              DsGaps.hXs,
              Text(kindLabel, style: context.dsText.caption.tint(c.primary)),
            ],
          ),
          DsGaps.vXs,
          Text(
            result.title,
            style: context.dsText.tileTitle.semibold.tint(c.onSurface),
          ),
          DsGaps.vSm,
          ...switch (result.kind) {
            'poll' => [
              for (final (index, option) in result.options.indexed) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        option,
                        style: context.dsText.body.tint(c.onSurface),
                      ),
                    ),
                    Text(
                      '${index < result.percentages.length ? result.percentages[index] : 0}%',
                      style: context.dsText.body.semibold.tint(c.onSurface),
                    ),
                  ],
                ),
                DsGaps.vXxs,
                DsMeter(
                  value: index < result.percentages.length
                      ? result.percentages[index] / 100
                      : 0,
                  color: c.primary,
                  semanticLabel: option,
                ),
                DsGaps.vXs,
              ],
              Text(
                l10n.storyStickerVotes(result.totalVotes),
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
              for (final voter in result.voters.take(20))
                _PersonLine(
                  name: voter.user.name,
                  imageUrl: voter.user.imageUrl,
                  detail: voter.optionIndex < result.options.length
                      ? result.options[voter.optionIndex]
                      : '',
                ),
            ],
            'question' => result.answers.isEmpty
                ? [
                    Text(
                      l10n.storyStickerNoAnswers,
                      style: context.dsText.caption.tint(c.onSurfaceVariant),
                    ),
                  ]
                : [
                    for (final answer in result.answers)
                      _PersonLine(
                        name: answer.user.name,
                        imageUrl: answer.user.imageUrl,
                        detail: answer.text,
                      ),
                  ],
            _ => [
              Text(
                l10n.storyStickerRemindersCount(result.remindersCount),
                style: context.dsText.body.tint(c.onSurface),
              ),
            ],
          },
        ],
      ),
    );
  }
}

class _PersonLine extends StatelessWidget {
  const _PersonLine({required this.name, required this.detail, this.imageUrl});

  final String name;
  final String? imageUrl;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Padding(
      padding: const EdgeInsets.only(top: DsSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DsAvatar(imageUrl: imageUrl, name: name, size: 32),
          DsGaps.hSm,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: context.dsText.caption.semibold.tint(c.onSurface)),
                Text(detail, style: context.dsText.body.tint(c.onSurface)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
