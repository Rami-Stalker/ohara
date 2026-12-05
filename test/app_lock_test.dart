// «قفل التطبيق», pinned where it can fail quietly:
//
//   1. a cold start locks when it is on, and never when the phone cannot
//      authenticate;
//   2. a short trip to another app does not ask again, a long one does;
//   3. the phone's own prompt sending the app to the background must not
//      re-lock it the moment it succeeds;
//   4. turning it on or off needs her confirmation, and signing out clears it.
import 'package:flutter_test/flutter_test.dart';

import 'package:ohara/core/security/app_lock.dart';
import 'package:ohara/core/storage/secure_storage_service.dart';

final class _FakeStorage implements SecureStorageService {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAuth implements DeviceAuthenticator {
  _FakeAuth({this.supported = true});

  final bool supported;
  bool answer = true;
  int asked = 0;

  /// Runs while the prompt is "on screen", like a real system dialog.
  void Function()? duringPrompt;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> authenticate(String reason) async {
    asked += 1;
    duringPrompt?.call();
    return answer;
  }
}

Future<AppLockController> _controller(
  _FakeStorage storage,
  _FakeAuth auth,
) async {
  final controller = AppLockController(storage: storage, authenticator: auth);
  await controller.load();
  return controller;
}

void main() {
  test('a cold start locks when it is on', () async {
    final storage = _FakeStorage()..values['app_lock_enabled'] = 'true';
    final lock = await _controller(storage, _FakeAuth());
    expect(lock.state.ready, isTrue);
    expect(lock.state.locked, isTrue);
  });

  test('a phone that cannot authenticate is never locked', () async {
    final storage = _FakeStorage()..values['app_lock_enabled'] = 'true';
    final lock = await _controller(storage, _FakeAuth(supported: false));
    expect(lock.state.enabled, isFalse);
    expect(lock.state.locked, isFalse);
  });

  test('a short trip away does not ask again', () async {
    final storage = _FakeStorage()..values['app_lock_enabled'] = 'true';
    final lock = await _controller(storage, _FakeAuth());
    await lock.unlock('r');
    lock
      ..onBackground()
      ..onForeground();
    expect(lock.state.locked, isFalse);
  });

  test('a long trip away locks again', () async {
    var now = DateTime(2026, 11, 8, 12);
    final storage = _FakeStorage()..values['app_lock_enabled'] = 'true';
    final lock = AppLockController(
      storage: storage,
      authenticator: _FakeAuth(),
      clock: () => now,
    );
    await lock.load();
    await lock.unlock('r');

    lock.onBackground();
    now = now.add(AppLockController.grace);
    lock.onForeground();
    expect(lock.state.locked, isTrue);
  });

  test('the system prompt going to the background does not re-lock', () async {
    final storage = _FakeStorage()..values['app_lock_enabled'] = 'true';
    final auth = _FakeAuth();
    final lock = await _controller(storage, auth);
    auth.duringPrompt = lock.onBackground;
    expect(await lock.unlock('r'), isTrue);
    lock.onForeground();
    expect(lock.state.locked, isFalse);
  });

  test('a failed scan keeps it locked', () async {
    final storage = _FakeStorage()..values['app_lock_enabled'] = 'true';
    final auth = _FakeAuth()..answer = false;
    final lock = await _controller(storage, auth);
    expect(await lock.unlock('r'), isFalse);
    expect(lock.state.locked, isTrue);
  });

  test('switching it on asks first, and is refused without her', () async {
    final storage = _FakeStorage();
    final auth = _FakeAuth()..answer = false;
    final lock = await _controller(storage, auth);

    expect(await lock.setEnabled(true, 'r'), isFalse);
    expect(storage.values, isEmpty);

    auth.answer = true;
    expect(await lock.setEnabled(true, 'r'), isTrue);
    expect(storage.values['app_lock_enabled'], 'true');
    expect(lock.state.enabled, isTrue);
    expect(lock.state.locked, isFalse);
    expect(auth.asked, 2);
  });

  test('signing out clears it for the next account', () async {
    final storage = _FakeStorage()..values['app_lock_enabled'] = 'true';
    final lock = await _controller(storage, _FakeAuth());
    await lock.clear();
    expect(storage.values, isEmpty);
    expect(lock.state.locked, isFalse);
    expect(lock.state.enabled, isFalse);
  });

  test('the staff app is always locked and cannot be switched off', () async {
    final storage = _FakeStorage();
    final auth = _FakeAuth();
    final lock = AppLockController(
      storage: storage,
      authenticator: auth,
      alwaysOn: true,
    );
    await lock.load();
    expect(lock.state.enabled, isTrue);
    expect(lock.state.locked, isTrue);

    expect(await lock.setEnabled(false, 'off'), isFalse);
    expect(lock.state.enabled, isTrue);
    expect(auth.asked, 0);

    await lock.clear();
    expect(lock.state.enabled, isTrue);
  });
}
