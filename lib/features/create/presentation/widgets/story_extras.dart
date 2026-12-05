import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/story_sticker.dart';
import 'package:ohara/core/utils/arabic_numerals.dart';

/// «مين بيشوف القصة؟» — everyone, or her close friends only.
class StoryAudienceCard extends StatelessWidget {
  const StoryAudienceCard({
    super.key,
    required this.closeFriendsOnly,
    required this.onChanged,
    this.enabled = true,
  });

  final bool closeFriendsOnly;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = context.dsColors;
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.storyAudienceTitle,
            style: context.dsText.tileTitle.semibold.tint(c.onSurface),
          ),
          DsGaps.vSm,
          Wrap(
            spacing: DsSpacing.xs,
            runSpacing: DsSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DsChip(
                label: l10n.storyAudienceEveryone,
                icon: Icons.public_rounded,
                selected: !closeFriendsOnly,
                onTap: enabled ? () => onChanged(false) : null,
              ),
              DsChip(
                label: l10n.storyAudienceCloseFriends,
                icon: Icons.stars_rounded,
                selected: closeFriendsOnly,
                onTap: enabled ? () => onChanged(true) : null,
              ),
              GhostButton(
                label: l10n.storyAudienceEditList,
                size: DsButtonSize.sm,
                onPressed: () => context.push(RoutePaths.closeFriends),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The stickers she has added, and the three ways to add another.
class StoryStickerComposer extends StatelessWidget {
  const StoryStickerComposer({
    super.key,
    required this.stickers,
    required this.onChanged,
    this.enabled = true,
  });

  static const int maxStickers = 3;

  final List<StoryStickerDraft> stickers;
  final ValueChanged<List<StoryStickerDraft>> onChanged;
  final bool enabled;

  Future<void> _add(BuildContext context, String kind) async {
    final l10n = context.l10n;
    final title = switch (kind) {
      'poll' => l10n.storyStickerPoll,
      'question' => l10n.storyStickerQuestion,
      _ => l10n.storyStickerCountdown,
    };
    final draft = await DsBottomSheet.showTitled<StoryStickerDraft>(
      context,
      title: title,
      child: switch (kind) {
        'poll' => const _PollEditor(),
        'question' => const _QuestionEditor(),
        _ => const _CountdownEditor(),
      },
    );
    if (draft == null) return;
    // Stacked down the frame so two stickers never overlap.
    onChanged([...stickers, _placed(draft, stickers.length)]);
  }

  static StoryStickerDraft _placed(StoryStickerDraft draft, int index) {
    final y = 0.55 + index * 0.15;
    return switch (draft) {
      PollStickerDraft() => PollStickerDraft(
        question: draft.question,
        options: draft.options,
        y: y,
      ),
      QuestionStickerDraft() => QuestionStickerDraft(
        prompt: draft.prompt,
        y: y,
      ),
      CountdownStickerDraft() => CountdownStickerDraft(
        title: draft.title,
        endsAt: draft.endsAt,
        y: y,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = context.dsColors;
    final full = stickers.length >= maxStickers;

    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.storyStickersTitle,
            style: context.dsText.tileTitle.semibold.tint(c.onSurface),
          ),
          DsGaps.vXxs,
          Text(
            l10n.storyStickersHint,
            style: context.dsText.caption.tint(c.onSurfaceVariant),
          ),
          for (final (index, sticker) in stickers.indexed) ...[
            DsGaps.vSm,
            Row(
              children: [
                Icon(_iconOf(sticker), color: c.primary),
                DsGaps.hSm,
                Expanded(
                  child: Text(
                    _summaryOf(context, sticker),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.dsText.body.tint(c.onSurface),
                  ),
                ),
                IconButton(
                  tooltip: l10n.storyStickerRemove,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: enabled
                      ? () => onChanged([...stickers]..removeAt(index))
                      : null,
                ),
              ],
            ),
          ],
          DsGaps.vSm,
          Wrap(
            spacing: DsSpacing.xs,
            runSpacing: DsSpacing.xs,
            children: [
              for (final (kind, label, icon) in [
                ('poll', l10n.storyStickerPoll, Icons.poll_outlined),
                (
                  'question',
                  l10n.storyStickerQuestion,
                  Icons.question_answer_outlined,
                ),
                ('countdown', l10n.storyStickerCountdown, Icons.timer_outlined),
              ])
                DsChip(
                  label: label,
                  icon: icon,
                  onTap: enabled && !full ? () => _add(context, kind) : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  static IconData _iconOf(StoryStickerDraft sticker) => switch (sticker) {
    PollStickerDraft() => Icons.poll_outlined,
    QuestionStickerDraft() => Icons.question_answer_outlined,
    CountdownStickerDraft() => Icons.timer_outlined,
  };

  static String _summaryOf(BuildContext context, StoryStickerDraft sticker) =>
      switch (sticker) {
        PollStickerDraft() =>
          '${sticker.question} — ${sticker.options.join(' / ')}',
        QuestionStickerDraft() => sticker.prompt,
        CountdownStickerDraft() =>
          '${sticker.title} — ${_formatDate(context, sticker.endsAt)}',
      };
}

String _formatDate(BuildContext context, DateTime value) {
  final locale = Localizations.localeOf(context).languageCode;
  return toWesternDigits(DateFormat.yMMMd(locale).add_jm().format(value));
}

class _PollEditor extends StatefulWidget {
  const _PollEditor();

  @override
  State<_PollEditor> createState() => _PollEditorState();
}

class _PollEditorState extends State<_PollEditor> {
  final _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];

  @override
  void dispose() {
    _question.dispose();
    for (final option in _options) {
      option.dispose();
    }
    super.dispose();
  }

  void _done() {
    final question = _question.text.trim();
    final options = [
      for (final option in _options)
        if (option.text.trim().isNotEmpty) option.text.trim(),
    ];
    if (question.isEmpty ||
        options.length < 2 ||
        options.toSet().length != options.length) {
      DsSnackbar.error(context, context.l10n.storyStickerIncomplete);
      return;
    }
    Navigator.of(
      context,
    ).pop(PollStickerDraft(question: question, options: options));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DsInputField(
          controller: _question,
          label: l10n.storyStickerPollQuestion,
          maxLength: 80,
          autofocus: true,
        ),
        for (final (index, option) in _options.indexed) ...[
          DsGaps.vSm,
          DsInputField(
            controller: option,
            label: l10n.storyStickerOption(index + 1),
            maxLength: 40,
          ),
        ],
        if (_options.length < 4)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: GhostButton(
              label: l10n.storyStickerAddOption,
              icon: Icons.add_rounded,
              size: DsButtonSize.sm,
              onPressed: () =>
                  setState(() => _options.add(TextEditingController())),
            ),
          ),
        DsGaps.vMd,
        PrimaryButton(label: l10n.storyStickerAdd, onPressed: _done),
      ],
    );
  }
}

class _QuestionEditor extends StatefulWidget {
  const _QuestionEditor();

  @override
  State<_QuestionEditor> createState() => _QuestionEditorState();
}

class _QuestionEditorState extends State<_QuestionEditor> {
  late final _prompt = TextEditingController(
    text: context.l10n.storyStickerPromptDefault,
  );

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DsInputField(
          controller: _prompt,
          label: l10n.storyStickerPrompt,
          maxLength: 80,
          autofocus: true,
        ),
        DsGaps.vMd,
        PrimaryButton(
          label: l10n.storyStickerAdd,
          onPressed: () {
            final prompt = _prompt.text.trim();
            if (prompt.isEmpty) {
              DsSnackbar.error(context, l10n.storyStickerIncomplete);
              return;
            }
            Navigator.of(context).pop(QuestionStickerDraft(prompt: prompt));
          },
        ),
      ],
    );
  }
}

class _CountdownEditor extends StatefulWidget {
  const _CountdownEditor();

  @override
  State<_CountdownEditor> createState() => _CountdownEditorState();
}

class _CountdownEditorState extends State<_CountdownEditor> {
  final _title = TextEditingController();
  DateTime? _endsAt;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _endsAt ?? now.add(const Duration(days: 1)),
      firstDate: now,
      // The server's ceiling; a countdown longer than this stops being news.
      lastDate: now.add(const Duration(days: 60)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 20, minute: 0),
    );
    if (time == null || !mounted) return;
    setState(() {
      _endsAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DsInputField(
          controller: _title,
          label: l10n.storyStickerCountdownTitle,
          maxLength: 80,
          autofocus: true,
        ),
        DsGaps.vSm,
        SecondaryButton(
          label: _endsAt == null
              ? l10n.storyStickerPickDate
              : l10n.storyStickerCountdownEnds(_formatDate(context, _endsAt!)),
          icon: Icons.event_rounded,
          onPressed: _pick,
        ),
        DsGaps.vMd,
        PrimaryButton(
          label: l10n.storyStickerAdd,
          onPressed: () {
            final title = _title.text.trim();
            final endsAt = _endsAt;
            if (title.isEmpty ||
                endsAt == null ||
                !endsAt.isAfter(DateTime.now())) {
              DsSnackbar.error(context, l10n.storyStickerIncomplete);
              return;
            }
            Navigator.of(
              context,
            ).pop(CountdownStickerDraft(title: title, endsAt: endsAt));
          },
        ),
      ],
    );
  }
}
