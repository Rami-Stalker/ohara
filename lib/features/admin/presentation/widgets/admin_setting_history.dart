import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/failure_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';
import 'package:ohara/features/admin/presentation/providers/admin_provider.dart';

/// A setting's earlier values, each one a tap from being put back.
///
/// Resolves `true` when something was restored or sent for approval, so the
/// settings list behind it knows to reload.
Future<bool?> showAdminSettingHistory({
  required BuildContext context,
  required String settingKey,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SettingHistorySheet(settingKey: settingKey),
  );
}

class _SettingHistorySheet extends ConsumerStatefulWidget {
  const _SettingHistorySheet({required this.settingKey});

  final String settingKey;

  @override
  ConsumerState<_SettingHistorySheet> createState() =>
      _SettingHistorySheetState();
}

class _SettingHistorySheetState extends ConsumerState<_SettingHistorySheet> {
  late Future<List<AdminSettingVersion>> _versions = _load();

  /// The version being restored, so its button spins and the rest wait.
  String? _restoring;

  Future<List<AdminSettingVersion>> _load() async {
    final result = await ref
        .read(adminRepositoryProvider)
        .settingHistory(widget.settingKey);
    return result.when(
      success: (versions) => versions,
      error: (failure) => throw FailureException(failure),
    );
  }

  Future<void> _restore(AdminSettingVersion version) async {
    setState(() => _restoring = version.id);
    final result = await ref
        .read(adminRepositoryProvider)
        .rollbackSetting(widget.settingKey, version.id);
    if (!mounted) return;
    final l10n = context.l10n;
    result.when(
      success: (held) {
        DsSnackbar.show(
          context,
          message: held ? l10n.adminApprovalSent : l10n.adminSettingRestored,
          type: DsSnackbarType.success,
        );
        Navigator.pop(context, true);
      },
      error: (failure) {
        setState(() {
          _restoring = null;
          // Whatever happened, show what is true now.
          _versions = _load();
        });
        DsSnackbar.show(
          context,
          message: failure.message,
          type: DsSnackbarType.error,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.console;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, controller) => Padding(
        padding: DsSpacing.paddingLg,
        child: FutureBuilder<List<AdminSettingVersion>>(
          future: _versions,
          builder: (context, snapshot) {
            final header = Text(
              l10n.adminSettingHistoryTitle(widget.settingKey),
              style: context.dsText.sectionTitle.bold.tint(palette.ink),
            );
            if (snapshot.connectionState != ConnectionState.done) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const Expanded(child: Center(child: DsLoadingIndicator())),
                ],
              );
            }
            if (snapshot.hasError) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  DsGaps.vLg,
                  Text(
                    messageOf(snapshot.error!),
                    style: context.dsText.body.tint(palette.critical),
                  ),
                ],
              );
            }
            final versions = snapshot.data ?? const [];
            return ListView(
              controller: controller,
              children: [
                header,
                DsGaps.vLg,
                for (final version in versions) ...[
                  _VersionTile(
                    version: version,
                    busy: _restoring == version.id,
                    onRestore: version.current || _restoring != null
                        ? null
                        : () => _restore(version),
                  ),
                  DsGaps.vSm,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _VersionTile extends StatelessWidget {
  const _VersionTile({
    required this.version,
    required this.busy,
    required this.onRestore,
  });

  final AdminSettingVersion version;
  final bool busy;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.console;
    final value = version.value;
    final shown = version.sensitive || value == null
        ? l10n.adminSettingHidden
        : value is String
        ? value
        : const JsonEncoder.withIndent('  ').convert(value);
    final when = version.createdAt;
    final by = version.changedByName;

    return CourtPanel(
      padding: DsSpacing.paddingMd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: DsSpacing.xs,
            runSpacing: DsSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (when != null)
                AdminMetricPill(label: formatRelativeTime(l10n, when)),
              if (by != null && by.isNotEmpty)
                AdminMetricPill(label: l10n.adminSettingChangedBy(by)),
              if (version.restoredFrom != null)
                AdminMetricPill(label: l10n.adminSettingWasRollback),
              if (version.current)
                CourtStatusPill(
                  label: l10n.adminSettingCurrent,
                  color: palette.positive,
                ),
            ],
          ),
          DsGaps.vSm,
          SelectableText(
            shown,
            style: context.dsText.caption.tint(
              version.sensitive ? palette.muted : palette.ink,
            ),
          ),
          if (!version.current) ...[
            DsGaps.vSm,
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: busy
                  ? const SizedBox.square(
                      dimension: DsSizes.iconMd,
                      child: DsLoadingIndicator(),
                    )
                  : OutlinedButton.icon(
                      onPressed: onRestore,
                      icon: const Icon(Icons.restore_rounded),
                      label: Text(l10n.adminSettingRestore),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
