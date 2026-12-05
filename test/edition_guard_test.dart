import 'package:flutter_test/flutter_test.dart';

import 'package:ohara/core/config/app_edition.dart';
import 'package:ohara/core/router/edition_guard.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/user.dart';

void main() {
  User user(UserRole role) => User(
    id: 'u',
    name: 'n',
    username: 'n',
    phone: '0',
    role: role,
    createdAt: DateTime(2026),
  );

  String? go(AppEdition edition, User? who, String pattern) =>
      editionRedirect(edition: edition, user: who, pattern: pattern);

  test('the staff app shows a stranger only the way in', () {
    expect(go(AppEdition.admin, null, RoutePaths.home), RoutePaths.login);
    expect(go(AppEdition.admin, null, RoutePaths.register), RoutePaths.login);
    expect(go(AppEdition.admin, null, RoutePaths.wrongApp), RoutePaths.login);
    expect(go(AppEdition.admin, null, RoutePaths.login), isNull);
    expect(go(AppEdition.admin, null, RoutePaths.signInCode), isNull);
  });

  test('every role is admitted by exactly one edition', () {
    for (final role in UserRole.values) {
      final who = user(role);
      final store = go(AppEdition.store, who, RoutePaths.home);
      final admin = go(AppEdition.admin, who, RoutePaths.home);
      expect(store, who.isAdmin ? RoutePaths.wrongApp : null, reason: '$role');
      expect(admin, who.isAdmin ? null : RoutePaths.wrongApp, reason: '$role');
      expect(go(AppEdition.full, who, RoutePaths.home), isNull);
    }
  });

  test('the wall neither loops nor outlives the session', () {
    final staff = user(UserRole.admin);
    expect(go(AppEdition.store, staff, RoutePaths.wrongApp), isNull);
    expect(go(AppEdition.store, null, RoutePaths.wrongApp), RoutePaths.home);
    expect(go(AppEdition.admin, staff, RoutePaths.wrongApp), RoutePaths.home);
  });

  test('the store app is unchanged for shoppers and guests', () {
    expect(go(AppEdition.store, null, RoutePaths.home), isNull);
    expect(
      go(AppEdition.store, user(UserRole.seller), RoutePaths.sellerDashboard),
      isNull,
    );
  });
}
