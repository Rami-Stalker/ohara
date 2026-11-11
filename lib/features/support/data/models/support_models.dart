import 'package:ohara/features/support/domain/entities/support_ticket.dart';

/// Wire decoding for «الدعم الفني».
///
/// Total, like the other decoders: a missing field yields the empty value
/// rather than throwing, so one malformed message costs one bubble rather
/// than the whole conversation.

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

int _int(Object? value) => switch (value) {
  final num n => n.toInt(),
  final String s => int.tryParse(s) ?? 0,
  _ => 0,
};

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString())?.toLocal();

SupportTicket supportTicketFromJson(Object? raw) {
  final json = _map(raw);
  return SupportTicket(
    id: json['id']?.toString() ?? '',
    subject: json['subject']?.toString() ?? '',
    status: SupportTicketStatus.fromWire(json['status']?.toString()),
    category: SupportCategory.fromWire(json['category']?.toString()),
    messagesCount: _int(json['messages_count']),
    createdAt: _date(json['created_at']) ?? DateTime.now(),
    lastMessageAt: _date(json['last_message_at']),
  );
}

SupportMessage supportMessageFromJson(Object? raw) {
  final json = _map(raw);
  return SupportMessage(
    id: json['id']?.toString() ?? '',
    body: json['body']?.toString() ?? '',
    isMine: json['is_mine'] == true,
    fromSupport: json['from_support'] == true,
    createdAt: _date(json['created_at']) ?? DateTime.now(),
  );
}

List<SupportTicket> supportTicketsFromJson(List<dynamic> raw) =>
    [for (final item in raw) supportTicketFromJson(item)]
      ..sort((a, b) => b.lastActivity.compareTo(a.lastActivity));

SupportTicketDetail supportTicketDetailFromJson(Map<String, dynamic> json) {
  final messages = json['messages'];
  return SupportTicketDetail(
    ticket: supportTicketFromJson(json),
    messages: [
      if (messages is List)
        for (final item in messages) supportMessageFromJson(item),
    ],
  );
}

Map<String, dynamic> supportTicketDraftToJson(SupportTicketDraft draft) => {
  'subject': draft.subject.trim(),
  'body': draft.body.trim(),
  'category': draft.category.wire,
};
