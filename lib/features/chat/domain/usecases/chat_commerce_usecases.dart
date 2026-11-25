import 'package:ohara/core/result/result.dart';

import 'package:ohara/features/chat/domain/entities/chat_message_entity.dart';
import 'package:ohara/features/chat/domain/repositories/chat_repository.dart';

/// «عرض خاص» — the boutique offers this customer a discount on one piece.
/// The server turns it into a single-use coupon for her alone; the app only
/// says which piece, how much, and for how long.
class SendChatOfferUseCase {
  const SendChatOfferUseCase(this._repository);
  final ChatRepository _repository;

  Future<Result<ChatMessageEntity>> call({
    required String chatId,
    required String productId,
    required int discountPercent,
    required int validHours,
    String? currentUserId,
  }) => _repository.sendOffer(
    chatId: chatId,
    productId: productId,
    discountPercent: discountPercent,
    validHours: validHours,
    currentUserId: currentUserId,
  );
}

/// «الرد التلقائي» — what the shop answers by itself while she is away.
class ChatAutoReplyUseCases {
  const ChatAutoReplyUseCases(this._repository);
  final ChatRepository _repository;

  Future<Result<({bool enabled, String message})>> load() =>
      _repository.getAutoReply();

  Future<Result<({bool enabled, String message})>> save({
    required bool enabled,
    required String message,
  }) => _repository.setAutoReply(enabled: enabled, message: message);
}
