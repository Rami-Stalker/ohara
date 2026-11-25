import 'package:ohara/core/result/result.dart';

import 'package:ohara/features/chat/domain/repositories/chat_repository.dart';

/// «تعليم كغير مقروءة» — Messenger's "mark as unread". Her side only: the
/// other side's ticks still say "read". Opening the conversation clears it.
class MarkChatUnreadUseCase {
  const MarkChatUnreadUseCase(this._repository);
  final ChatRepository _repository;

  Future<Result<void>> call(String chatId) => _repository.markUnread(chatId);
}
