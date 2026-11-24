import 'dart:async';

import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/platform/app_version.dart';
import 'package:url_launcher/url_launcher.dart';

/// Covers the whole app once the server has said this build is too old.
///
/// Raised by `AppVersionInterceptor` on an HTTP 426 from any request. Above
/// the app lock and every route, like the lock itself: a build the server no
/// longer answers cannot do anything useful, and a half-working screen behind
/// a snackbar is worse than one clear sentence and a way out.
///
/// «جرّبي مرة تانية» lowers the cover and lets the next request ask again —
/// for when the minimum was set by mistake and has since been lowered. If it
/// still stands, the next call raises the cover straight back.
class UpdateRequiredGate extends StatelessWidget {
  const UpdateRequiredGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<UpdateRequirement?>(
      valueListenable: AppVersion.updateRequired,
      builder: (context, requirement, _) {
        final blocked = requirement != null;
        return Stack(
          children: [
            // Not interactive and not read aloud while covered.
            ExcludeSemantics(
              excluding: blocked,
              child: AbsorbPointer(absorbing: blocked, child: child),
            ),
            if (blocked)
              Positioned.fill(
                child: _UpdateScreen(requirement: requirement),
              ),
          ],
        );
      },
    );
  }
}

class _UpdateScreen extends StatelessWidget {
  const _UpdateScreen({required this.requirement});

  final UpdateRequirement requirement;

  /// Only a real store page — the link comes from server config, and a
  /// button that opens whatever it is handed is not one to put in front of
  /// every user at once.
  Uri? get _store {
    final raw = requirement.storeUrl;
    if (raw == null) return null;
    final uri = Uri.tryParse(raw);
    return uri != null && uri.scheme == 'https' && uri.hasAuthority ? uri : null;
  }

  Future<void> _openStore(BuildContext context, Uri store) async {
    final opened = await launchUrl(store, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      DsSnackbar.error(context, context.l10n.appUpdateRequiredNoStore);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    final store = _store;
    final minimum = requirement.minVersion;

    return Material(
      color: colors.background,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(DsSpacing.xl),
          child: Column(
            children: [
              const Spacer(),
              Icon(
                Icons.system_update_rounded,
                size: DsSizes.iconHero,
                color: colors.primary,
              ),
              DsGaps.vLg,
              Text(
                l10n.appUpdateRequiredTitle,
                textAlign: TextAlign.center,
                style: context.dsText.sectionTitle.bold.tint(colors.onSurface),
              ),
              DsGaps.vXs,
              Text(
                l10n.appUpdateRequiredBody,
                textAlign: TextAlign.center,
                style: context.dsText.body.tint(colors.onSurfaceVariant),
              ),
              if (minimum != null) ...[
                DsGaps.vXs,
                Text(
                  l10n.appUpdateRequiredVersion(minimum),
                  textAlign: TextAlign.center,
                  style: context.dsText.bodySmall.tint(colors.onSurfaceVariant),
                ),
              ],
              const Spacer(),
              if (store != null)
                PrimaryButton(
                  label: l10n.appUpdateRequiredButton,
                  icon: Icons.download_rounded,
                  onPressed: () => unawaited(_openStore(context, store)),
                )
              else
                Text(
                  l10n.appUpdateRequiredNoStore,
                  textAlign: TextAlign.center,
                  style: context.dsText.bodySmall.tint(colors.onSurfaceVariant),
                ),
              DsGaps.vSm,
              TextButton(
                onPressed: () => AppVersion.updateRequired.value = null,
                child: Text(l10n.appUpdateRequiredRetry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
