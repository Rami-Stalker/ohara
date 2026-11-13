import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';
import 'package:ohara/features/admin/presentation/providers/admin_provider.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// The audit trail's two tools: proving it is whole, and taking a copy.
///
/// Both sit on the audit screen's header. The copy carries each line's hash,
/// and the check reports the newest one — together they let an auditor
/// prove later that what she was shown today was not rewritten since.
class AdminAuditTools extends ConsumerStatefulWidget {
  const AdminAuditTools({super.key, required this.query, required this.severity});

  /// What the screen is filtered by, so the copy is of what she is reading.
  final String query;
  final String? severity;

  @override
  ConsumerState<AdminAuditTools> createState() => _AdminAuditToolsState();
}

class _AdminAuditToolsState extends ConsumerState<AdminAuditTools> {
  bool _verifying = false;
  bool _exporting = false;

  Future<void> _verify() async {
    setState(() => _verifying = true);
    final result = await ref.read(adminRepositoryProvider).verifyAuditChain();
    if (!mounted) return;
    setState(() => _verifying = false);
    result.when(
      success: (verdict) => showDialog<void>(
        context: context,
        builder: (_) => _VerdictDialog(verdict: verdict),
      ),
      error: (failure) => DsSnackbar.show(
        context,
        message: failure.message,
        type: DsSnackbarType.error,
      ),
    );
  }

  Future<void> _export() async {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    setState(() => _exporting = true);
    final result = await ref
        .read(adminRepositoryProvider)
        .exportAuditLogs(query: widget.query, severity: widget.severity);
    if (!mounted) return;
    setState(() => _exporting = false);
    await result.when(
      success: (file) async {
        try {
          final directory = await getTemporaryDirectory();
          final path = p.join(directory.path, file.filename);
          await File(path).writeAsBytes(file.bytes, flush: true);
          await SharePlus.instance.share(
            ShareParams(
              files: [XFile(path, name: file.filename)],
              sharePositionOrigin: origin,
            ),
          );
        } catch (error) {
          if (!mounted) return;
          DsSnackbar.show(
            context,
            message: context.l10n.adminAuditExportFailed,
            type: DsSnackbarType.error,
          );
        }
      },
      error: (failure) async => DsSnackbar.show(
        context,
        message: failure.message,
        type: DsSnackbarType.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget busy() => const SizedBox.square(
      dimension: DsSizes.iconMd,
      child: DsLoadingIndicator(),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: l10n.adminAuditVerify,
          onPressed: _verifying ? null : _verify,
          icon: _verifying ? busy() : const Icon(Icons.verified_rounded),
        ),
        IconButton(
          tooltip: l10n.adminAuditExport,
          onPressed: _exporting ? null : _export,
          icon: _exporting ? busy() : const Icon(Icons.download_rounded),
        ),
      ],
    );
  }
}

class _VerdictDialog extends StatelessWidget {
  const _VerdictDialog({required this.verdict});

  final AdminAuditVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.console;
    final head = verdict.headHash;
    final faults = [
      if (verdict.alteredAt != null) l10n.adminAuditAltered(verdict.alteredAt!),
      if (verdict.brokenAt != null) l10n.adminAuditBroken(verdict.brokenAt!),
      if (verdict.unexplainedRemovalAt != null)
        l10n.adminAuditRemoved(verdict.unexplainedRemovalAt!),
      if (verdict.unchained > 0) l10n.adminAuditUnchained(verdict.unchained),
    ];

    return AlertDialog(
      icon: Icon(
        verdict.intact ? Icons.verified_rounded : Icons.gpp_bad_rounded,
        color: verdict.intact ? palette.positive : palette.critical,
        size: DsSizes.iconXl,
      ),
      title: Text(
        verdict.intact ? l10n.adminAuditIntact : l10n.adminAuditNotIntact,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.adminAuditChecked(verdict.lines, verdict.pruned),
              style: context.dsText.body.tint(palette.muted),
            ),
            for (final fault in faults) ...[
              DsGaps.vSm,
              Text(fault, style: context.dsText.body.tint(palette.critical)),
            ],
            if (head != null) ...[
              DsGaps.vLg,
              Text(
                l10n.adminAuditHead,
                style: context.dsText.caption.tint(palette.muted),
              ),
              DsGaps.vXs,
              // Selectable and copyable: it is meant to be written down
              // somewhere the database cannot reach.
              SelectableText(
                head,
                style: context.dsText.caption.tint(palette.ink),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (head != null)
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: head));
              DsSnackbar.show(
                context,
                message: l10n.adminAuditHeadCopied,
                type: DsSnackbarType.success,
              );
            },
            child: Text(l10n.adminAuditCopyHead),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}
