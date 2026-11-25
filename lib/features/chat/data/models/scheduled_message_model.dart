import 'package:ohara/features/chat/domain/entities/scheduled_message_entity.dart';

class ScheduledMessageModel extends ScheduledMessageEntity {
  const ScheduledMessageModel({
    required super.id,
    required super.chatId,
    required super.content,
    required super.sendAt,
  });

  factory ScheduledMessageModel.fromJson(Map<String, dynamic> json) {
    return ScheduledMessageModel(
      id: json['id'] as String,
      chatId: json['chat_id'] as String? ?? '',
      content: json['content'] as String? ?? '',
      sendAt:
          DateTime.tryParse(json['send_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}
