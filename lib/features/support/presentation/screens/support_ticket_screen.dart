import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/support/domain/entities/support_ticket.dart';
import 'package:ohara/features/support/presentation/providers/support_providers.dart';
import 'package:ohara/features/support/presentation/widgets/support_labels.dart';

/// One conversation with support: what was said, and the field to say more.
///
/// Deliberately plain next to the boutique chat — no attachments, no typing
/// indicator. A support thread is read in two sittings a day apart, and what
/// matters is that the answer is there when she comes back, which the
/// notification brings her to.
class SupportTicketScreen extends ConsumerWidget {
  const SupportTicketScreen({super.key, required this.ticketId});

  final String ticketId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    final async = ref.watch(supportTicketProvider(ticketId));
    final detail = async.value;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: OharaAppBar(
        title: detail?.ticket.subject ?? l10n.supportTitle,
        actions: [
          if (detail != null && detail.ticket.status.acceptsReplies)
            IconButton(
              tooltip: l10n.supportClose,
              icon: const Icon(Icons.check_circle_outline_rounded),
              onPressed: () => _confirmClose(context, ref),
            ),
        ],
      ),
      body: switch (async) {
        AsyncValue(:final value?) => _Conversation(
          ticketId: ticketId,
          detail: value,
        ),
        AsyncValue(hasError: true) => DsErrorState(
          message: l10n.supportTicketLoadError,
          onRetry: () => ref.invalidate(supportTicketProvider(ticketId)),
        ),
        _ => const Center(child: DsLoadingIndicator()),
      },
    );
  }

  Future<void> _confirmClose(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmed = await DsDialog.confirm(
      context,
      title: l10n.supportCloseTitle,
      message: l10n.supportCloseBody,
      confirmLabel: l10n.supportCloseConfirm,
      cancelLabel: l10n.supportCloseKeep,
    );
    if (!confirmed) return;
    try {
      await ref.read(supportActionsProvider).close(ticketId);
    } catch (_) {
      if (context.mounted) DsSnackbar.error(context, l10n.supportActionFailed);
    }
  }
}

class _Conversation extends StatelessWidget {
  const _Conversation({required this.ticketId, required this.detail});

  final String ticketId;
  final SupportTicketDetail detail;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ticket = detail.ticket;
    // Newest at the bottom, where the composer is, and the list opens there.
    final messages = detail.messages.reversed.toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            DsSpacing.lg,
            DsSpacing.sm,
            DsSpacing.lg,
            0,
          ),
          child: Row(
            children: [
              Icon(
                supportCategoryIcon(ticket.category),
                size: DsSizes.iconXs,
                color: context.dsColors.onSurfaceVariant,
              ),
              DsGaps.hXs,
              Expanded(
                child: Text(
                  l10n.supportCategoryLabel(ticket.category),
                  style: context.dsText.caption,
                ),
              ),
              DsBadge(
                label: l10n.supportStatusLabel(ticket.status),
                tone: supportStatusTone(ticket.status),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            reverse: true,
            padding: const EdgeInsets.all(DsSpacing.lg),
            itemCount: messages.length,
            separatorBuilder: (_, _) => DsGaps.vSm,
            itemBuilder: (context, index) => _Bubble(message: messages[index]),
          ),
        ),
        if (ticket.status.acceptsReplies)
          _ReplyBar(ticketId: ticketId)
        else
          const _ClosedBar(),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final SupportMessage message;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final mine = message.isMine;
    final time = formatRelativeTime(context.l10n, message.createdAt);

    return Align(
      // Hers on the end side, the team's on the start — the convention of
      // every chat she already uses, mirrored for Arabic by directionality.
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: DsSpacing.md,
            vertical: DsSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: mine ? colors.primary : colors.surfaceVariant,
            borderRadius: BorderRadius.circular(DsRadius.lg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (message.fromSupport)
                Padding(
                  padding: const EdgeInsets.only(bottom: DsSpacing.xxs),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.support_agent_rounded,
                        size: DsSizes.iconXxs,
                        color: colors.primary,
                      ),
                      DsGaps.hXxs,
                      Text(
                        context.l10n.supportFromTeam,
                        style: context.dsText.caption.semibold.tint(
                          colors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              Text(
                message.body,
                style: context.dsText.body.tint(
                  mine ? colors.onPrimary : colors.onSurface,
                ),
              ),
              DsGaps.vXxs,
              Text(
                time,
                style: context.dsText.caption.tint(
                  mine
                      ? colors.onPrimary.withValues(alpha: 0.8)
                      : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReplyBar extends ConsumerStatefulWidget {
  const _ReplyBar({required this.ticketId});

  final String ticketId;

  @override
  ConsumerState<_ReplyBar> createState() => _ReplyBarState();
}

class _ReplyBarState extends ConsumerState<_ReplyBar> {
  final _controller = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send([String? _]) async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref.read(supportActionsProvider).reply(widget.ticketId, text);
      _controller.clear();
    } catch (_) {
      // What she wrote stays in the field, so a retry is one tap.
      if (mounted) DsSnackbar.error(context, context.l10n.supportSendFailed);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;

    return Container(
      padding: EdgeInsets.only(
        left: DsSpacing.md,
        right: DsSpacing.md,
        top: DsSpacing.sm,
        bottom: DsSpacing.sm + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: DsComposerField(
              controller: _controller,
              hint: context.l10n.supportReplyHint,
              shape: DsComposerShape.panel,
              maxLength: 2000,
              enabled: !_sending,
              onSubmitted: _send,
            ),
          ),
          DsGaps.hXs,
          _sending
              ? const SizedBox.square(
                  dimension: DsSizes.controlMd,
                  child: DsLoadingIndicator(),
                )
              : DsIconButton(
                  icon: Icons.send_rounded,
                  tooltip: context.l10n.supportSend,
                  onPressed: _send,
                ),
        ],
      ),
    );
  }
}

class _ClosedBar extends StatelessWidget {
  const _ClosedBar();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(
        left: DsSpacing.lg,
        right: DsSpacing.lg,
        top: DsSpacing.md,
        bottom: DsSpacing.md + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.supportClosedNotice,
            textAlign: TextAlign.center,
            style: context.dsText.body.tint(colors.onSurfaceVariant),
          ),
          DsGaps.vSm,
          DsButton(
            label: l10n.supportNewConversation,
            variant: DsButtonVariant.tonal,
            size: DsButtonSize.sm,
            onPressed: () => context.push(RoutePaths.supportNew),
          ),
        ],
      ),
    );
  }
}
