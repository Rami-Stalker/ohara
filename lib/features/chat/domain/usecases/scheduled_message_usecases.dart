import 'package:ohara/core/result/result.dart';

import 'package:ohara/features/chat/domain/entities/scheduled_message_entity.dart';
import 'package:ohara/features/chat/domain/repositories/chat_repository.dart';

/// «جدولة الرسالة» — WhatsApp's long press on send.
///
/// The server holds the message and sends it at its time through the same
/// path as any other, so the phone does not have to be on, or even online,
/// when it goes.
class ScheduledMessageUseCases {
  const ScheduledMessageUseCases(this._repository);
  final ChatRepository _repository;

  Future<Result<List<ScheduledMessageEntity>>> list(String chatId) =>
      _repository.getScheduled(chatId);

  Future<Result<ScheduledMessageEntity>> schedule({
    required String chatId,
    required String content,
    required DateTime sendAt,
  }) => _repository.scheduleMessage(
    chatId: chatId,
    content: content,
    sendAt: sendAt,
  );

  Future<Result<void>> cancel(String chatId, String scheduledId) =>
      _repository.cancelScheduled(chatId, scheduledId);

  Future<Result<void>> sendNow(String chatId, String scheduledId) =>
      _repository.sendScheduledNow(chatId, scheduledId);
}
