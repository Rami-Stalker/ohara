import 'package:ohara/core/router/app_router_provider.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/settings/domain/entities/notification_entity.dart';

/// Where a notification points, when it points anywhere.
///
/// Read off the `data` payload the server already attaches. A notice with
/// nothing to open simply marks itself read.
String? notificationDestination(NotificationEntity notification) {
  // The server's own routing first: it is what the phone notification
  // opens, and it knows destinations this table does not — a support
  // reply, a restocked piece, a verification decision. Its fallback is the
  // inbox itself, which is where she already is.
  if (notification.deepLink case final link?) {
    final uri = Uri.tryParse(link);
    final path = uri == null ? null : deepLinkPath(uri);
    if (path != null && Uri.parse(path).path != RoutePaths.notifications) {
      return path;
    }
  }

  final data = notification.data;
  String? id(String key) {
    final value = data[key];
    return value is String && value.isNotEmpty ? value : null;
  }

  // A room notice opens the room it folded — which is the whole reason the
  // coalesced line keeps its `room_id` rather than the id of whichever
  // gesture happened to arrive last.
  final roomId = id('room_id');
  if (roomId != null) return RoutePaths.roomOf(roomId);

  final orderId = id('order_id');
  if (orderId != null) return RoutePaths.orderDetailOf(orderId);

  // A like, a comment, a reply, a new post: the piece itself, opened on what
  // the notice was about.
  final contentId = id('content_id') ?? id('contentId');
  if (contentId != null) {
    final base = RoutePaths.contentDetailOf(contentId);
    final commentId = id('comment_id') ?? id('commentId');
    return switch (notification.type) {
      NotificationEntityType.like => '$base?focus=likes',
      NotificationEntityType.comment when commentId != null =>
        '$base?focus=comments&comment=$commentId',
      NotificationEntityType.comment => '$base?focus=comments',
      _ => base,
    };
  }

  final productId = id('product_id');
  if (productId != null) return RoutePaths.productDetailsOf(productId);

  final userId = id('user_id') ?? id('follower_id');
  if (userId != null) return RoutePaths.userProfileOf(userId);

  if (id('chat_id') != null) return RoutePaths.chats;

  // «إعلانات المتاجر»: her plan and her campaigns live in the ads centre;
  // a plan payment waiting on finance lives on the finance desk.
  switch (id('kind')) {
    case 'store_team_invite' || 'store_team_removed':
      return RoutePaths.storeMemberships;
    case 'ad_plan' || 'ad_campaign':
      return RoutePaths.sellerAds;
    case 'ad_plan_purchase':
      return RoutePaths.adminFinancials;
  }

  return switch (notification.type) {
    NotificationEntityType.coupon => RoutePaths.coupons,
    NotificationEntityType.promo => RoutePaths.coupons,
    NotificationEntityType.message => RoutePaths.chats,
    _ => null,
  };
}
