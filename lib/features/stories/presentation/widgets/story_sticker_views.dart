import 'dart:async';

import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/shared/entities/story_sticker.dart';

/// Sends one sticker response and returns the sticker as the server now sees
/// it, or null if it failed.
typedef StickerResponder =
    Future<StorySticker?> Function(String stickerId, Map<String, dynamic> body);

/// Every sticker on a frame, placed where the author put it.
///
/// [interactive] is false for the author, who sees results but cannot answer
/// her own sticker, and while signed out.
class StoryStickerLayer extends StatelessWidget {
  const StoryStickerLayer({
    super.key,
    required this.stickers,
    required this.interactive,
    required this.onRespond,
    required this.onHold,
    required this.onRelease,
  });

  final List<StorySticker> stickers;
  final bool interactive;
  final StickerResponder onRespond;

  /// Pause the story while she is typing a question, resume after.
  final VoidCallback onHold;
  final VoidCallback onRelease;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        for (final sticker in stickers)
          Align(
            alignment: AlignmentDirectional(
              sticker.x * 2 - 1,
              sticker.y * 2 - 1,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: switch (sticker) {
                PollSticker() => PollStickerView(
                  sticker: sticker,
                  interactive: interactive,
                  onVote: (index) =>
                      onRespond(sticker.id, {'option_index': index}),
                ),
                QuestionSticker() => QuestionStickerView(
                  sticker: sticker,
                  interactive: interactive,
                  onHold: onHold,
                  onRelease: onRelease,
                  onAsk: (text) => onRespond(sticker.id, {'text': text}),
                ),
                CountdownSticker() => CountdownStickerView(
                  sticker: sticker,
                  interactive: interactive,
                  onRemind: (remind) =>
                      onRespond(sticker.id, {'remind': remind}),
                ),
              },
            ),
          ),
      ],
    );
  }
}

/// The white card every sticker sits on — legible over any photograph.
class _StickerCard extends StatelessWidget {
  const _StickerCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(DsSpacing.md),
      decoration: BoxDecoration(
        color: DsColors.white.withValues(alpha: 0.94),
        borderRadius: DsRadius.borderXl,
        boxShadow: context.luxuryShadow,
      ),
      child: child,
    );
  }
}

class PollStickerView extends StatefulWidget {
  const PollStickerView({
    super.key,
    required this.sticker,
    required this.interactive,
    required this.onVote,
  });

  final PollSticker sticker;
  final bool interactive;
  final Future<StorySticker?> Function(int index) onVote;

  @override
  State<PollStickerView> createState() => _PollStickerViewState();
}

class _PollStickerViewState extends State<PollStickerView> {
  bool _busy = false;

  Future<void> _vote(int index) async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onVote(index);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final sticker = widget.sticker;
    final c = context.dsColors;
    final canVote = widget.interactive && sticker.myVote == null && !_busy;

    return _StickerCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            sticker.question,
            textAlign: TextAlign.center,
            style: context.dsText.tileTitle.bold.tint(DsColors.textPrimary),
          ),
          DsGaps.vSm,
          for (final (index, option) in sticker.options.indexed) ...[
            _PollOption(
              label: option,
              percent: sticker.results?[index],
              chosen: sticker.myVote == index,
              color: c.primary,
              onTap: canVote ? () => _vote(index) : null,
            ),
            if (index < sticker.options.length - 1) DsGaps.vXs,
          ],
          if (sticker.totalVotes != null) ...[
            DsGaps.vXs,
            Text(
              context.l10n.storyStickerVotes(sticker.totalVotes!),
              textAlign: TextAlign.center,
              style: context.dsText.caption.tint(DsColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _PollOption extends StatelessWidget {
  const _PollOption({
    required this.label,
    required this.percent,
    required this.chosen,
    required this.color,
    this.onTap,
  });

  final String label;

  /// Null until the tally is revealed.
  final int? percent;
  final bool chosen;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final revealed = percent != null;
    return Semantics(
      button: onTap != null,
      selected: chosen,
      label: revealed ? '$label $percent%' : label,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: DsRadius.borderMd,
          child: Stack(
            children: [
              Container(
                height: 40,
                decoration: BoxDecoration(
                  color: DsColors.textPrimary.withValues(alpha: 0.06),
                  border: Border.all(
                    color: chosen ? color : DsColors.textPrimary.withValues(alpha: 0.1),
                  ),
                  borderRadius: DsRadius.borderMd,
                ),
              ),
              if (revealed)
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: (percent! / 100).clamp(0.0, 1.0),
                    child: AnimatedContainer(
                      duration: DsMotion.normal,
                      color: color.withValues(alpha: chosen ? 0.35 : 0.15),
                    ),
                  ),
                ),
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DsSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: revealed
                              ? TextAlign.start
                              : TextAlign.center,
                          style: context.dsText.body.semibold.tint(
                            DsColors.textPrimary,
                          ),
                        ),
                      ),
                      if (revealed)
                        Text(
                          '$percent%',
                          style: context.dsText.body.bold.tint(DsColors.textPrimary),
                        ),
                    ],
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

class QuestionStickerView extends StatefulWidget {
  const QuestionStickerView({
    super.key,
    required this.sticker,
    required this.interactive,
    required this.onAsk,
    required this.onHold,
    required this.onRelease,
  });

  final QuestionSticker sticker;
  final bool interactive;
  final Future<StorySticker?> Function(String text) onAsk;
  final VoidCallback onHold;
  final VoidCallback onRelease;

  @override
  State<QuestionStickerView> createState() => _QuestionStickerViewState();
}

class _QuestionStickerViewState extends State<QuestionStickerView> {
  Future<void> _open() async {
    widget.onHold();
    final text = await DsBottomSheet.showTitled<String>(
      context,
      title: widget.sticker.prompt,
      child: const _AskSheet(),
    );
    widget.onRelease();
    if (text == null || text.trim().isEmpty || !mounted) return;
    final sent = await widget.onAsk(text.trim());
    if (!mounted) return;
    if (sent != null) {
      DsSnackbar.success(context, context.l10n.storyStickerSent);
    } else {
      DsSnackbar.error(context, context.l10n.storyStickerFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sticker = widget.sticker;
    final count = sticker.answersCount;
    return GestureDetector(
      onTap: widget.interactive ? _open : null,
      child: _StickerCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              sticker.prompt,
              textAlign: TextAlign.center,
              style: context.dsText.tileTitle.bold.tint(DsColors.textPrimary),
            ),
            DsGaps.vSm,
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: DsSpacing.sm,
                vertical: DsSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: DsColors.textPrimary.withValues(alpha: 0.06),
                borderRadius: DsRadius.borderMd,
              ),
              child: Text(
                count != null
                    ? l10n.storyStickerAnswersCount(count)
                    : sticker.answered
                    ? l10n.storyStickerAnswered
                    : l10n.storyStickerAnswerHint,
                textAlign: TextAlign.center,
                style: context.dsText.body.tint(DsColors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AskSheet extends StatefulWidget {
  const _AskSheet();

  @override
  State<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<_AskSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DsInputField(
          controller: _text,
          hint: l10n.storyStickerAnswerHint,
          maxLength: 300,
          autofocus: true,
          textInputAction: TextInputAction.send,
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        DsGaps.vMd,
        PrimaryButton(
          label: l10n.storyStickerSend,
          icon: Icons.send_rounded,
          onPressed: () => Navigator.of(context).pop(_text.text),
        ),
      ],
    );
  }
}

class CountdownStickerView extends StatefulWidget {
  const CountdownStickerView({
    super.key,
    required this.sticker,
    required this.interactive,
    required this.onRemind,
  });

  final CountdownSticker sticker;
  final bool interactive;
  final Future<StorySticker?> Function(bool remind) onRemind;

  @override
  State<CountdownStickerView> createState() => _CountdownStickerViewState();
}

class _CountdownStickerViewState extends State<CountdownStickerView> {
  Timer? _tick;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onRemind(!widget.sticker.reminded);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = context.dsColors;
    final sticker = widget.sticker;
    final now = DateTime.now();
    final over = sticker.isOver(now);
    final left = sticker.endsAt.difference(now);
    String two(int value) => value.toString().padLeft(2, '0');
    final clock = over
        ? l10n.storyStickerEnded
        : [
            if (left.inDays > 0) l10n.storyStickerDays(left.inDays),
            '${two(left.inHours % 24)}:${two(left.inMinutes % 60)}:${two(left.inSeconds % 60)}',
          ].join('  ');

    return _StickerCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            sticker.title,
            textAlign: TextAlign.center,
            style: context.dsText.tileTitle.bold.tint(DsColors.textPrimary),
          ),
          DsGaps.vXs,
          Text(
            clock,
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: context.dsText.cardTitle.bold.tabular.tint(c.primary),
          ),
          if (sticker.remindersCount != null) ...[
            DsGaps.vXs,
            Text(
              l10n.storyStickerRemindersCount(sticker.remindersCount!),
              textAlign: TextAlign.center,
              style: context.dsText.caption.tint(DsColors.textSecondary),
            ),
          ] else if (widget.interactive && !over) ...[
            DsGaps.vSm,
            sticker.reminded
                ? SecondaryButton(
                    label: l10n.storyStickerReminded,
                    icon: Icons.notifications_active_rounded,
                    size: DsButtonSize.sm,
                    isLoading: _busy,
                    onPressed: _toggle,
                  )
                : PrimaryButton(
                    label: l10n.storyStickerRemindMe,
                    icon: Icons.notifications_none_rounded,
                    size: DsButtonSize.sm,
                    isLoading: _busy,
                    onPressed: _toggle,
                  ),
          ],
        ],
      ),
    );
  }
}

/// «المقرّبات» — the green pill on a story shared with close friends only.
class CloseFriendsBadge extends StatelessWidget {
  const CloseFriendsBadge({super.key});

  /// The one green used for close friends everywhere — ring, badge, toggle.
  static const Color green = DsStoryCard.closeFriendsGreen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.xs,
        vertical: DsSpacing.xxxs,
      ),
      decoration: const BoxDecoration(
        color: green,
        borderRadius: DsRadius.borderFull,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, size: 12, color: DsColors.white),
          DsGaps.hXxxs,
          Text(
            context.l10n.storyCloseFriendsBadge,
            style: context.dsText.caption.semibold.tint(DsColors.white),
          ),
        ],
      ),
    );
  }
}
