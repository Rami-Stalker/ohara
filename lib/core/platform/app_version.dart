import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The server's answer to an outdated build: update before going on.
@immutable
class UpdateRequirement {
  const UpdateRequirement({this.minVersion, this.storeUrl, this.message});

  /// The oldest build the server still serves, e.g. `1.2.0`.
  final String? minVersion;

  /// Where this platform's update comes from; null when the server has none.
  final String? storeUrl;

  /// The server's own sentence, already in Arabic.
  final String? message;
}

/// This build's version, and whether the server has said it is too old.
///
/// A plain holder rather than a provider, like `StoreActingContext`: the
/// network client is built once, outside the widget tree, and has to read the
/// version on every request and raise the flag from any response.
///
/// The version is read from the platform (`package_info_plus`) once, at
/// startup. Before this the app had no reliable answer: push registration
/// sent a hard-coded `1.0.0` while `pubspec.yaml` said `1.0.1`, so nothing the
/// server knew about a phone's build could be trusted.
abstract final class AppVersion {
  /// Reported until [load] has run, and if the platform cannot say. Not a
  /// real version on purpose — the server ignores what it cannot parse, so a
  /// failed read can never get a phone told to update.
  static const unknown = 'unknown';

  static String _current = unknown;

  /// `1.0.1`, without the build number.
  static String get current => _current;

  /// [current], or null while it is [unknown] — for fields that should be
  /// empty rather than say "unknown".
  static String? get known => _current == unknown ? null : _current;

  /// Which store an update comes from: `android`, `ios`, `web`, …
  static String get platform {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.fuchsia => 'fuchsia',
    };
  }

  /// Set when the server answers 426; the update gate shows over everything.
  static final ValueNotifier<UpdateRequirement?> updateRequired =
      ValueNotifier<UpdateRequirement?>(null);

  /// Reads the version once, at startup. Never throws: a phone that cannot
  /// say its version is still a phone that should open.
  static Future<void> load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) _current = info.version.trim();
    } catch (_) {
      _current = unknown;
    }
  }

  @visibleForTesting
  static void debugSet(String version) => _current = version;
}
