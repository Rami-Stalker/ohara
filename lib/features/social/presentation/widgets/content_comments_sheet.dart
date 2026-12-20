import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/open_profile.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/social/presentation/providers/social_providers.dart';
import 'package:ohara/features/social/presentation/widgets/content_comment_widgets.dart';

/// The comment thread for one piece, as a sheet.
///
/// Returns the **net change** in the comment count — adds minus deletes — so
/// the card underneath can update its tally without refetching the feed. The
/// old post card read an immutable `Post` and its counter never moved, which
/// was one of the client's reported defects.
Future<int> showContentComments(
  BuildContext context, {
  required String contentId,
}) async {
  final result = await DsBottomSheet.show<int>(
    context,
    builder: (_) => _ContentCommentsSheet(contentId: contentId),
  );
  return result ?? 0;
}

class _ContentCommentsSheet extends ConsumerStatefulWidget {
  const _ContentCommentsSheet({required this.contentId});

  final String contentId;

  @override
  ConsumerState<_ContentCommentsSheet> createState() =>
      _ContentCommentsSheetState();
}

class _ContentCommentsSheetState extends ConsumerState<_ContentCommentsSheet> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    _controller.clear();
    await ref
        .read(contentCommentsProvider(widget.contentId).notifier)
        .submit(text);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(contentCommentsProvider(widget.contentId));
    final notifier = ref.read(
      contentCommentsProvider(widget.contentId).notifier,
    );
    final me = ref.watch(authNotifierProvider.select((s) => s.user?.id));

    // The net change is handed back through the pop result, so the card
    // beneath can keep its tally without refetching the feed.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(state.netChange);
      },
      child: DsSheetScaffold(
        title: context.l10n.comments,
        scrollable: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: switch (state) {
                _ when state.isLoading => const Padding(
                  padding: EdgeInsets.all(DsSpacing.xl),
                  child: DsLoadingIndicator(),
                ),
                _ when state.error != null => DsErrorState(
                  message: state.error,
                  onRetry: notifier.load,
                ),
                _ when state.comments.isEmpty => DsEmptyState(
                  icon: Icons.mode_comment_outlined,
                  title: context.l10n.noCommentsYet,
                ),
                _ => ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: DsSpacing.md,
                    vertical: DsSpacing.sm,
                  ),
                  itemCount: state.comments.length,
                  separatorBuilder: (_, _) => DsGaps.vSm,
                  itemBuilder: (_, index) {
                    final comment = state.comments[index];
                    return ContentCommentTile(
                      comment: comment,
                      canRemove: comment.user.id == me,
                      onReply: () {
                        notifier.replyTo(comment);
                        _focus.requestFocus();
                      },
                      onRemove: notifier.remove,
                      onReact: notifier.react,
                      onShowReplies: () => notifier.loadReplies(comment.id),
                      onOpenAuthor: (userId) =>
                          openProfileFromSheet(context, userId),
                      currentUserId: me,
                    );
                  },
                ),
              },
            ),
            if (state.replyingTo != null)
              ContentReplyingBanner(
                name: state.replyingTo!.user.name,
                onCancel: () => notifier.replyTo(null),
              ),
            ContentCommentComposer(
              controller: _controller,
              focusNode: _focus,
              isSubmitting: state.isSubmitting,
              onSubmit: _submit,
            ),
          ],
        ),
      ),
    );
  }
}
