import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/failure_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/seller_quick_replies/domain/entities/quick_reply.dart';
import 'package:ohara/features/seller_quick_replies/presentation/providers/quick_replies_provider.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// «ردود جاهزة» — picks one of the shop's ready replies and hands its text
/// back, with the customer's first name filled in, for the composer. Nothing
/// is sent from here: she reads it in her own words before it goes.
///
/// Her replies are kept here too — added, edited, removed — so the place she
/// notices one is missing is the place she can write it.
class QuickRepliesSheet extends ConsumerWidget {
  const QuickRepliesSheet({super.key, this.customerName});

  final String? customerName;

  static Future<String?> show(BuildContext context, {String? customerName}) =>
      DsBottomSheet.show<String>(
        context,
        builder: (_) => QuickRepliesSheet(customerName: customerName),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final replies = ref.watch(quickRepliesProvider);

    return DsSheetScaffold(
      title: l10n.quickRepliesTitle,
      subtitle: l10n.quickRepliesBlurb,
      child: replies.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(DsSpacing.xl),
          child: DsLoadingIndicator(),
        ),
        error: (error, _) => DsErrorState(
          message: messageOf(error),
          onRetry: () => ref.invalidate(quickRepliesProvider),
        ),
        data: (rows) => _Body(replies: rows, customerName: customerName),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.replies, required this.customerName});

  final List<QuickReply> replies;
  final String? customerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final palette = context.atelier;
    final atLimit = replies.length >= QuickReply.limit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (replies.isEmpty) ...[
          Text(
            l10n.quickRepliesStarters,
            style: context.dsText.labelStrong.tint(palette.ink),
          ),
          DsGaps.vSm,
          for (final starter in _starters(
            l10n,
            QuickReply.tokenFor(Localizations.localeOf(context).languageCode),
          ))
            _ReplyRow(
              title: starter.title,
              body: starter.body,
              trailing: Icon(Icons.add_rounded, color: palette.primary),
              onTap: () => _guard(
                context,
                () => ref
                    .read(quickRepliesProvider.notifier)
                    .add(title: starter.title, body: starter.body),
              ),
            ),
        ] else
          for (final reply in replies)
            _ReplyRow(
              title: reply.title,
              body: reply.fill(customerName),
              onTap: () {
                ref.read(quickRepliesProvider.notifier).markUsed(reply.id);
                Navigator.of(context).pop(reply.fill(customerName));
              },
              trailing: PopupMenuButton<bool>(
                icon: Icon(Icons.more_vert_rounded, color: palette.muted),
                onSelected: (edit) => edit
                    ? _edit(context, ref, reply)
                    : _guard(
                        context,
                        () => ref
                            .read(quickRepliesProvider.notifier)
                            .remove(reply.id),
                      ),
                itemBuilder: (_) => [
                  PopupMenuItem(value: true, child: Text(l10n.quickRepliesEditAction)),
                  PopupMenuItem(value: false, child: Text(l10n.delete)),
                ],
              ),
            ),
        DsGaps.vMd,
        DsButton(
          label: l10n.quickRepliesNew,
          icon: Icons.add_rounded,
          variant: DsButtonVariant.secondary,
          onPressed: atLimit ? null : () => _edit(context, ref, null),
        ),
        if (atLimit) ...[
          DsGaps.vXs,
          Text(
            l10n.quickRepliesLimit(QuickReply.limit),
            textAlign: TextAlign.center,
            style: context.dsText.caption.tint(palette.muted),
          ),
        ],
      ],
    );
  }

  static List<({String title, String body})> _starters(
    AppLocalizations l10n,
    String token,
  ) => [
    (
      title: l10n.quickReplyStarterStockTitle,
      body: l10n.quickReplyStarterStock(token),
    ),
    (
      title: l10n.quickReplyStarterDeliveryTitle,
      body: l10n.quickReplyStarterDelivery,
    ),
    (
      title: l10n.quickReplyStarterSizeTitle,
      body: l10n.quickReplyStarterSize,
    ),
    (
      title: l10n.quickReplyStarterThanksTitle,
      body: l10n.quickReplyStarterThanks(token),
    ),
  ];

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    QuickReply? reply,
  ) async {
    final result = await DsBottomSheet.show<({String title, String body})>(
      context,
      builder: (_) => _ReplyEditor(reply: reply),
    );
    if (result == null || !context.mounted) return;
    final notifier = ref.read(quickRepliesProvider.notifier);
    await _guard(
      context,
      () => reply == null
          ? notifier.add(title: result.title, body: result.body)
          : notifier.edit(reply.id, title: result.title, body: result.body),
    );
  }

  /// Runs a write and tells her, in the sheet, when the server refused it.
  static Future<void> _guard(
    BuildContext context,
    Future<void> Function() write,
  ) async {
    try {
      await write();
    } catch (error) {
      if (!context.mounted) return;
      DsSnackbar.show(
        context,
        message: messageOf(error),
        type: DsSnackbarType.error,
      );
    }
  }
}

/// One reply: its name, and the text as it would go out. Painted on its own
/// [Material] so the tap ripple shows over the tinted row.
class _ReplyRow extends StatelessWidget {
  const _ReplyRow({
    required this.title,
    required this.body,
    required this.onTap,
    required this.trailing,
  });

  final String title;
  final String body;
  final VoidCallback onTap;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.atelier;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.xs),
      child: Material(
        color: context.dsColors.surfaceVariant,
        borderRadius: DsRadius.borderLg,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              DsSpacing.md,
              DsSpacing.sm,
              DsSpacing.xs,
              DsSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: context.dsText.labelStrong.tint(palette.ink),
                      ),
                      DsGaps.vXxs,
                      Text(
                        body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.dsText.caption.tint(palette.muted),
                      ),
                    ],
                  ),
                ),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Writes or edits one reply. Pops its title and body, trimmed.
class _ReplyEditor extends StatefulWidget {
  const _ReplyEditor({this.reply});

  final QuickReply? reply;

  @override
  State<_ReplyEditor> createState() => _ReplyEditorState();
}

class _ReplyEditorState extends State<_ReplyEditor> {
  late final _title = TextEditingController(text: widget.reply?.title);
  late final _body = TextEditingController(text: widget.reply?.body);

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final title = _title.text.trim();
    final body = _body.text.trim();
    final ready = title.isNotEmpty && body.isNotEmpty;

    return DsSheetScaffold(
      title: widget.reply == null ? l10n.quickRepliesNew : l10n.quickRepliesEdit,
      subtitle: l10n.quickRepliesNameHint(
        QuickReply.tokenFor(Localizations.localeOf(context).languageCode),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DsInputField(
            controller: _title,
            label: l10n.quickRepliesFieldTitle,
            maxLength: QuickReply.maxTitle,
            autofocus: widget.reply == null,
            onChanged: (_) => setState(() {}),
          ),
          DsGaps.vSm,
          DsInputField(
            controller: _body,
            label: l10n.quickRepliesFieldBody,
            maxLength: QuickReply.maxBody,
            minLines: 3,
            maxLines: 6,
            keyboardType: TextInputType.multiline,
            onChanged: (_) => setState(() {}),
          ),
          DsGaps.vMd,
          DsButton(
            label: l10n.saveChanges,
            onPressed: ready
                ? () => Navigator.of(context).pop((title: title, body: body))
                : null,
          ),
        ],
      ),
    );
  }
}
