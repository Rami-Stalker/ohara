import 'package:equatable/equatable.dart';

/// «جدولة الرسالة» — a text message she wrote now for the server to send at
/// [sendAt]. Hers alone until then: the other side sees nothing of it.
class ScheduledMessageEntity extends Equatable {
  const ScheduledMessageEntity({
    required this.id,
    required this.chatId,
    required this.content,
    required this.sendAt,
  });

  final String id;
  final String chatId;
  final String content;
  final DateTime sendAt;

  /// The `client_id` the server sends it under, so the message that arrives
  /// over the socket can be recognised as this one going out.
  String get clientId => 'scheduled:$id';

  @override
  List<Object?> get props => [id, chatId, content, sendAt];
}
