import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/value_objects/money_format.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/social/domain/entities/content.dart';
import 'package:ohara/features/social/domain/entities/content_audience.dart';
import 'package:ohara/features/social/domain/entities/content_comment.dart';
import 'package:ohara/features/social/presentation/providers/content_comments_notifier.dart';
import 'package:ohara/features/social/presentation/providers/social_providers.dart';
import 'package:ohara/features/social/presentation/widgets/content_comment_widgets.dart';
import 'package:ohara/features/social/presentation/widgets/interactive_content_card.dart';

/// What a link or a notification asked the page to open on.
enum ContentDetailFocus {
  none,
  comments,
  likes;

  static ContentDetailFocus fromQuery(String? value) => switch (value) {
    'comments' => ContentDetailFocus.comments,
    'likes' || 'reactions' => ContentDetailFocus.likes,
    _ => ContentDetailFocus.none,
  };
}

/// One piece, on its own — where a shared link and a notification land.
///
/// Two pages behind one route, because the same post means two different
/// things depending on whose it is:
///
///  * **Hers.** She arrived from «إعجاب جديد» or «تعليق جديد». What she wants
///    is not her own post drawn the way a customer sees it, under the heading
///    «المجتمع», with «be the first to comment» beneath it — she wrote it. She
///    wants who reacted, what was said, and a way to answer. So her page is the
///    post's activity: a summary of the piece, its numbers, the conversation
///    with a reply box, and the list of women who reacted.
///  * **Somebody else's.** The post as the feed draws it, with the
///    conversation open beneath it instead of behind a sheet.
class ContentDetailScreen extends ConsumerWidget {
  const ContentDetailScreen({
    super.key,
    required this.contentId,
    this.focus = ContentDetailFocus.none,
    this.commentId,
  });

  final String contentId;
  final ContentDetailFocus focus;

  /// The comment a notification was about, scrolled to and marked.
  final String? commentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(contentByIdProvider(contentId));
    final me = ref.watch(authNotifierProvider.select((s) => s.user?.id));

    return switch (async) {
      AsyncData(:final value) when me != null && value.author.id == me =>
        _OwnerActivity(content: value, focus: focus, commentId: commentId),
      AsyncData(:final value) => _ViewerPage(
        content: value,
        focus: focus,
        commentId: commentId,
        signedIn: me != null,
      ),
      AsyncError() => _Frame(
        title: l10n.contentDetailTitlePost,
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: DsErrorState(
              // Deliberately not "something went wrong". A link that has been
              // forwarded for a week is much more often pointing at something
              // deleted or made private than at a failure, and the server
              // answers both the same way.
              title: l10n.contentUnavailableTitle,
              message: l10n.contentUnavailableBody,
              onRetry: () => ref.invalidate(contentByIdProvider(contentId)),
            ),
          ),
        ],
      ),
      _ => _Frame(
        title: l10n.contentDetailTitlePost,
        slivers: const [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: DsLoadingIndicator()),
          ),
        ],
      ),
    };
  }
}

// ── Shared frame ────────────────────────────────────────────────────────────

/// App bar, scrolling body, and an optional composer pinned to the bottom.
class _Frame extends StatelessWidget {
  const _Frame({
    required this.title,
    required this.slivers,
    this.controller,
    this.footer,
  });

  final String title;
  final List<Widget> slivers;
  final ScrollController? controller;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              controller: controller,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                PremiumAppBar(
                  title: title,
                  showBack: true,
                  // Arriving from a link or a notification means there may be
                  // nothing beneath this on the stack, and a back arrow that
                  // closes the app is a dead end. Home is the honest
                  // destination.
                  onBack: () => context.canPop()
                      ? context.pop()
                      : context.go(RoutePaths.home),
                ),
                ...slivers,
                const SliverToBoxAdapter(child: DsGaps.vXl),
              ],
            ),
          ),
          ?footer,
        ],
      ),
    );
  }
}

String _viewerTitle(BuildContext context, ContentFormat format) {
  final l10n = context.l10n;
  return switch (format) {
    ContentFormat.reel => l10n.contentDetailTitleReel,
    ContentFormat.story => l10n.contentDetailTitleStory,
    _ => l10n.contentDetailTitlePost,
  };
}

String _ownerTitle(BuildContext context, ContentFormat format) {
  final l10n = context.l10n;
  return switch (format) {
    ContentFormat.reel => l10n.contentActivityTitleReel,
    ContentFormat.story => l10n.contentActivityTitleStory,
    _ => l10n.contentActivityTitlePost,
  };
}

void _openProfile(BuildContext context, String userId) {
  if (userId.isEmpty) return;
  unawaited(context.push(RoutePaths.userProfileOf(userId)));
}

// ── The conversation, shared by both pages ──────────────────────────────────

/// Owns the reply box and the scroll-to-comment, so both pages get the same
/// conversation behaviour.
mixin _ConversationHost<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final composer = TextEditingController();
  final composerFocus = FocusNode();
  final scroll = ScrollController();
  final commentsAnchor = GlobalKey();
  final highlightedKey = GlobalKey();
  bool _scrolledToTarget = false;

  String get conversationId;

  @override
  void dispose() {
    composer.dispose();
    composerFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final text = composer.text;
    if (text.trim().isEmpty) return;
    composer.clear();
    await ref
        .read(contentCommentsProvider(conversationId).notifier)
        .submit(text);
  }

  void reply(ContentComment comment) {
    ref.read(contentCommentsProvider(conversationId).notifier).replyTo(comment);
    composerFocus.requestFocus();
  }

  /// Brings the thread into view and puts the cursor in the box.
  void jumpToConversation({bool focusComposer = true}) {
    final anchor = commentsAnchor.currentContext;
    if (anchor != null) {
      unawaited(
        Scrollable.ensureVisible(
          anchor,
          duration: DsMotion.normal,
          curve: Curves.easeOutCubic,
        ),
      );
    }
    if (focusComposer) composerFocus.requestFocus();
  }

  /// Once the comments have arrived, scroll to the one the notification was
  /// about — or to the thread itself when it named none.
  void scrollToTargetOnce(ContentCommentsState state, {required bool wanted}) {
    if (_scrolledToTarget || !wanted || state.isLoading) return;
    _scrolledToTarget = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target =
          highlightedKey.currentContext ?? commentsAnchor.currentContext;
      if (target == null) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          alignment: 0.2,
          duration: DsMotion.slow,
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  Widget composerBar({String? hint}) {
    final state = ref.watch(contentCommentsProvider(conversationId));
    final notifier = ref.read(contentCommentsProvider(conversationId).notifier);
    final c = context.dsColors;
    return Material(
      color: c.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.replyingTo != null)
              ContentReplyingBanner(
                name: state.replyingTo!.user.name,
                onCancel: () => notifier.replyTo(null),
              ),
            ContentCommentComposer(
              controller: composer,
              focusNode: composerFocus,
              isSubmitting: state.isSubmitting,
              onSubmit: submit,
              hint: hint,
            ),
          ],
        ),
      ),
    );
  }
}

/// The thread as slivers: loading, error, empty, or the comments themselves.
class _CommentsSlivers extends ConsumerWidget {
  const _CommentsSlivers({
    required this.contentId,
    required this.highlightedId,
    required this.highlightedKey,
    required this.onReply,
    required this.empty,
  });

  final String contentId;
  final String? highlightedId;
  final GlobalKey highlightedKey;
  final ValueChanged<ContentComment> onReply;
  final Widget empty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contentCommentsProvider(contentId));
    final notifier = ref.read(contentCommentsProvider(contentId).notifier);
    final me = ref.watch(authNotifierProvider.select((s) => s.user?.id));

    if (state.isLoading && state.comments.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(DsSpacing.xl),
          child: Center(child: DsLoadingIndicator()),
        ),
      );
    }
    if (state.error != null && state.comments.isEmpty) {
      return SliverToBoxAdapter(
        child: DsErrorState(message: state.error, onRetry: notifier.load),
      );
    }
    if (state.comments.isEmpty) {
      return SliverToBoxAdapter(child: empty);
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: DsSpacing.md),
      sliver: SliverList.separated(
        itemCount: state.comments.length + (state.hasNextPage ? 1 : 0),
        separatorBuilder: (_, _) => DsGaps.vMd,
        itemBuilder: (context, index) {
          if (index == state.comments.length) {
            return Center(
              child: TextButton(
                onPressed: notifier.loadMore,
                child: Text(context.l10n.contentLoadMoreComments),
              ),
            );
          }
          final comment = state.comments[index];
          final holdsTarget =
              highlightedId != null &&
              (comment.id == highlightedId ||
                  comment.replies.any((reply) => reply.id == highlightedId));
          return KeyedSubtree(
            key: holdsTarget ? highlightedKey : ValueKey(comment.id),
            child: ContentCommentTile(
              comment: comment,
              canRemove: comment.user.id == me,
              onReply: () => onReply(comment),
              onRemove: notifier.remove,
              onReact: notifier.react,
              onShowReplies: () => notifier.loadReplies(comment.id),
              onOpenAuthor: (userId) => _openProfile(context, userId),
              currentUserId: me,
              highlightedId: highlightedId,
            ),
          );
        },
      ),
    );
  }
}

/// A heading with a count beside it.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.count, super.key});

  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.lg,
        DsSpacing.lg,
        DsSpacing.lg,
        DsSpacing.sm,
      ),
      child: Row(
        children: [
          Text(title, style: context.dsText.sectionTitle.bold),
          if (count != null && count! > 0) ...[
            DsGaps.hXs,
            DsBadge(label: formatCount(count!)),
          ],
          DsGaps.hSm,
          Expanded(child: Divider(color: c.divider)),
        ],
      ),
    );
  }
}

// ── Somebody else's post ────────────────────────────────────────────────────

class _ViewerPage extends ConsumerStatefulWidget {
  const _ViewerPage({
    required this.content,
    required this.focus,
    required this.commentId,
    required this.signedIn,
  });

  final Content content;
  final ContentDetailFocus focus;
  final String? commentId;
  final bool signedIn;

  @override
  ConsumerState<_ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends ConsumerState<_ViewerPage>
    with _ConversationHost<_ViewerPage> {
  @override
  String get conversationId => widget.content.id;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final content = widget.content;
    final comments = ref.watch(contentCommentsProvider(content.id));
    scrollToTargetOnce(
      comments,
      wanted:
          widget.commentId != null ||
          widget.focus == ContentDetailFocus.comments,
    );
    final total = (content.counts.comments + comments.netChange).clamp(
      0,
      1 << 30,
    );

    return _Frame(
      title: _viewerTitle(context, content.format),
      controller: scroll,
      footer: widget.signedIn ? composerBar() : null,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(
            horizontal: DsSpacing.md,
            vertical: DsSpacing.sm,
          ),
          sliver: SliverToBoxAdapter(
            child: InteractiveContentCard(
              content: content,
              commentsDelta: comments.netChange,
              onComment: jumpToConversation,
              // Hiding a post she opened by its own link leaves an empty
              // screen, so the card sends her back instead of asking this
              // screen to remove a list item it does not have.
              onRemoved: () => context.canPop()
                  ? context.pop()
                  : context.go(RoutePaths.socialFeed),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _SectionHeading(
            key: commentsAnchor,
            title: l10n.contentViewerCommentsTitle,
            count: total,
          ),
        ),
        _CommentsSlivers(
          contentId: content.id,
          highlightedId: widget.commentId,
          highlightedKey: highlightedKey,
          onReply: reply,
          empty: DsEmptyState(
            icon: Icons.mode_comment_outlined,
            title: l10n.noCommentsYet,
            message: widget.signedIn ? l10n.contentViewerNoCommentsBody : null,
          ),
        ),
      ],
    );
  }
}

// ── Her own post: its activity ──────────────────────────────────────────────

enum _OwnerTab { comments, reactions }

class _OwnerActivity extends ConsumerStatefulWidget {
  const _OwnerActivity({
    required this.content,
    required this.focus,
    required this.commentId,
  });

  final Content content;
  final ContentDetailFocus focus;
  final String? commentId;

  @override
  ConsumerState<_OwnerActivity> createState() => _OwnerActivityState();
}

class _OwnerActivityState extends ConsumerState<_OwnerActivity>
    with _ConversationHost<_OwnerActivity> {
  late _OwnerTab _tab = widget.focus == ContentDetailFocus.likes
      ? _OwnerTab.reactions
      : _OwnerTab.comments;
  bool _preview = false;

  @override
  String get conversationId => widget.content.id;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final content = widget.content;
    final comments = ref.watch(contentCommentsProvider(content.id));
    final audience = ref.watch(contentAudienceProvider(content.id));
    scrollToTargetOnce(
      comments,
      wanted: _tab == _OwnerTab.comments && widget.commentId != null,
    );

    final commentsTotal = (content.counts.comments + comments.netChange).clamp(
      0,
      1 << 30,
    );
    final reactionsTotal = audience.value?.reactions ?? content.counts.likes;
    final views = audience.value?.views ?? content.counts.views;

    return _Frame(
      title: _ownerTitle(context, content.format),
      controller: scroll,
      footer: _tab == _OwnerTab.comments
          ? composerBar(hint: l10n.contentActivityReplyHint)
          : null,
      slivers: [
        SliverToBoxAdapter(
          child: _Summary(
            content: content,
            previewOpen: _preview,
            onTogglePreview: () => setState(() => _preview = !_preview),
          ),
        ),
        if (_preview)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              DsSpacing.md,
              DsSpacing.sm,
              DsSpacing.md,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: InteractiveContentCard(
                content: content,
                commentsDelta: comments.netChange,
                onComment: () {
                  setState(() => _tab = _OwnerTab.comments);
                  jumpToConversation();
                },
                onRemoved: () => context.canPop()
                    ? context.pop()
                    : context.go(RoutePaths.home),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: _Stats(
            reactions: reactionsTotal,
            comments: commentsTotal,
            saves: content.counts.saves,
            shares: content.counts.shares,
            views: views,
          ),
        ),
        SliverToBoxAdapter(
          child: _Tabs(
            key: commentsAnchor,
            selected: _tab,
            commentsCount: commentsTotal,
            reactionsCount: reactionsTotal,
            onSelect: (tab) => setState(() => _tab = tab),
          ),
        ),
        if (_tab == _OwnerTab.comments)
          _CommentsSlivers(
            contentId: content.id,
            highlightedId: widget.commentId,
            highlightedKey: highlightedKey,
            onReply: reply,
            empty: DsEmptyState(
              icon: Icons.mode_comment_outlined,
              title: l10n.contentActivityNoCommentsTitle,
              message: l10n.contentActivityNoCommentsBody,
            ),
          )
        else
          _ReactorsSliver(contentId: content.id),
      ],
    );
  }
}

/// The piece itself, small: thumbnail, caption, when, and its status.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.content,
    required this.previewOpen,
    required this.onTogglePreview,
  });

  final Content content;
  final bool previewOpen;
  final VoidCallback onTogglePreview;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final cover = content.cover;
    final caption = content.caption.trim().isNotEmpty
        ? content.caption.trim()
        : (content.title ?? '').trim();
    final posted = content.publishedAt ?? content.createdAt;

    final status = content.isRemoved
        ? l10n.contentActivityRemoved
        : content.isUnderReview
        ? l10n.contentActivityUnderReview
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.md,
        DsSpacing.sm,
        DsSpacing.md,
        0,
      ),
      child: SurfaceCard(
        padding: DsSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: DsRadius.borderMd,
                  child: SizedBox(
                    width: 84,
                    height: 104,
                    child: cover == null
                        ? ColoredBox(
                            color: c.surfaceVariant,
                            child: Center(
                              child: Icon(
                                Icons.notes_rounded,
                                color: c.primary,
                                size: DsSizes.iconLg,
                                semanticLabel: l10n.contentActivityTextOnly,
                              ),
                            ),
                          )
                        : DsMediaFrame(item: cover),
                  ),
                ),
                DsGaps.hMd,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        caption.isEmpty
                            ? l10n.contentActivityTextOnly
                            : caption,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: context.dsText.body.tint(c.onSurface),
                      ),
                      DsGaps.vXs,
                      Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: DsSizes.iconXs,
                            color: c.onSurfaceVariant,
                          ),
                          DsGaps.hXxs,
                          Flexible(
                            child: Text(
                              formatRelativeTime(l10n, posted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.dsText.caption.tint(
                                c.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (status != null) ...[
                        DsGaps.vXs,
                        DsBadge(label: status),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            DsGaps.vSm,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onTogglePreview,
                icon: Icon(
                  previewOpen
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: DsSizes.iconSm,
                ),
                label: Text(
                  previewOpen
                      ? l10n.contentActivityHidePreview
                      : l10n.contentActivityShowPreview,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The piece's numbers, side by side.
class _Stats extends StatelessWidget {
  const _Stats({
    required this.reactions,
    required this.comments,
    required this.saves,
    required this.shares,
    required this.views,
  });

  final int reactions;
  final int comments;
  final int saves;
  final int shares;
  final int views;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tiles = [
      (Icons.favorite_rounded, reactions, l10n.contentStatLikes),
      (Icons.mode_comment_outlined, comments, l10n.contentStatComments),
      (Icons.bookmark_border_rounded, saves, l10n.contentStatSaves),
      (Icons.send_outlined, shares, l10n.contentStatShares),
      // A feed post records no per-person view; a zero here would read as
      // «nobody saw it» when it means «not counted».
      if (views > 0) (Icons.visibility_outlined, views, l10n.contentStatViews),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.md,
        DsSpacing.md,
        DsSpacing.md,
        0,
      ),
      child: Row(
        children: [
          for (final (index, tile) in tiles.indexed) ...[
            if (index > 0) DsGaps.hXs,
            Expanded(
              child: _StatTile(icon: tile.$1, value: tile.$2, label: tile.$3),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Semantics(
      label: '$label ${formatCount(value)}',
      excludeSemantics: true,
      child: SurfaceCard(
        padding: const EdgeInsets.symmetric(
          vertical: DsSpacing.sm,
          horizontal: DsSpacing.xxs,
        ),
        child: Column(
          children: [
            Icon(icon, size: DsSizes.iconSm, color: c.primary),
            DsGaps.vXxs,
            Text(
              formatCount(value),
              maxLines: 1,
              style: context.dsText.tileTitle.bold.tint(c.onSurface),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.dsText.micro.tint(c.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({
    super.key,
    required this.selected,
    required this.commentsCount,
    required this.reactionsCount,
    required this.onSelect,
  });

  final _OwnerTab selected;
  final int commentsCount;
  final int reactionsCount;
  final ValueChanged<_OwnerTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.md,
        DsSpacing.lg,
        DsSpacing.md,
        DsSpacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: DsChip(
              label: l10n.contentActivityTabComments,
              count: commentsCount > 0 ? commentsCount : null,
              icon: Icons.mode_comment_outlined,
              selected: selected == _OwnerTab.comments,
              onTap: () => onSelect(_OwnerTab.comments),
            ),
          ),
          DsGaps.hXs,
          Expanded(
            child: DsChip(
              label: l10n.contentActivityTabReactions,
              count: reactionsCount > 0 ? reactionsCount : null,
              icon: Icons.favorite_border_rounded,
              selected: selected == _OwnerTab.reactions,
              onTap: () => onSelect(_OwnerTab.reactions),
            ),
          ),
        ],
      ),
    );
  }
}

/// Who reacted, and with what — most recent first.
class _ReactorsSliver extends ConsumerWidget {
  const _ReactorsSliver({required this.contentId});

  final String contentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final audience = ref.watch(contentAudienceProvider(contentId));

    return switch (audience) {
      AsyncData(:final value) when value.reactors.isEmpty => SliverToBoxAdapter(
        child: DsEmptyState(
          icon: Icons.favorite_border_rounded,
          title: l10n.contentActivityNoReactionsTitle,
          message: l10n.contentActivityNoReactionsBody,
        ),
      ),
      AsyncData(:final value) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: DsSpacing.md),
        sliver: SliverList.list(
          children: [
            if (value.reactionBreakdown.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: DsSpacing.sm),
                child: Wrap(
                  spacing: DsSpacing.xs,
                  runSpacing: DsSpacing.xs,
                  children: [
                    for (final entry in _sorted(value.reactionBreakdown))
                      DsChip(
                        // The server files a plain like under «♥»; the list
                        // below draws it as ❤️, and the two must agree.
                        label:
                            // l10n-ignore: the server's key for a plain like
                            '${entry.key == '♥' ? '❤️' : entry.key} '
                            '${formatCount(entry.value)}',
                      ),
                  ],
                ),
              ),
            for (final reactor in value.reactors) _ReactorTile(reactor),
          ],
        ),
      ),
      AsyncError() => SliverToBoxAdapter(
        child: DsErrorState(
          onRetry: () => ref.invalidate(contentAudienceProvider(contentId)),
        ),
      ),
      _ => const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(DsSpacing.xl),
          child: Center(child: DsLoadingIndicator()),
        ),
      ),
    };
  }

  static List<MapEntry<String, int>> _sorted(Map<String, int> breakdown) =>
      breakdown.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
}

class _ReactorTile extends StatelessWidget {
  const _ReactorTile(this.reactor);

  final ContentReactor reactor;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final user = reactor.user;
    final glyph = reactor.reaction ?? '❤️';

    return ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: DsSizes.minTouchTarget,
      onTap: () => _openProfile(context, user.id),
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          DsAvatar(
            imageUrl: user.imageUrl,
            name: user.name,
            size: DsSizes.avatarMd,
          ),
          PositionedDirectional(
            end: -DsSpacing.xxs,
            bottom: -DsSpacing.xxs,
            child: Container(
              padding: const EdgeInsets.all(DsSpacing.xxxs),
              decoration: BoxDecoration(
                color: c.surface,
                shape: BoxShape.circle,
              ),
              child: Text(glyph, style: context.dsText.caption),
            ),
          ),
        ],
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              user.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.dsText.tileTitle.tint(c.onSurface),
            ),
          ),
          if (user.isVerified) ...[
            DsGaps.hXxs,
            Icon(
              Icons.verified_rounded,
              size: DsSizes.iconXs,
              color: c.secondary,
            ),
          ],
        ],
      ),
      subtitle: Text(
        formatRelativeTime(l10n, reactor.reactedAt),
        style: context.dsText.caption.tint(c.onSurfaceVariant),
      ),
      trailing: Icon(
        user.isSeller ? Icons.storefront_outlined : Icons.chevron_left_rounded,
        color: c.onSurfaceVariant,
      ),
    );
  }
}
