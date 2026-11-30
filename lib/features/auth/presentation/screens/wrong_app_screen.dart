import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/config/app_edition.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';

/// Signed in with an account this edition of the app does not serve.
class WrongAppScreen extends ConsumerWidget {
  const WrongAppScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final isStaffApp = AppEdition.current == AppEdition.admin;
    final busy = ref.watch(authNotifierProvider.select((a) => a.isLoading));

    return AuthStage(
      children: [
        const Spacer(),
        const AuthEmblem(icon: Icons.admin_panel_settings_rounded),
        AuthHeading(
          eyebrow: l10n.adminPanel,
          title: isStaffApp ? l10n.wrongAppStaffTitle : l10n.wrongAppStoreTitle,
          subtitle: isStaffApp
              ? l10n.wrongAppStaffBody
              : l10n.wrongAppStoreBody,
        ),
        DsGaps.vXl,
        PrimaryButton(
          label: l10n.signOut,
          icon: Icons.logout_rounded,
          // The guard moves on by itself once the session is gone.
          onPressed: busy
              ? null
              : () => unawaited(
                  ref.read(authNotifierProvider.notifier).logout(),
                ),
        ),
        const Spacer(flex: 2),
      ],
    );
  }
}
