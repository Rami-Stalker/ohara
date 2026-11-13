import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/seller_quick_replies/data/datasources/quick_replies_remote_datasource.dart';
import 'package:ohara/features/seller_quick_replies/domain/entities/quick_reply.dart';

final quickRepliesDataSourceProvider = Provider<QuickRepliesRemoteDataSource>(
  (ref) => QuickRepliesRemoteDataSource(ref.watch(dioProvider)),
);

/// The shop's ready replies, most used first.
///
/// Writes throw on failure so the sheet can say why; a successful write
/// patches the list in place rather than refetching it.
final quickRepliesProvider =
    AsyncNotifierProvider.autoDispose<QuickRepliesNotifier, List<QuickReply>>(
      QuickRepliesNotifier.new,
    );

class QuickRepliesNotifier extends AsyncNotifier<List<QuickReply>> {
  QuickRepliesRemoteDataSource get _source =>
      ref.read(quickRepliesDataSourceProvider);

  @override
  Future<List<QuickReply>> build() =>
      ref.watch(quickRepliesDataSourceProvider).list();

  List<QuickReply> get _current => state.value ?? const [];

  Future<void> add({required String title, required String body}) async {
    final created = await _source.create(title: title, body: body);
    state = AsyncData([..._current, created]);
  }

  Future<void> edit(
    String id, {
    required String title,
    required String body,
  }) async {
    final updated = await _source.update(id, title: title, body: body);
    state = AsyncData([
      for (final reply in _current) reply.id == id ? updated : reply,
    ]);
  }

  Future<void> remove(String id) async {
    await _source.remove(id);
    state = AsyncData([
      for (final reply in _current)
        if (reply.id != id) reply,
    ]);
  }

  /// Fire and forget: a lost count only means the list orders a little
  /// differently next time, never a reply she cannot use.
  Future<void> markUsed(String id) async {
    try {
      await _source.markUsed(id);
    } catch (_) {}
  }
}
