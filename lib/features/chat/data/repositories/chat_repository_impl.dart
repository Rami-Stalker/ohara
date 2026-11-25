import 'package:ohara/core/base/repository_handler.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/features/chat/data/datasources/chat_remote_datasource.dart';
import 'package:ohara/features/chat/domain/entities/chat_message_entity.dart';
import 'package:ohara/features/chat/domain/entities/chat_start_request.dart';
import 'package:ohara/features/chat/domain/entities/chat_thread_entity.dart';
import 'package:ohara/features/chat/domain/entities/scheduled_message_entity.dart';
import 'package:ohara/features/chat/domain/repositories/chat_repository.dart';

class ChatRepositoryImpl with RepositoryHandler implements ChatRepository {
  const ChatRepositoryImpl({required this.remote});

  final ChatRemoteDataSource remote;

  @override
  Future<Result<List<ChatThreadEntity>>> getThreads({String? query}) =>
      guard(() => remote.getThreads(query: query));

  @override
  Future<Result<ChatThreadEntity>> getThread(String chatId) =>
      guard(() => remote.getThread(chatId));

  @override
  Future<Result<ChatThreadEntity>> startConversation(
    ChatStartRequest request,
  ) => guard(() => remote.startConversation(request));

  @override
  Future<Result<List<ChatMessageEntity>>> getMessages(
    String chatId, {
    DateTime? before,
    int limit = 50,
    String? currentUserId,
  }) => guard(
    () => remote.getMessages(
      chatId,
      before: before,
      limit: limit,
      currentUserId: currentUserId,
    ),
  );

  @override
  Future<Result<ChatMessageEntity>> sendMessage({
    required String chatId,
    required String content,
    String kind = 'TEXT',
    List<Map<String, dynamic>> attachments = const [],
    String? clientId,
    String? currentUserId,
    String? productId,
    String? orderId,
  }) => guard(
    () => remote.sendMessage(
      chatId: chatId,
      content: content,
      kind: kind,
      attachments: attachments,
      clientId: clientId,
      currentUserId: currentUserId,
      productId: productId,
      orderId: orderId,
    ),
  );

  @override
  Future<Result<List<ChatOrderRef>>> orders(String chatId) =>
      guard(() => remote.orders(chatId));

  @override
  Future<Result<void>> markRead(String chatId, {String? messageId}) =>
      guard(() => remote.markRead(chatId, messageId: messageId));

  @override
  Future<Result<void>> markUnread(String chatId) =>
      guard(() => remote.markUnread(chatId));

  @override
  Future<Result<ChatMessageEntity>> sendOffer({
    required String chatId,
    required String productId,
    required int discountPercent,
    required int validHours,
    String? currentUserId,
  }) => guard(
    () => remote.sendOffer(
      chatId: chatId,
      productId: productId,
      discountPercent: discountPercent,
      validHours: validHours,
      currentUserId: currentUserId,
    ),
  );

  @override
  Future<Result<({bool enabled, String message})>> getAutoReply() =>
      guard(remote.getAutoReply);

  @override
  Future<Result<({bool enabled, String message})>> setAutoReply({
    required bool enabled,
    required String message,
  }) => guard(() => remote.setAutoReply(enabled: enabled, message: message));

  @override
  Future<Result<DateTime?>> setPinned(String chatId, {required bool pinned}) =>
      guard(() => remote.setPinned(chatId, pinned: pinned));

  @override
  Future<Result<List<ScheduledMessageEntity>>> getScheduled(String chatId) =>
      guard(() => remote.getScheduled(chatId));

  @override
  Future<Result<ScheduledMessageEntity>> scheduleMessage({
    required String chatId,
    required String content,
    required DateTime sendAt,
  }) => guard(
    () => remote.scheduleMessage(
      chatId: chatId,
      content: content,
      sendAt: sendAt,
    ),
  );

  @override
  Future<Result<void>> cancelScheduled(String chatId, String scheduledId) =>
      guard(() => remote.cancelScheduled(chatId, scheduledId));

  @override
  Future<Result<void>> sendScheduledNow(String chatId, String scheduledId) =>
      guard(() => remote.sendScheduledNow(chatId, scheduledId));

  @override
  Future<Result<void>> deleteMessage(
    String chatId,
    String messageId, {
    required bool forEveryone,
  }) => guard(
    () => remote.deleteMessage(chatId, messageId, forEveryone: forEveryone),
  );

  @override
  Future<Result<void>> blockUser(String userId, {String? reason}) =>
      guard(() => remote.blockUser(userId, reason: reason));

  @override
  Future<Result<void>> reportUser({
    required String chatId,
    required String reportedUserId,
    required String reason,
    String? messageId,
    String? description,
  }) => guard(
    () => remote.reportUser(
      chatId: chatId,
      reportedUserId: reportedUserId,
      reason: reason,
      messageId: messageId,
      description: description,
    ),
  );
}
