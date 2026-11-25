import 'package:ohara/core/result/result.dart';

import 'package:ohara/features/chat/domain/repositories/chat_repository.dart';

/// «تثبيت المحادثة» — keeps a conversation at the top of her inbox. Her side
/// only; at most three at once.
class PinChatUseCase {
  const PinChatUseCase(this._repository);
  final ChatRepository _repository;

  Future<Result<DateTime?>> call(String chatId, {required bool pinned}) =>
      _repository.setPinned(chatId, pinned: pinned);
}
