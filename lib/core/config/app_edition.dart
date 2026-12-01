/// Which of the two apps this build is.
///
/// Chosen once, at compile time, with `--dart-define=APP_EDITION=store|admin`;
/// Gradle reads the same define to pick the applicationId, so the two halves
/// cannot disagree. See `docs/ADMIN_APK.md`.
enum AppEdition {
  /// The app on Google Play: shoppers, sellers, couriers. No console.
  store,

  /// The staff app, `app.ohara.admin`, installed by hand and never published.
  admin,

  /// Everything in one app — development and tests only.
  full;

  static const String _define = String.fromEnvironment('APP_EDITION');

  /// Compile-time constants, deliberately: the compiler drops the console's
  /// screens from a build where this is false, rather than hiding them.
  ///
  /// A release build that forgot the define is a store build, so the mistake
  /// can never publish the console.
  static const bool includesConsole =
      _define == 'admin' ||
      _define == 'full' ||
      (_define == '' && !bool.fromEnvironment('dart.vm.product'));

  static const AppEdition current = _define == 'admin'
      ? AppEdition.admin
      : includesConsole
      ? AppEdition.full
      : AppEdition.store;
}
