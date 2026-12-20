import 'package:flutter/material.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/social/domain/entities/content_comment.dart';

/// The pieces of a comment thread, shared by the comments sheet and the
/// post's own page — one rendering of a comment, so the thread a seller reads
/// from a notification behaves exactly like the one a customer opens from the
/// feed.

class ContentCommentTile extends StatelessWidget {
  const ContentCommentTile({
    super.key,
    required this.comment,
    required this.canRemove,
    required this.onReply,
    required this.onRemove,
    required this.onShowReplies,
    required this.onOpenAuthor,
    required this.onReact,
    this.currentUserId,
    this.isReply = false,
    this.highlightedId,
  });

  final ContentComment comment;
  final bool canRemove;
  final VoidCallback onReply;

  /// Given the comment to remove — a reply removes itself, not its thread.
  /// It used to be handed the thread head's callback, so deleting a reply
  /// deleted the comment it answered.
  final ValueChanged<ContentComment> onRemove;

  /// A reaction on this comment (or one of its replies); null takes it back.
  final void Function(ContentComment comment, String? glyph) onReact;
  final VoidCallback onShowReplies;

  /// Her face and her name open her page.
  final ValueChanged<String> onOpenAuthor;
  final String? currentUserId;
  final bool isReply;

  /// The comment a notification pointed at — this one or one of its replies.
  /// Drawn on a soft wash so she finds it without reading the whole thread.
  final String? highlightedId;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final highlighted = highlightedId != null && highlightedId == comment.id;

    final tile = Padding(
      padding: EdgeInsetsDirectional.only(start: isReply ? DsSpacing.xl : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DsAvatar(
                imageUrl: comment.user.imageUrl,
                name: comment.user.name,
                size: isReply ? DsSizes.avatarXs : DsSizes.avatarSm,
                onTap: () => onOpenAuthor(comment.user.id),
              ),
              DsGaps.hSm,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: GestureDetector(
                            onTap: () => onOpenAuthor(comment.user.id),
                            child: Text(
                              comment.user.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.dsText.tileTitle,
                            ),
                          ),
                        ),
                        DsGaps.hXs,
                        Text(
                          formatRelativeTime(context.l10n, comment.createdAt),
                          style: context.dsText.micro.tint(c.onSurfaceVariant),
                        ),
                      ],
                    ),
                    DsGaps.vXxs,
                    Text(comment.body, style: context.dsText.body),
                    DsGaps.vXxs,
                    Row(
                      children: [
                        DsReactionButton(
                          reaction: comment.myReaction,
                          compact: true,
                          onReact: (glyph) => onReact(comment, glyph),
                        ),
                        DsGaps.hSm,
                        if (!isReply)
                          GestureDetector(
                            onTap: onReply,
                            child: Text(
                              context.l10n.contentReply,
                              style: context.dsText.micro.tint(c.primary),
                            ),
                          ),
                        if (canRemove) ...[
                          DsGaps.hMd,
                          GestureDetector(
                            onTap: () => onRemove(comment),
                            child: Text(
                              context.l10n.deleteComment,
                              style: context.dsText.micro.tint(
                                c.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        DsReactionSummary(
                          summary: comment.reactionSummary,
                          total: comment.reactionsCount,
                          dense: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (comment.replies.isNotEmpty) ...[
            DsGaps.vSm,
            for (final reply in comment.replies)
              Padding(
                padding: const EdgeInsets.only(bottom: DsSpacing.sm),
                child: ContentCommentTile(
                  comment: reply,
                  canRemove: reply.user.id == currentUserId,
                  onReply: onReply,
                  onRemove: onRemove,
                  onShowReplies: onShowReplies,
                  onOpenAuthor: onOpenAuthor,
                  onReact: onReact,
                  currentUserId: currentUserId,
                  isReply: true,
                  highlightedId: highlightedId,
                ),
              ),
          ],
          if (comment.hiddenReplies > 0)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: DsSpacing.xl),
              child: GestureDetector(
                onTap: onShowReplies,
                child: Text(
                  context.l10n.contentShowReplies(comment.hiddenReplies),
                  style: context.dsText.micro.tint(c.primary),
                ),
              ),
            ),
        ],
      ),
    );

    if (!highlighted) return tile;
    return AnimatedContainer(
      duration: DsMotion.normal,
      padding: const EdgeInsets.all(DsSpacing.xs),
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: 0.08),
        borderRadius: DsRadius.borderMd,
        border: Border.all(color: c.primary.withValues(alpha: 0.24)),
      ),
      child: tile,
    );
  }
}

class ContentReplyingBanner extends StatelessWidget {
  const ContentReplyingBanner({
    super.key,
    required this.name,
    required this.onCancel,
  });

  final String name;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Container(
      color: c.surfaceVariant,
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.md,
        vertical: DsSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.l10n.contentReplyingTo(name),
              style: context.dsText.caption,
            ),
          ),
          DsIconButton(
            icon: Icons.close_rounded,
            tooltip: context.l10n.cancel,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}

class ContentCommentComposer extends StatelessWidget {
  const ContentCommentComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.isSubmitting,
    required this.onSubmit,
    this.hint,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isSubmitting;
  final VoidCallback onSubmit;

  /// Overrides the default «write a comment» placeholder.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // The sheet scaffold already lifts its body above the keyboard.
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.md,
        DsSpacing.sm,
        DsSpacing.md,
        DsSpacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: DsInputField(
              controller: controller,
              focusNode: focusNode,
              hint: hint ?? context.l10n.addCommentHint,
              onSubmitted: (_) => onSubmit(),
            ),
          ),
          DsGaps.hSm,
          DsIconButton(
            icon: Icons.send_rounded,
            tooltip: context.l10n.send,
            onPressed: isSubmitting ? null : onSubmit,
          ),
        ],
      ),
    );
  }
}
