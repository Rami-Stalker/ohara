import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/features/chat/presentation/providers/chat_provider.dart';

/// The shop's away message as the server has it, for the inbox's line
/// «الرد التلقائي: مفعّل». Refreshed after she saves.
final chatAutoReplyProvider =
    FutureProvider.autoDispose<({bool enabled, String message})?>((ref) async {
      final result = await ref.read(chatAutoReplyUseCasesProvider).load();
      return switch (result) {
        Success(:final data) => data,
        Error() => null,
      };
    });

/// «الرد التلقائي» — the boutique's away message: on or off, and its words.
abstract final class AutoReplySheet {
  static Future<void> show(
    BuildContext context, {
    required ({bool enabled, String message}) current,
  }) {
    final l10n = context.l10n;
    return DsBottomSheet.showTitled<void>(
      context,
      title: l10n.chatAutoReplyTitle,
      subtitle: l10n.chatAutoReplyHint,
      child: _AutoReplyForm(current: current),
    );
  }
}

class _AutoReplyForm extends ConsumerStatefulWidget {
  const _AutoReplyForm({required this.current});

  final ({bool enabled, String message}) current;

  @override
  ConsumerState<_AutoReplyForm> createState() => _AutoReplyFormState();
}

class _AutoReplyFormState extends ConsumerState<_AutoReplyForm> {
  late bool _enabled = widget.current.enabled;
  late final _text = TextEditingController(text: widget.current.message);
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final result = await ref
        .read(chatAutoReplyUseCasesProvider)
        .save(enabled: _enabled, message: _text.text.trim());
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case Success():
        ref.invalidate(chatAutoReplyProvider);
        DsSnackbar.show(
          context,
          message: context.l10n.chatAutoReplySaved,
          type: DsSnackbarType.success,
        );
        Navigator.of(context).pop();
      case Error(:final failure):
        DsSnackbar.show(
          context,
          message: failure.message,
          type: DsSnackbarType.warning,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.chatAutoReplyEnable,
                style: context.dsText.labelStrong,
              ),
            ),
            PearlSwitch(
              value: _enabled,
              semanticLabel: l10n.chatAutoReplyEnable,
              onChanged: (value) => setState(() => _enabled = value),
            ),
          ],
        ),
        DsGaps.vMd,
        DsInputField(
          controller: _text,
          hint: l10n.chatAutoReplyFieldHint,
          maxLines: 4,
          minLines: 2,
          maxLength: 500,
          enabled: !_saving,
        ),
        DsGaps.vLg,
        DsButton(
          label: l10n.chatAutoReplySave,
          isLoading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}
