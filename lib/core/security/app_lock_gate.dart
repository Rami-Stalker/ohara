import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/security/app_lock.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';

/// Draws «التطبيق مقفول» over everything while [appLockProvider] says so.
///
/// Above the navigator rather than a route, so nothing — a deep link, a
/// notification tap, the back button — can reach a screen around it. The
/// app underneath stays built: unlocking puts her back exactly where she was.
///
/// Only for a signed-in account. A guest has nothing of hers to protect, and
/// signing out clears the choice so the next account starts without it.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
  bool _prompted = false;

  /// The last attempt did not confirm her — said on the lock screen itself,
  /// since a snackbar would sit underneath it.
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider.notifier);
    switch (state) {
      case AppLifecycleState.resumed:
        lock.onForeground();
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        lock.onBackground();
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _unlock() async {
    final reason = context.l10n.appLockReason;
    final ok = await ref.read(appLockProvider.notifier).unlock(reason);
    if (mounted) setState(() => _failed = !ok);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authNotifierProvider.select((s) => s.user?.id), (before, now) {
      if (before != null && now == null) {
        unawaited(ref.read(appLockProvider.notifier).clear());
      }
    });

    final signedIn = ref.watch(
      authNotifierProvider.select((s) => s.isAuthenticated),
    );
    final locked = signedIn && ref.watch(appLockProvider).locked;

    if (!locked) {
      _prompted = false;
      _failed = false;
    } else if (!_prompted) {
      // Ask straight away rather than waiting for a tap: opening the app is
      // the request. The button stays for when she cancels the first prompt.
      _prompted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_unlock());
      });
    }

    return Stack(
      children: [
        // Not interactive and not read aloud while locked.
        ExcludeSemantics(
          excluding: locked,
          child: AbsorbPointer(absorbing: locked, child: widget.child),
        ),
        if (locked)
          Positioned.fill(
            child: _LockScreen(onUnlock: _unlock, failed: _failed),
          ),
      ],
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.onUnlock, required this.failed});

  final VoidCallback onUnlock;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;

    return Material(
      color: colors.background,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(DsSpacing.xl),
          child: Column(
            children: [
              const Spacer(),
              Icon(
                Icons.lock_rounded,
                size: DsSizes.iconHero,
                color: colors.primary,
              ),
              DsGaps.vLg,
              Text(
                l10n.appLockLockedTitle,
                textAlign: TextAlign.center,
                style: context.dsText.sectionTitle.bold.tint(colors.onSurface),
              ),
              DsGaps.vXs,
              Text(
                l10n.appLockLockedBody,
                textAlign: TextAlign.center,
                style: context.dsText.body.tint(colors.onSurfaceVariant),
              ),
              const Spacer(),
              if (failed) ...[
                Text(
                  l10n.appLockFailed,
                  textAlign: TextAlign.center,
                  style: context.dsText.bodySmall.tint(colors.errorInk),
                ),
                DsGaps.vSm,
              ],
              PrimaryButton(
                label: l10n.appLockUnlock,
                icon: Icons.fingerprint_rounded,
                onPressed: onUnlock,
              ),
              DsGaps.vLg,
            ],
          ),
        ),
      ),
    );
  }
}
