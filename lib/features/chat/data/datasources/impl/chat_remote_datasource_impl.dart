import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/features/chat/data/datasources/chat_remote_datasource.dart';
import 'package:ohara/features/chat/data/models/chat_message_model.dart';
import 'package:ohara/features/chat/data/models/chat_thread_model.dart';
import 'package:ohara/features/chat/data/models/scheduled_message_model.dart';
import 'package:ohara/features/chat/domain/entities/chat_message_entity.dart';
import 'package:ohara/features/chat/domain/entities/chat_start_request.dart';

final class ChatRemoteDataSourceImpl extends BaseRemoteDataSource
    implements ChatRemoteDataSource {
  const ChatRemoteDataSourceImpl(super.dio);

  @override
  Future<List<ChatThreadModel>> getThreads({String? query}) async {
    final term = query?.trim();
    final list = await getList(
      ApiEndpoints.chats,
      query: {if (term != null && term.isNotEmpty) 'q': term},
    );
    return list
        .whereType<Map>()
        .map((e) => ChatThreadModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<ChatThreadModel> getThread(String chatId) async {
    return ChatThreadModel.fromJson(
      await getJson(ApiEndpoints.chatThread(chatId)),
    );
  }

  @override
  Future<ChatThreadModel> startConversation(ChatStartRequest request) async {
    return ChatThreadModel.fromJson(
      await postJson(ApiEndpoints.chats, body: request.toJson()),
    );
  }

  @override
  Future<List<ChatMessageModel>> getMessages(
    String chatId, {
    DateTime? before,
    int limit = 50,
    String? currentUserId,
  }) async {
    final list = await getList(
      ApiEndpoints.chatMessages(chatId),
      query: {
        'limit': limit,
        if (before != null) 'before': before.toUtc().toIso8601String(),
      },
    );
    return list
        .whereType<Map>()
        .map(
          (e) => ChatMessageModel.fromJson(
            Map<String, dynamic>.from(e),
            chatId: chatId,
            currentUserId: currentUserId,
          ),
        )
        .toList();
  }

  @override
  Future<ChatMessageModel> sendMessage({
    required String chatId,
    required String content,
    String kind = 'TEXT',
    List<Map<String, dynamic>> attachments = const [],
    String? clientId,
    String? currentUserId,
    String? productId,
    String? orderId,
  }) async {
    final json = await postJson(
      ApiEndpoints.chatMessages(chatId),
      body: {
        'content': content,
        'kind': kind,
        'client_id': ?clientId,
        'product_id': ?productId,
        'order_id': ?orderId,
        if (attachments.isNotEmpty) 'attachments': attachments,
      },
    );
    final messageJson = json['message'] is Map<String, dynamic>
        ? json['message'] as Map<String, dynamic>
        : json;
    return ChatMessageModel.fromJson(
      messageJson,
      chatId: chatId,
      currentUserId: currentUserId,
    );
  }

  @override
  Future<List<ChatOrderRef>> orders(String chatId) async {
    final list = await getList(ApiEndpoints.chatOrders(chatId));
    return [for (final row in list) ?chatOrderRefFromJson(row)];
  }

  @override
  Future<void> markRead(String chatId, {String? messageId}) async {
    await patchJson(
      ApiEndpoints.chatRead(chatId),
      body: {'message_id': ?messageId},
    );
  }

  @override
  Future<void> markUnread(String chatId) async {
    await patchJson(ApiEndpoints.chatUnread(chatId));
  }

  @override
  Future<ChatMessageModel> sendOffer({
    required String chatId,
    required String productId,
    required int discountPercent,
    required int validHours,
    String? currentUserId,
  }) async {
    final json = await postJson(
      ApiEndpoints.chatOffers(chatId),
      body: {
        'product_id': productId,
        'discount_percent': discountPercent,
        'valid_hours': validHours,
      },
    );
    return ChatMessageModel.fromJson(
      json,
      chatId: chatId,
      currentUserId: currentUserId,
    );
  }

  @override
  Future<({bool enabled, String message})> getAutoReply() async =>
      _autoReply(await getJson(ApiEndpoints.sellerChatAutoReply));

  @override
  Future<({bool enabled, String message})> setAutoReply({
    required bool enabled,
    required String message,
  }) async => _autoReply(
    await putJson(
      ApiEndpoints.sellerChatAutoReply,
      body: {'enabled': enabled, 'message': message},
    ),
  );

  static ({bool enabled, String message}) _autoReply(
    Map<String, dynamic> json,
  ) => (
    enabled: json['enabled'] as bool? ?? false,
    message: json['message'] as String? ?? '',
  );

  @override
  Future<DateTime?> setPinned(String chatId, {required bool pinned}) async {
    final json = await patchJson(
      ApiEndpoints.chatPin(chatId),
      body: {'pinned': pinned},
    );
    final at = json['pinned_at'];
    return at is String ? DateTime.tryParse(at)?.toLocal() : null;
  }

  @override
  Future<List<ScheduledMessageModel>> getScheduled(String chatId) async {
    final list = await getList(ApiEndpoints.chatScheduled(chatId));
    return list
        .whereType<Map>()
        .map(
          (e) => ScheduledMessageModel.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList();
  }

  @override
  Future<ScheduledMessageModel> scheduleMessage({
    required String chatId,
    required String content,
    required DateTime sendAt,
  }) async {
    return ScheduledMessageModel.fromJson(
      await postJson(
        ApiEndpoints.chatScheduled(chatId),
        body: {'content': content, 'send_at': sendAt.toUtc().toIso8601String()},
      ),
    );
  }

  @override
  Future<void> cancelScheduled(String chatId, String scheduledId) =>
      deleteRequest(ApiEndpoints.chatScheduledMessage(chatId, scheduledId));

  @override
  Future<void> sendScheduledNow(String chatId, String scheduledId) async {
    await postJson(ApiEndpoints.chatScheduledSend(chatId, scheduledId));
  }

  @override
  Future<void> deleteMessage(
    String chatId,
    String messageId, {
    required bool forEveryone,
  }) => deleteRequest(
    '${ApiEndpoints.chatMessage(chatId, messageId)}'
    '?scope=${forEveryone ? 'everyone' : 'me'}',
  );

  @override
  Future<void> blockUser(String userId, {String? reason}) async {
    await postJson(ApiEndpoints.chatBlock(userId), body: {'reason': ?reason});
  }

  @override
  Future<void> reportUser({
    required String chatId,
    required String reportedUserId,
    required String reason,
    String? messageId,
    String? description,
  }) async {
    await postJson(
      ApiEndpoints.chatReports(chatId),
      body: {
        'reported_user_id': reportedUserId,
        'reason': reason,
        'message_id': ?messageId,
        'description': ?description,
      },
    );
  }
}
