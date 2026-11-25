import 'package:ohara/core/result/result.dart';

import 'package:ohara/features/chat/domain/entities/chat_message_entity.dart';
import 'package:ohara/features/chat/domain/entities/chat_start_request.dart';
import 'package:ohara/features/chat/domain/entities/chat_thread_entity.dart';
import 'package:ohara/features/chat/domain/entities/scheduled_message_entity.dart';

abstract interface class ChatRepository {
  Future<Result<List<ChatThreadEntity>>> getThreads({String? query});

  Future<Result<ChatThreadEntity>> getThread(String chatId);

  Future<Result<ChatThreadEntity>> startConversation(ChatStartRequest request);

  /// The newest page of a conversation, or the page just older than
  /// [before]. Oldest first. [currentUserId] decides which messages are hers.
  Future<Result<List<ChatMessageEntity>>> getMessages(
    String chatId, {
    DateTime? before,
    int limit = 50,
    String? currentUserId,
  });

  Future<Result<ChatMessageEntity>> sendMessage({
    required String chatId,
    required String content,
    String kind = 'TEXT',
    List<Map<String, dynamic>> attachments = const [],
    String? clientId,
    String? currentUserId,
    String? productId,
    String? orderId,
  });

  Future<Result<void>> markRead(String chatId, {String? messageId});

  /// «تعليم كغير مقروءة» — her side only; opening the conversation clears it.
  Future<Result<void>> markUnread(String chatId);

  /// «عرض خاص» — a private discount on one of her pieces, sent as a card.
  Future<Result<ChatMessageEntity>> sendOffer({
    required String chatId,
    required String productId,
    required int discountPercent,
    required int validHours,
    String? currentUserId,
  });

  /// «الرد التلقائي» — the shop's away message.
  Future<Result<({bool enabled, String message})>> getAutoReply();

  Future<Result<({bool enabled, String message})>> setAutoReply({
    required bool enabled,
    required String message,
  });

  /// «تثبيت المحادثة» — at most three; the server refuses a fourth.
  Future<Result<DateTime?>> setPinned(String chatId, {required bool pinned});

  /// «جدولة الرسالة»: her waiting messages in [chatId], soonest first.
  Future<Result<List<ScheduledMessageEntity>>> getScheduled(String chatId);

  Future<Result<ScheduledMessageEntity>> scheduleMessage({
    required String chatId,
    required String content,
    required DateTime sendAt,
  });

  Future<Result<void>> cancelScheduled(String chatId, String scheduledId);

  Future<Result<void>> sendScheduledNow(String chatId, String scheduledId);

  /// The orders between the two people in this conversation, newest first.
  Future<Result<List<ChatOrderRef>>> orders(String chatId);

  /// «حذف لدي», or with [forEveryone] «حذف عند الجميع».
  Future<Result<void>> deleteMessage(
    String chatId,
    String messageId, {
    required bool forEveryone,
  });

  Future<Result<void>> blockUser(String userId, {String? reason});

  Future<Result<void>> reportUser({
    required String chatId,
    required String reportedUserId,
    required String reason,
    String? messageId,
    String? description,
  });
}
