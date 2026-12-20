import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract final class SecureStorageKeys {
  static const accessToken = 'access_token';
  static const refreshToken = 'refresh_token';
  static const deviceId = 'device_id';
  static const guestMode = 'guest_mode';
  static const guestToken = 'guest_token';

  /// Ed25519 seed for this device's identity key. Never leaves the handset.
  static const devicePrivateKey = 'device_private_key';

  /// The server's id for the registered public key — the proof's `kid`.
  static const deviceKeyId = 'device_key_id';

  /// When the current access token dies, so the client can refresh before it
  /// does instead of discovering it through a failed request.
  static const accessTokenExpiresAt = 'access_token_expires_at';
  static const refreshTokenExpiresAt = 'refresh_token_expires_at';
}

class SecureStorageService {
  SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              // `encryptedSharedPreferences` is a deprecated no-op in
              // flutter_secure_storage 10.x — the plugin always uses the
              // encrypted implementation now, so setting it said nothing.
              aOptions: AndroidOptions(),
              // Without this the item is included in encrypted backups and can
              // be restored onto a *different* handset, which would defeat the
              // point of a device-bound key.
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  final FlutterSecureStorage _storage;

  final _changes = StreamController<String>.broadcast();

  /// The key of every value written or removed — `*` for [deleteAll].
  ///
  /// For the readers that copy a value out and hold it: the media loaders
  /// keep the bearer token, and without this they kept the first one for the
  /// life of the app — fifteen minutes later every private photograph and
  /// voice note in a conversation answered 401.
  Stream<String> get changes => _changes.stream;

  Future<void> write(String key, String value) async {
    await _storage.write(key: key, value: value);
    _changes.add(key);
  }

  Future<String?> read(String key) => _storage.read(key: key);

  Future<void> delete(String key) async {
    await _storage.delete(key: key);
    _changes.add(key);
  }

  Future<void> deleteAll() async {
    await _storage.deleteAll();
    _changes.add('*');
  }
}
