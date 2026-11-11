/// «الدعم الفني» — a conversation between a customer and the platform.
///
/// The server already answered `/support/tickets` and the admin console was
/// already working the queue; what was missing was the customer's side of the
/// conversation. These are the shapes that side reads.
library;

/// Where a conversation stands, from her point of view.
///
/// The server names whose turn it is: `OPEN` waits on support, `PENDING` waits
/// on her. That distinction is the one she cares about — «وصلني رد؟» — so it
/// is kept rather than collapsed into open/closed.
enum SupportTicketStatus {
  open('OPEN'),
  pending('PENDING'),
  resolved('RESOLVED'),
  closed('CLOSED');

  const SupportTicketStatus(this.wire);

  final String wire;

  static SupportTicketStatus fromWire(String? value) =>
      values.firstWhere((s) => s.wire == value, orElse: () => open);

  /// Closed is final: the server refuses a reply to it.
  bool get acceptsReplies => this != closed;
}

/// What the conversation is about. Free text on the server, so a new topic
/// never needs a release — these are just the ones the app offers.
enum SupportCategory {
  order('order'),
  payment('payment'),
  returns('return'),
  account('account'),
  general('general');

  const SupportCategory(this.wire);

  final String wire;

  static SupportCategory fromWire(String? value) =>
      values.firstWhere((c) => c.wire == value, orElse: () => general);
}

/// One conversation, as the list shows it.
class SupportTicket {
  const SupportTicket({
    required this.id,
    required this.subject,
    required this.status,
    required this.category,
    required this.messagesCount,
    required this.createdAt,
    this.lastMessageAt,
  });

  final String id;
  final String subject;
  final SupportTicketStatus status;
  final SupportCategory category;
  final int messagesCount;
  final DateTime createdAt;
  final DateTime? lastMessageAt;

  /// What the list sorts and dates by: the last word said, or the opening.
  DateTime get lastActivity => lastMessageAt ?? createdAt;
}

/// One message inside a conversation.
class SupportMessage {
  const SupportMessage({
    required this.id,
    required this.body,
    required this.isMine,
    required this.fromSupport,
    required this.createdAt,
  });

  final String id;
  final String body;
  final bool isMine;
  final bool fromSupport;
  final DateTime createdAt;
}

/// A conversation with everything said in it, oldest first.
class SupportTicketDetail {
  const SupportTicketDetail({required this.ticket, required this.messages});

  final SupportTicket ticket;
  final List<SupportMessage> messages;
}

/// What she writes when she opens a new conversation.
class SupportTicketDraft {
  const SupportTicketDraft({
    required this.subject,
    required this.body,
    required this.category,
  });

  final String subject;
  final String body;
  final SupportCategory category;
}
