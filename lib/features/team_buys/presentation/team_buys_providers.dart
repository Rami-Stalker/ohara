import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/team_buys/data/team_buys_remote_datasource.dart';

final teamBuysDataSourceProvider = Provider<TeamBuysRemoteDataSource>(
  (ref) => TeamBuysRemoteDataSourceImpl(ref.watch(dioProvider)),
);

/// A product's team offers and teams. A failure hides the card.
final productTeamsProvider = FutureProvider.autoDispose
    .family<ProductTeams, String>((ref, productId) async {
      ref.watch(authNotifierProvider.select((s) => s.user?.id));
      try {
        return await ref
            .watch(teamBuysDataSourceProvider)
            .forProduct(productId);
      } catch (_) {
        return const ProductTeams();
      }
    });

final teamProvider = FutureProvider.autoDispose.family<Team, String>((
  ref,
  code,
) {
  ref.watch(authNotifierProvider.select((s) => s.user?.id));
  return ref.watch(teamBuysDataSourceProvider).byCode(code);
});

class TeamBuyActions {
  TeamBuyActions(this._ref);

  final Ref _ref;

  Future<Team> start(String offerId, String productId) async {
    final team = await _ref.read(teamBuysDataSourceProvider).start(offerId);
    _ref.invalidate(productTeamsProvider(productId));
    return team;
  }

  Future<Team> join(String code, String productId) async {
    final team = await _ref.read(teamBuysDataSourceProvider).join(code);
    _ref
      ..invalidate(productTeamsProvider(productId))
      ..invalidate(teamProvider(code));
    return team;
  }
}

final teamBuyActionsProvider = Provider<TeamBuyActions>(TeamBuyActions.new);
