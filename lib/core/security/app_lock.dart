import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:local_auth/local_auth.dart';

import 'package:ohara/core/config/app_edition.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/storage/secure_storage_service.dart';

/// «قفل التطبيق» — the phone's own fingerprint, face or PIN, asked when the
/// app opens and when she comes back to it after a while away.
///
/// The app holds her orders, her wallet balance, her messages and her
/// addresses, on a phone that is often shared or handed to someone. The lock
/// keeps the session signed in — nobody waits for an SMS code to open the
/// app — while making sure the person holding the phone is her.
///
/// Uses the device's own credential as well as biometrics, so a phone with
/// only a PIN or pattern can lock too, and a wet finger is never a lock-out.
@immutable
class AppLockState {
  const AppLockState({
    this.ready = false,
    this.supported = false,
    this.enabled = false,
    this.locked = false,
  });

  /// The stored choice has been read; until then nothing is drawn over the
  /// app, so a phone without the feature never flashes a lock screen.
  final bool ready;

  /// The phone has a fingerprint, a face or at least a screen lock set up.
  final bool supported;
  final bool enabled;
  final bool locked;

  AppLockState copyWith({
    bool? ready,
    bool? supported,
    bool? enabled,
    bool? locked,
  }) => AppLockState(
    ready: ready ?? this.ready,
    supported: supported ?? this.supported,
    enabled: enabled ?? this.enabled,
    locked: locked ?? this.locked,
  );
}

/// The seam over `local_auth`, so tests and a build without the plugin can
/// stand in for the phone.
abstract interface class DeviceAuthenticator {
  Future<bool> isSupported();
  Future<bool> authenticate(String reason);
}

final class LocalDeviceAuthenticator implements DeviceAuthenticator {
  LocalDeviceAuthenticator([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      // No plugin on this platform (desktop, tests): no lock to offer.
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        // The prompt survives her switching away mid-scan (an incoming call)
        // instead of failing and leaving her at the lock screen.
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      // Cancelled, locked out after too many tries, nothing enrolled: all of
      // them mean "not confirmed", and the lock screen offers another try.
      return false;
    }
  }
}

class AppLockController extends StateNotifier<AppLockState> {
  AppLockController({
    required SecureStorageService storage,
    required DeviceAuthenticator authenticator,
    DateTime Function()? clock,
    this.alwaysOn = false,
  }) : _storage = storage,
       _auth = authenticator,
       _now = clock ?? DateTime.now,
       super(const AppLockState());

  /// The staff app: the lock is on whenever the phone can lock at all, and
  /// cannot be switched off. A staff session reaches every woman's orders and
  /// messages, so a phone picked up unlocked must not be enough to open it.
  final bool alwaysOn;

  /// Long enough to answer a message in another app and come back without
  /// being asked again; short enough that a phone left on a table is locked.
  static const Duration grace = Duration(seconds: 30);

  static const _key = 'app_lock_enabled';

  final SecureStorageService _storage;
  final DeviceAuthenticator _auth;
  final DateTime Function() _now;

  DateTime? _leftAt;

  /// The system prompt itself sends the app to the background on some
  /// phones. Without this, a successful scan would lock the app again the
  /// moment it handed control back.
  bool _authenticating = false;

  Future<void> load() async {
    final supported = await _auth.isSupported();
    var enabled = false;
    try {
      enabled = alwaysOn || await _storage.read(_key) == 'true';
    } catch (_) {
      enabled = alwaysOn;
    }
    if (!mounted) return;
    state = AppLockState(
      ready: true,
      supported: supported,
      enabled: enabled && supported,
      // A cold start is the first "coming back".
      locked: enabled && supported,
    );
  }

  /// The app left the screen.
  void onBackground() {
    if (_authenticating || !state.enabled) return;
    _leftAt ??= _now();
  }

  /// The app is back in front of her.
  void onForeground() {
    final leftAt = _leftAt;
    _leftAt = null;
    if (_authenticating || !state.enabled || leftAt == null) return;
    if (_now().difference(leftAt) >= grace) {
      state = state.copyWith(locked: true);
    }
  }

  /// Asks the phone who is holding it. True when it is her.
  Future<bool> unlock(String reason) async {
    final ok = await _confirm(reason);
    if (ok && mounted) state = state.copyWith(locked: false);
    return ok;
  }

  /// Turns the lock on or off — either way only after the phone has
  /// confirmed her, so whoever picks up an unlocked phone cannot quietly
  /// switch it off, and she cannot switch on a lock she cannot open.
  Future<bool> setEnabled(bool enabled, String reason) async {
    if (enabled && !state.supported) return false;
    if (!enabled && alwaysOn) return false;
    if (!await _confirm(reason)) return false;
    try {
      if (enabled) {
        await _storage.write(_key, 'true');
      } else {
        await _storage.delete(_key);
      }
    } catch (_) {
      return false;
    }
    if (mounted) state = state.copyWith(enabled: enabled, locked: false);
    return true;
  }

  /// Signed out: the next account on this phone starts without a lock it
  /// never chose.
  Future<void> clear() async {
    try {
      await _storage.delete(_key);
    } catch (_) {}
    _leftAt = null;
    if (mounted) {
      state = state.copyWith(enabled: alwaysOn && state.supported, locked: false);
    }
  }

  Future<bool> _confirm(String reason) async {
    if (_authenticating) return false;
    _authenticating = true;
    try {
      return await _auth.authenticate(reason);
    } finally {
      _authenticating = false;
      _leftAt = null;
    }
  }
}

final deviceAuthenticatorProvider = Provider<DeviceAuthenticator>(
  (ref) => LocalDeviceAuthenticator(),
);

final appLockProvider = StateNotifierProvider<AppLockController, AppLockState>(
  (ref) => AppLockController(
    storage: ref.watch(secureStorageProvider),
    authenticator: ref.watch(deviceAuthenticatorProvider),
    alwaysOn: AppEdition.current == AppEdition.admin,
  )..load(),
);
