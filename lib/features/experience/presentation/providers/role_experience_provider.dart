import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/experience/role_experience.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';

final roleExperienceProvider = Provider<AppRoleExperience>((ref) {
  final user = ref.watch(
    authNotifierProvider.select(
      (state) => (role: state.user?.role, kind: state.user?.businessKind),
    ),
  );
  return AppRoleExperience.forUser(user.role, user.kind);
});

/// The permission set the server resolved for whoever is signed in.
///
/// Read by every surface that decides what to *offer* — the admin navigation,
/// the row actions in the console. It is empty for a guest and for anyone the
/// server did not send permissions for, which renders the plainest console
/// rather than an unguarded one.
final currentPermissionsProvider = Provider<Set<String>>((ref) {
  return ref.watch(
        authNotifierProvider.select((state) => state.user?.permissions),
      ) ??
      const <String>{};
});

/// The role the server says whoever is signed in holds; null for a guest.
///
/// Most of the console is gated on [currentPermissionsProvider]. A handful of
/// server routes — the notification desk — are still guarded by a role list
/// rather than a permission, and the console has to ask the same question the
/// server does or it offers a door that answers 403.
final currentUserRoleProvider = Provider<UserRole?>((ref) {
  return ref.watch(authNotifierProvider.select((state) => state.user?.role));
});

final roleExperienceSnapshotProvider = FutureProvider<Map<String, dynamic>>((
  ref,
) async {
  final dio = ref.watch(dioProvider);
  final response = await dio.get<dynamic>(ApiEndpoints.experienceMe);
  final data = response.data;
  if (data is Map<String, dynamic>) return data;
  if (data is Map) return Map<String, dynamic>.from(data);
  return const <String, dynamic>{};
});
