import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/platform/app_haptics.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/chat/domain/entities/chat_thread_entity.dart';
import 'package:ohara/features/chat/presentation/providers/chat_notifier.dart';
import 'package:ohara/features/chat/presentation/providers/chat_provider.dart';
import 'package:ohara/features/chat/presentation/providers/chat_state.dart';
import 'package:ohara/features/chat/presentation/widgets/auto_reply_sheet.dart';
import 'package:ohara/features/chat/presentation/widgets/chat_tile.dart';
import 'package:ohara/features/chat/presentation/widgets/encrypted_chat_banner.dart';
import 'package:ohara/features/chat/presentation/widgets/glass_search_bar.dart';

/// Her conversations with the boutiques she buys from.
///
/// There is deliberately no "compose" button: a conversation here is always
/// *about* something — a product, a parcel — and the server needs to know
/// which. The way in is «راسلي المتجر» on the product, the storefront or the
/// order, which is also where she is when the question occurs to her.
class ChatsScreen extends ConsumerStatefulWidget {
  const ChatsScreen({super.key});

  @override
  ConsumerState<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends ConsumerState<ChatsScreen> {
  StreamSubscription<Map<String, dynamic>>? _realtimeSub;

  /// Coalesces a burst of arriving messages into one reload.
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    if (!mounted) return;
    await ref.read(chatNotifierProvider.notifier).load();
    if (!mounted) return;

    // The gateway addresses message events to every participant, not just to
    // whoever has joined the room — so the inbox stays current without ever
    // joining a conversation.
    final realtime = ref.read(chatRealtimeServiceProvider);
    await realtime.connect();
    if (!mounted) return;
    _realtimeSub = realtime.events.listen((event) {
      if (!mounted) return;
      // Applied in place where it can be — a new message moves its row to
      // the top at once, presence and typing land on their row — and
      // refetched only when it cannot: a conversation not on screen yet, or
      // the socket coming back after a drop.
      final needsRefresh = ref
          .read(chatNotifierProvider.notifier)
          .applyRealtime(event);
      if (!needsRefresh) return;
      _refreshDebounce?.cancel();
      _refreshDebounce = Timer(const Duration(milliseconds: 400), () {
        if (mounted) {
          unawaited(ref.read(chatNotifierProvider.notifier).refresh());
        }
      });
    });
  }

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    // The socket is shared with the conversation screen and owned by its
    // provider, so it is not disconnected here — only this listener goes away.
    _realtimeSub?.cancel();
    super.dispose();
  }

  void _open(String chatId) {
    context.push('${RoutePaths.chatDetails}?id=$chatId').then((_) {
      // She may have read messages while she was in there.
      if (mounted) unawaited(ref.read(chatNotifierProvider.notifier).refresh());
    });
  }

  /// Long press on a row — Messenger's quick actions: set a conversation
  /// aside as unread to come back to, or clear it without opening it.
  Future<void> _onLongPress(ChatThreadEntity thread) async {
    AppHaptics.selection();
    final l10n = context.l10n;
    final action = await DsBottomSheet.choose<_RowAction>(
      context,
      title: thread.peerName?.trim().isNotEmpty == true
          ? thread.peerName
          : thread.title,
      choices: [
        DsSheetChoice(
          value: _RowAction.open,
          label: l10n.chatsOpenConversation,
          icon: Icons.forum_outlined,
        ),
        if (thread.isPinned)
          DsSheetChoice(
            value: _RowAction.unpin,
            label: l10n.chatsUnpin,
            icon: Icons.push_pin_outlined,
          )
        else
          DsSheetChoice(
            value: _RowAction.pin,
            label: l10n.chatsPin,
            icon: Icons.push_pin_rounded,
          ),
        if (thread.hasUnread)
          DsSheetChoice(
            value: _RowAction.markRead,
            label: l10n.chatsMarkRead,
            icon: Icons.mark_chat_read_outlined,
          )
        else
          DsSheetChoice(
            value: _RowAction.markUnread,
            label: l10n.chatsMarkUnread,
            icon: Icons.mark_chat_unread_outlined,
          ),
      ],
    );
    if (action == null || !mounted) return;
    final notifier = ref.read(chatNotifierProvider.notifier);
    if (action == _RowAction.pin || action == _RowAction.unpin) {
      final pinning = action == _RowAction.pin;
      final full =
          pinning &&
          ref.read(chatNotifierProvider).pinnedCount >= ChatState.maxPinned;
      final refusal = full
          ? l10n.chatsPinLimit
          : await notifier.setPinned(thread.id, pinned: pinning);
      if (refusal != null && mounted) {
        DsSnackbar.show(
          context,
          message: refusal.isEmpty ? l10n.chatsActionFailed : refusal,
          type: DsSnackbarType.warning,
        );
      }
      return;
    }
    final ok = switch (action) {
      _RowAction.open => () {
        _open(thread.id);
        return true;
      }(),
      _RowAction.markUnread => await notifier.markUnread(thread.id),
      _RowAction.markRead => await notifier.markRead(thread.id),
      _RowAction.pin || _RowAction.unpin => true,
    };
    if (!ok && mounted) {
      DsSnackbar.show(
        context,
        message: l10n.chatsActionFailed,
        type: DsSnackbarType.warning,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(chatNotifierProvider);
    final notifier = ref.read(chatNotifierProvider.notifier);
    // Sellers reach this same inbox from their workspace, and the copy has to
    // face the right way: she is answering customers, not asking boutiques.
    final isSeller = ref.watch(
      authNotifierProvider.select((s) => s.user?.isSeller ?? false),
    );

    return OharaScrollPage(
      onRefresh: notifier.refresh,
      slivers: [
        PremiumAppBar(title: l10n.chatsTitle, showBack: true),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            DsSpacing.lg,
            DsSpacing.sm,
            DsSpacing.lg,
            DsSpacing.md,
          ),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Text(
                isSeller ? l10n.chatsSubtitleSeller : l10n.chatsSubtitle,
                style: context.dsText.body.copyWith(
                  color: context.dsColors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              // The shop's away message, one tap from where she reads her
              // customers.
              if (isSeller) ...[DsGaps.vSm, const _AutoReplyLine()],
              // «تسوّقي مع صاحباتكِ» — rooms sat on one card of the closet
              // page. Group shopping is a conversation, so it lives here too.
              if (!isSeller) ...[DsGaps.vMd, const _RoomsEntry()],
              const SizedBox(height: DsSpacing.lg),
              GlassSearchBar(
                hintText: l10n.chatsSearchHint,
                onChanged: notifier.search,
              ),
              const SizedBox(height: DsSpacing.md),
              // «الكل» / «غير المقروءة» — Messenger's inbox filter.
              Wrap(
                spacing: DsSpacing.sm,
                children: [
                  DsChip(
                    label: l10n.chatsFilterAll,
                    selected: state.filter == ChatInboxFilter.all,
                    onTap: () => notifier.setFilter(ChatInboxFilter.all),
                  ),
                  DsChip(
                    label: l10n.chatsFilterUnread,
                    icon: Icons.mark_chat_unread_outlined,
                    count: state.unreadThreadCount > 0
                        ? state.unreadThreadCount
                        : null,
                    selected: state.filter == ChatInboxFilter.unread,
                    onTap: () => notifier.setFilter(ChatInboxFilter.unread),
                  ),
                ],
              ),
              const SizedBox(height: DsSpacing.md),
              const EncryptedChatBanner(),
            ]),
          ),
        ),
        ..._body(context, state, notifier, isSeller: isSeller),
      ],
    );
  }

  List<Widget> _body(
    BuildContext context,
    ChatState state,
    ChatNotifier notifier, {
    required bool isSeller,
  }) {
    final l10n = context.l10n;

    // The very first load, with nothing yet to show behind it.
    if (state.isLoading && !state.hasLoadedOnce) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator.adaptive()),
        ),
      ];
    }

    if (state.error != null && state.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: DsErrorState(
            title: l10n.chatsLoadFailed,
            message: state.error,
            retryLabel: l10n.retry,
            onRetry: notifier.load,
          ),
        ),
      ];
    }

    if (state.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: state.isSearching
              ? DsEmptyState(
                  icon: Icons.search_off_rounded,
                  title: l10n.chatsSearchEmptyTitle,
                  message: l10n.chatsSearchEmptyMessage(state.query),
                )
              // A seller has nowhere to be sent: she cannot start the
              // conversation, she can only be written to.
              : isSeller
              ? DsEmptyState(
                  icon: Icons.forum_outlined,
                  title: l10n.chatsEmptyTitle,
                  message: l10n.chatsEmptyMessageSeller,
                )
              : DsEmptyState(
                  icon: Icons.forum_outlined,
                  title: l10n.chatsEmptyTitle,
                  message: l10n.chatsEmptyMessage,
                  actionLabel: l10n.chatsEmptyAction,
                  onAction: () => context.go(RoutePaths.home),
                ),
        ),
      ];
    }

    final onlyUnread = state.filter == ChatInboxFilter.unread;

    // Nothing is waiting on her, though there are conversations.
    if (onlyUnread && state.visibleThreads.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: DsEmptyState(
            icon: Icons.mark_chat_read_outlined,
            title: l10n.chatsUnreadEmptyTitle,
            message: l10n.chatsUnreadEmptyMessage,
            actionLabel: l10n.chatsFilterAll,
            onAction: () => notifier.setFilter(ChatInboxFilter.all),
          ),
        ),
      ];
    }

    // Her pins on top, then unread letters, then the rest, each in the
    // server's order.
    final pinned = [
      for (final t in state.visibleThreads)
        if (t.isPinned) t,
    ];
    final fresh = [
      for (final t in state.visibleThreads)
        if (!t.isPinned && t.hasUnread) t,
    ];
    final earlier = [
      for (final t in state.visibleThreads)
        if (!t.isPinned && !t.hasUnread) t,
    ];
    final drafts = ref.watch(chatDraftsProvider);
    final online = [
      for (final t in state.threads)
        if (t.isOnline) t,
    ];

    Widget tile(ChatThreadEntity thread) => ChatTile(
      thread: thread,
      isTyping: state.typingChatIds.contains(thread.id),
      onTap: () => _open(thread.id),
      onLongPress: () => unawaited(_onLongPress(thread)),
      // Typing in the inbox row wins over a draft; a draft over the preview.
      draft: drafts[thread.id],
    );

    List<Widget> section(String title, List<ChatThreadEntity> threads) => [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.lg,
          DsSpacing.sm,
          DsSpacing.lg,
          DsSpacing.sm,
        ),
        sliver: SliverToBoxAdapter(child: _SectionLabel(title)),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
        sliver: SliverList.separated(
          itemCount: threads.length,
          separatorBuilder: (_, _) => DsGaps.vSm,
          itemBuilder: (context, index) => tile(threads[index]),
        ),
      ),
    ];

    return [
      // A failure while rows are already on screen is a banner, not a takeover.
      if (state.error != null)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            DsSpacing.lg,
            DsSpacing.xxxs,
            DsSpacing.lg,
            DsSpacing.md,
          ),
          sliver: SliverToBoxAdapter(
            child: DsInlineError(message: state.error!, onRetry: notifier.load),
          ),
        ),
      // Who is here right now: the quickest way back into a conversation
      // while the other side can still answer it.
      if (online.isNotEmpty && !state.isSearching && !onlyUnread)
        SliverToBoxAdapter(
          child: _OnlineRail(threads: online, onOpen: _open),
        ),
      // Under «غير المقروءة» every row is new; a heading would only repeat
      // the chip.
      if (pinned.isNotEmpty) ...section(l10n.chatsSectionPinned, pinned),
      if (fresh.isNotEmpty)
        ...section(
          onlyUnread && pinned.isEmpty ? '' : l10n.chatsSectionNew,
          fresh,
        ),
      if (earlier.isNotEmpty)
        ...section(
          // A single list needs no heading; "earlier" only means something
          // under another one.
          fresh.isEmpty && pinned.isEmpty ? '' : l10n.chatsSectionEarlier,
          earlier,
        ),
      // Room under the last letter for the floating tab bar.
      const SliverToBoxAdapter(child: SizedBox(height: DsSizes.bottomSafeGap)),
    ];
  }
}

/// «الرد التلقائي: مفعّل» — the boutique's away message at a glance; a tap
/// opens it.
class _AutoReplyLine extends ConsumerWidget {
  const _AutoReplyLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    final config = ref.watch(chatAutoReplyProvider).value;
    // Nothing to say until the server has answered.
    if (config == null) return const SizedBox.shrink();
    final on = config.enabled;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: () =>
            unawaited(AutoReplySheet.show(context, current: config)),
        icon: Icon(
          on ? Icons.smart_toy_rounded : Icons.smart_toy_outlined,
          size: DsSizes.iconSm,
          color: on ? colors.success : colors.onSurfaceVariant,
        ),
        label: Text(
          on ? l10n.chatAutoReplyOn : l10n.chatAutoReplyOff,
          style: context.dsText.labelStrong.tint(
            on ? colors.success : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

enum _RowAction { open, pin, unpin, markUnread, markRead }

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    if (title.isEmpty) return const SizedBox.shrink();
    final colors = context.dsColors;
    return Row(
      children: [
        DsBow(size: 9, color: colors.accent),
        DsGaps.hXs,
        Text(
          title,
          style: context.dsText.overline.copyWith(
            color: colors.primary,
            letterSpacing: 1.4,
          ),
        ),
      ],
    );
  }
}

/// The people here right now, as a row of framed portraits.
class _OnlineRail extends StatelessWidget {
  const _OnlineRail({required this.threads, required this.onOpen});

  final List<ChatThreadEntity> threads;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            DsSpacing.lg,
            DsSpacing.xs,
            DsSpacing.lg,
            DsSpacing.sm,
          ),
          child: _SectionLabel(l10n.chatsOnlineRail),
        ),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
            itemCount: threads.length,
            separatorBuilder: (_, _) => DsGaps.hMd,
            itemBuilder: (context, index) {
              final thread = threads[index];
              final name = thread.peerName?.trim().isNotEmpty == true
                  ? thread.peerName!
                  : (thread.title.isNotEmpty
                        ? thread.title
                        : l10n.chatUntitled);
              return SizedBox(
                width: 64,
                child: Column(
                  children: [
                    FrameAvatar(
                      name: name,
                      imageUrl: thread.avatarUrl.isEmpty
                          ? null
                          : thread.avatarUrl,
                      width: 56,
                      isOnline: true,
                      lit: thread.hasUnread,
                      onTap: () => onOpen(thread.id),
                    ),
                    DsGaps.vXxs,
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: context.dsText.caption,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        DsGaps.vXs,
      ],
    );
  }
}

/// Opens her shopping rooms — and, from there, a new one with her friends.
class _RoomsEntry extends StatelessWidget {
  const _RoomsEntry();

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return Material(
      color: c.primaryContainer,
      borderRadius: DsRadius.borderXxl,
      child: InkWell(
        borderRadius: DsRadius.borderXxl,
        onTap: () => context.push(RoutePaths.rooms),
        child: Padding(
          padding: const EdgeInsets.all(DsSpacing.md),
          child: Row(
            children: [
              Icon(Icons.groups_rounded, color: c.primary),
              DsGaps.hSm,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.chatsRoomsEntryTitle,
                      style: context.dsText.labelStrong,
                    ),
                    DsGaps.vXxs,
                    Text(
                      l10n.chatsRoomsEntryBody,
                      style: context.dsText.caption.tint(c.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.add_circle_rounded, color: c.primary),
            ],
          ),
        ),
      ),
    );
  }
}
