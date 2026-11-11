import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/support/data/datasources/support_remote_datasource.dart';
import 'package:ohara/features/support/domain/entities/support_ticket.dart';

/// «الدعم الفني», wired.
///
/// The occasions shape: `FutureProvider`s for reads and one actions object for
/// every write, so that each write invalidates the same reads and the list she
/// goes back to agrees with the conversation she left.

final supportDataSourceProvider = Provider<SupportRemoteDataSource>(
  (ref) => SupportRemoteDataSourceImpl(ref.watch(dioProvider)),
);

final supportTicketsProvider = FutureProvider.autoDispose<List<SupportTicket>>((
  ref,
) {
  // Whose conversations these are changes with the account.
  ref.watch(authNotifierProvider.select((s) => s.user?.id));
  return ref.watch(supportDataSourceProvider).tickets();
});

final supportTicketProvider = FutureProvider.autoDispose
    .family<SupportTicketDetail, String>(
      (ref, id) => ref.watch(supportDataSourceProvider).ticket(id),
    );

class SupportActions {
  SupportActions(this._ref);

  final Ref _ref;

  SupportRemoteDataSource get _api => _ref.read(supportDataSourceProvider);

  Future<SupportTicketDetail> open(SupportTicketDraft draft) async {
    final detail = await _api.open(draft);
    _ref.invalidate(supportTicketsProvider);
    return detail;
  }

  Future<void> reply(String id, String body) async {
    await _api.reply(id, body);
    _refresh(id);
  }

  Future<void> close(String id) async {
    await _api.close(id);
    _refresh(id);
  }

  void _refresh(String id) {
    _ref.invalidate(supportTicketProvider(id));
    _ref.invalidate(supportTicketsProvider);
  }
}

final supportActionsProvider = Provider<SupportActions>(SupportActions.new);
