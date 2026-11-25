import 'package:equatable/equatable.dart';

/// How a conversation came to exist. The server decides this — a chat opened
/// from a product is a `product` chat forever, even once the talk moves on —
/// and the list uses it to caption the row.
enum ChatContext { direct, product, order, support }

class ChatThreadEntity extends Equatable {
  const ChatThreadEntity({
    required this.id,
    required this.title,
    required this.avatarUrl,
    required this.lastMessage,
    required this.unreadCount,
    required this.updatedAt,
    this.context = ChatContext.direct,
    this.peerId,
    this.peerName,
    this.productId,
    this.sellerOrderId,
    this.lastSeenAt,
    this.isOnline = false,
    this.markedUnread = false,
    this.pinnedAt,
    this.peerResponseHours,
  });

  final String id;
  final String title;
  final String avatarUrl;
  final String lastMessage;
  final int unreadCount;
  final DateTime updatedAt;
  final ChatContext context;

  /// The other side of the conversation. Null only for a malformed thread with
  /// no second participant; blocking and reporting are hidden when it is.
  final String? peerId;
  final String? peerName;

  /// What the conversation is about, when it is about something. A product
  /// chat carries the product; an order chat carries the seller's parcel.
  final String? productId;
  final String? sellerOrderId;

  /// When the peer was last online. Only meaningful while [isOnline] is false.
  final DateTime? lastSeenAt;
  final bool isOnline;

  /// «تعليم كغير مقروءة» — she set it aside to come back to. Counts as unread
  /// (lit row, under the «غير المقروءة» filter) until she opens it again,
  /// even with no new message in it.
  final bool markedUnread;

  /// «تثبيت المحادثة» — when she pinned it; null when it is not pinned.
  final DateTime? pinnedAt;

  bool get hasUnread => unreadCount > 0 || markedUnread;
  bool get isPinned => pinnedAt != null;

  /// «تردّ عادةً خلال…» — the boutique's median first-reply time, in hours.
  /// Only on a customer's header, and only with enough history to say.
  final double? peerResponseHours;

  ChatThreadEntity copyWith({
    String? lastMessage,
    int? unreadCount,
    DateTime? updatedAt,
    DateTime? lastSeenAt,
    bool? isOnline,
    bool? markedUnread,
    DateTime? pinnedAt,
    bool unpin = false,
  }) {
    return ChatThreadEntity(
      id: id,
      title: title,
      avatarUrl: avatarUrl,
      lastMessage: lastMessage ?? this.lastMessage,
      unreadCount: unreadCount ?? this.unreadCount,
      updatedAt: updatedAt ?? this.updatedAt,
      context: context,
      peerId: peerId,
      peerName: peerName,
      productId: productId,
      sellerOrderId: sellerOrderId,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      isOnline: isOnline ?? this.isOnline,
      markedUnread: markedUnread ?? this.markedUnread,
      pinnedAt: unpin ? null : (pinnedAt ?? this.pinnedAt),
      peerResponseHours: peerResponseHours,
    );
  }

  @override
  List<Object?> get props => [
    id,
    title,
    avatarUrl,
    lastMessage,
    unreadCount,
    updatedAt,
    context,
    peerId,
    peerName,
    productId,
    sellerOrderId,
    lastSeenAt,
    isOnline,
    markedUnread,
    pinnedAt,
    peerResponseHours,
  ];
}
