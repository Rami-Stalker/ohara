import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/settings/presentation/widgets/push_ask_sheet.dart';
import 'package:ohara/features/support/domain/entities/support_ticket.dart';
import 'package:ohara/features/support/presentation/providers/support_providers.dart';
import 'package:ohara/features/support/presentation/widgets/support_labels.dart';

/// Opening a conversation with support.
///
/// Reached from the support centre with nothing filled in, or from an order
/// with the topic and subject already set to that order — a complaint about a
/// parcel should not start with her retyping its number.
class SupportNewTicketScreen extends ConsumerStatefulWidget {
  const SupportNewTicketScreen({
    super.key,
    this.initialCategory,
    this.initialSubject,
  });

  final SupportCategory? initialCategory;
  final String? initialSubject;

  @override
  ConsumerState<SupportNewTicketScreen> createState() =>
      _SupportNewTicketScreenState();
}

class _SupportNewTicketScreenState
    extends ConsumerState<SupportNewTicketScreen> {
  final _form = GlobalKey<FormState>();
  late final _subject = TextEditingController(text: widget.initialSubject);
  final _body = TextEditingController();
  late SupportCategory _category =
      widget.initialCategory ?? SupportCategory.order;
  bool _sending = false;

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || !(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    try {
      final detail = await ref
          .read(supportActionsProvider)
          .open(
            SupportTicketDraft(
              subject: _subject.text,
              body: _body.text,
              category: _category,
            ),
          );
      if (!mounted) return;
      DsSnackbar.success(context, context.l10n.supportSent);
      await maybeAskForPush(context, ref, PushAskMoment.support);
      if (!mounted) return;
      // Into the conversation she just started, in place of the form — back
      // from there is the support centre, not a form already sent.
      context.pushReplacement(RoutePaths.supportTicketOf(detail.ticket.id));
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
      DsSnackbar.error(context, context.l10n.supportSendFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: OharaAppBar(title: l10n.supportNewConversation),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(DsSpacing.lg),
          children: [
            Text(
              l10n.supportTopicLabel,
              style: context.dsText.tileTitle.bold.tint(colors.onSurface),
            ),
            DsGaps.vSm,
            Wrap(
              spacing: DsSpacing.xs,
              runSpacing: DsSpacing.xs,
              children: [
                for (final category in SupportCategory.values)
                  DsChip(
                    label: l10n.supportCategoryLabel(category),
                    icon: supportCategoryIcon(category),
                    selected: category == _category,
                    onTap: () => setState(() => _category = category),
                  ),
              ],
            ),
            DsGaps.vLg,
            DsInputField(
              controller: _subject,
              label: l10n.supportSubjectLabel,
              hint: l10n.supportSubjectHint,
              maxLength: 140,
              textInputAction: TextInputAction.next,
              validator: (value) => (value?.trim().length ?? 0) < 3
                  ? l10n.supportSubjectTooShort
                  : null,
            ),
            DsGaps.vMd,
            DsInputField(
              controller: _body,
              label: l10n.supportBodyLabel,
              hint: l10n.supportBodyHint,
              minLines: 5,
              maxLines: 10,
              maxLength: 2000,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              validator: (value) => (value?.trim().length ?? 0) < 2
                  ? l10n.supportBodyTooShort
                  : null,
            ),
            DsGaps.vXl,
            PrimaryButton(
              label: l10n.supportSend,
              icon: Icons.send_rounded,
              isLoading: _sending,
              onPressed: _sending ? null : _send,
            ),
          ],
        ),
      ),
    );
  }
}
