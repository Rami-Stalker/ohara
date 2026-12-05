import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/product_questions/data/product_questions_remote_datasource.dart';
import 'package:ohara/features/product_questions/presentation/product_questions_providers.dart';

/// «أسئلة وأجوبة» on the product page: the three most useful questions, the
/// button to ask, and the way to the rest.
class ProductQuestionsSection extends ConsumerWidget {
  const ProductQuestionsSection({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(productQuestionsProvider((productId, 3))).value;
    final c = context.dsColors;
    final l10n = context.l10n;
    if (page == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: DsSpacing.md),
      child: SurfaceCard(
        padding: const EdgeInsets.all(DsSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.forum_outlined, color: c.primary),
                DsGaps.hSm,
                Expanded(
                  child: Text(
                    page.total > 0
                        ? l10n.qaTitleCount(page.total)
                        : l10n.qaTitle,
                    style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                  ),
                ),
              ],
            ),
            if (page.questions.isEmpty) ...[
              DsGaps.vXs,
              Text(
                l10n.qaEmpty,
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
            ],
            for (final question in page.questions)
              QuestionTile(question: question, canAnswer: page.canAnswer),
            DsGaps.vSm,
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: l10n.qaAsk,
                    icon: Icons.help_outline_rounded,
                    size: DsButtonSize.sm,
                    onPressed: () => _ask(context, ref),
                  ),
                ),
                if (page.total > page.questions.length) ...[
                  DsGaps.hSm,
                  Expanded(
                    child: GhostButton(
                      label: l10n.qaSeeAll(page.total),
                      size: DsButtonSize.sm,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              _AllQuestionsScreen(productId: productId),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _ask(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    if (!ref.read(authNotifierProvider).isAuthenticated) {
      DsSnackbar.error(context, l10n.qaSignIn);
      return;
    }
    final text = await _textSheet(
      context,
      title: l10n.qaAsk,
      hint: l10n.qaAskHint,
      maxLength: 300,
    );
    if (text == null || !context.mounted) return;
    try {
      await ref.read(productQuestionActionsProvider).ask(productId, text);
      if (context.mounted) DsSnackbar.success(context, l10n.qaAsked);
    } catch (error) {
      if (context.mounted) _fail(context, error);
    }
  }
}

/// One question and its answers, the boutique's first.
class QuestionTile extends ConsumerWidget {
  const QuestionTile({
    super.key,
    required this.question,
    required this.canAnswer,
  });

  final ProductQuestion question;
  final bool canAnswer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(top: DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.qaQuestion(question.text),
            style: context.dsText.body.semibold.tint(c.onSurface),
          ),
          for (final answer in question.answers.take(2))
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: DsSpacing.md,
                top: DsSpacing.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    answer.text,
                    style: context.dsText.body.tint(c.onSurface),
                  ),
                  DsGaps.vXxxs,
                  Row(
                    children: [
                      DsBadge(
                        label: answer.bySeller
                            ? l10n.qaBySeller
                            : l10n.qaByBuyer,
                        tone: answer.bySeller
                            ? DsBadgeTone.primary
                            : DsBadgeTone.success,
                      ),
                      DsGaps.hXs,
                      Expanded(
                        child: Text(
                          answer.user.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.dsText.caption.tint(
                            c.onSurfaceVariant,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _helpful(context, ref, answer),
                        icon: Icon(
                          answer.markedHelpful
                              ? Icons.thumb_up_alt_rounded
                              : Icons.thumb_up_alt_outlined,
                          size: DsSizes.iconXs,
                        ),
                        label: Text(l10n.qaHelpful(answer.helpfulCount)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (question.answers.isEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: DsSpacing.md,
                top: DsSpacing.xxs,
              ),
              child: Text(
                l10n.qaNoAnswerYet,
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
            ),
          if (canAnswer && !question.isMine)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: GhostButton(
                label: l10n.qaAnswer,
                size: DsButtonSize.sm,
                onPressed: () => _answer(context, ref),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _answer(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final text = await _textSheet(
      context,
      title: question.text,
      hint: l10n.qaAnswerHint,
      maxLength: 600,
    );
    if (text == null || !context.mounted) return;
    try {
      await ref.read(productQuestionActionsProvider).answer(question.id, text);
      if (context.mounted) DsSnackbar.success(context, l10n.qaAnswered);
    } catch (error) {
      if (context.mounted) _fail(context, error);
    }
  }

  Future<void> _helpful(
    BuildContext context,
    WidgetRef ref,
    ProductAnswer answer,
  ) async {
    if (!ref.read(authNotifierProvider).isAuthenticated) {
      DsSnackbar.error(context, context.l10n.qaSignIn);
      return;
    }
    try {
      await ref.read(productQuestionActionsProvider).toggleHelpful(answer.id);
    } catch (error) {
      if (context.mounted) _fail(context, error);
    }
  }
}

class _AllQuestionsScreen extends ConsumerWidget {
  const _AllQuestionsScreen({required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final page = ref.watch(productQuestionsProvider((productId, 30)));
    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: context.l10n.qaTitle),
      body: page.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => const SizedBox.shrink(),
        data: (data) => ListView(
          padding: const EdgeInsets.all(DsSpacing.lg),
          children: [
            for (final question in data.questions)
              QuestionTile(question: question, canAnswer: data.canAnswer),
          ],
        ),
      ),
    );
  }
}

void _fail(BuildContext context, Object error) {
  DsSnackbar.error(
    context,
    error is AppException ? error.message : context.l10n.qaFailed,
  );
}

Future<String?> _textSheet(
  BuildContext context, {
  required String title,
  required String hint,
  required int maxLength,
}) {
  return DsBottomSheet.showTitled<String>(
    context,
    title: title,
    child: _TextSheet(hint: hint, maxLength: maxLength),
  );
}

class _TextSheet extends StatefulWidget {
  const _TextSheet({required this.hint, required this.maxLength});

  final String hint;
  final int maxLength;

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DsInputField(
          controller: _text,
          hint: widget.hint,
          maxLength: widget.maxLength,
          maxLines: 4,
          minLines: 2,
          autofocus: true,
        ),
        DsGaps.vSm,
        Text(
          context.l10n.qaNoContacts,
          style: context.dsText.caption.tint(context.dsColors.onSurfaceVariant),
        ),
        DsGaps.vMd,
        PrimaryButton(
          label: context.l10n.qaSend,
          icon: Icons.send_rounded,
          onPressed: () {
            final text = _text.text.trim();
            if (text.length < 2) return;
            Navigator.of(context).pop(text);
          },
        ),
      ],
    );
  }
}
