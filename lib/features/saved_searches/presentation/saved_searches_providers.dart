import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/discovery/domain/entities/product_filters.dart';
import 'package:ohara/features/saved_searches/data/saved_searches_remote_datasource.dart';

final savedSearchesDataSourceProvider = Provider<SavedSearchesRemoteDataSource>(
  (ref) => SavedSearchesRemoteDataSourceImpl(ref.watch(dioProvider)),
);

/// Her saved searches; empty for a guest without asking.
final savedSearchesProvider = FutureProvider.autoDispose<List<SavedSearch>>((
  ref,
) async {
  final userId = ref.watch(authNotifierProvider.select((s) => s.user?.id));
  if (userId == null) return const [];
  return ref.watch(savedSearchesDataSourceProvider).list();
});

class SavedSearchActions {
  SavedSearchActions(this._ref);

  final Ref _ref;

  SavedSearchesRemoteDataSource get _api =>
      _ref.read(savedSearchesDataSourceProvider);

  Future<void> save(String query, ProductFilters filters) async {
    await _api.save(query, filters);
    _ref.invalidate(savedSearchesProvider);
  }

  Future<void> setNotify(String id, {required bool notify}) async {
    await _api.setNotify(id, notify: notify);
    _ref.invalidate(savedSearchesProvider);
  }

  Future<void> opened(String id) async {
    try {
      await _api.opened(id);
    } catch (_) {
      // The badge staying a moment longer is not worth an error.
    }
    _ref.invalidate(savedSearchesProvider);
  }

  Future<void> remove(String id) async {
    await _api.remove(id);
    _ref.invalidate(savedSearchesProvider);
  }
}

final savedSearchActionsProvider = Provider<SavedSearchActions>(
  SavedSearchActions.new,
);
