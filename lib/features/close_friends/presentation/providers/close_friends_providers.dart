import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/close_friends/data/close_friends_remote_datasource.dart';

final closeFriendsDataSourceProvider = Provider<CloseFriendsRemoteDataSource>(
  (ref) => CloseFriendsRemoteDataSourceImpl(ref.watch(dioProvider)),
);

final closeFriendsProvider =
    FutureProvider.autoDispose<List<CloseFriendEntry>>(
      (ref) => ref.watch(closeFriendsDataSourceProvider).list(),
    );

/// Suggestions, narrowed by what she typed. An empty query means "people I
/// follow, those who follow me back first".
final closeFriendSuggestionsProvider = FutureProvider.autoDispose
    .family<List<CloseFriendEntry>, String>(
      (ref, query) => ref
          .watch(closeFriendsDataSourceProvider)
          .suggestions(query: query),
    );

class CloseFriendActions {
  CloseFriendActions(this._ref);

  final Ref _ref;

  Future<void> set(String userId, {required bool onList}) async {
    final api = _ref.read(closeFriendsDataSourceProvider);
    onList ? await api.add(userId) : await api.remove(userId);
    _ref
      ..invalidate(closeFriendsProvider)
      ..invalidate(closeFriendSuggestionsProvider);
  }
}

final closeFriendActionsProvider = Provider<CloseFriendActions>(
  CloseFriendActions.new,
);
