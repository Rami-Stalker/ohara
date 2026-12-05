import 'package:ohara/core/config/app_edition.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/user.dart';

/// What somebody may open in the staff app before signing in.
const _staffSignInRoutes = <String>{
  RoutePaths.login,
  RoutePaths.signInCode,
  RoutePaths.forgotPassword,
  RoutePaths.otpVerification,
  RoutePaths.accountRecovery,
  RoutePaths.policies,
  RoutePaths.policyDetail,
};

/// Keeps each edition to the accounts it was built for.
///
/// Staff in the store app, and anyone else in the staff app, get one screen
/// that names the right app and lets them sign out. Not a security boundary:
/// the server authorises every request whichever app sent it.
///
/// [pattern] is the route's spelling, not the concrete path.
String? editionRedirect({
  required AppEdition edition,
  required User? user,
  required String pattern,
}) {
  final atWrongApp = pattern == RoutePaths.wrongApp;

  if (user == null) {
    if (edition == AppEdition.admin) {
      return _staffSignInRoutes.contains(pattern) ? null : RoutePaths.login;
    }
    return atWrongApp ? RoutePaths.home : null;
  }

  final belongs = switch (edition) {
    AppEdition.store => !user.isAdmin,
    AppEdition.admin => user.isAdmin,
    AppEdition.full => true,
  };
  if (belongs) return atWrongApp ? RoutePaths.home : null;

  // The policies stay readable, as they are everywhere else.
  if (atWrongApp ||
      pattern == RoutePaths.policies ||
      pattern == RoutePaths.policyDetail) {
    return null;
  }
  return RoutePaths.wrongApp;
}
