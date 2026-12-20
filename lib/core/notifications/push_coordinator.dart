import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/app/bootstrap.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/notifications/activity_signals.dart';
import 'package:ohara/core/notifications/push_message.dart';
import 'package:ohara/core/notifications/push_notification_service.dart';
import 'package:ohara/core/notifications/push_providers.dart';
import 'package:ohara/core/observability/error_reporter.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/router/app_router_provider.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/auth/presentation/providers/auth_state.dart';
import 'package:ohara/features/settings/domain/entities/notification_entity.dart';
import 'package:ohara/features/settings/presentation/notification_destination.dart';
import 'package:ohara/features/settings/presentation/providers/settings_provider.dart';

/// Everything that has to happen *around* a push, wrapped around the app.
///
/// A widget rather than a provider because two of its four jobs need the
/// widget lifecycle: it has to survive for as long as the app does, and it has
/// to be able to wait for the router before it navigates.
///
/// The four jobs:
///
///  1. **Start the push service**, once, at launch.
///  2. **Keep the server's idea of this handset current** — register on sign
///     in, unregister on sign out, re-register when the provider rotates the
///     token.
///  3. **Route a tap**, from all three of the states a tap can happen in.
///  4. **Refresh the inbox** when one arrives while she is looking at the app,
///     so the bell's unread badge does not disagree with her lock screen.
///
/// ## Why the cold start is held rather than acted on
///
/// A notification tapped from the lock screen launches the app, and the
/// message is waiting before the first frame is built — before the router
/// exists and long before the session has been restored from secure storage.
/// Navigating then would either throw or land on the auth guard's redirect and
/// be lost. So the message is held and flushed at the first moment auth has
/// settled, which is the earliest instant the destination can be decided
/// correctly.
class PushCoordinator extends ConsumerStatefulWidget {
  const PushCoordinator({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<PushCoordinator> createState() => _PushCoordinatorState();
}

class _PushCoordinatorState extends ConsumerState<PushCoordinator>
    with WidgetsBindingObserver {
  StreamSubscription<PushMessage>? _opened;
  StreamSubscription<PushMessage>? _received;
  ProviderSubscription<AuthState>? _auth;

  /// A tap that arrived before the app was ready to act on it.
  PushMessage? _deferred;
  bool _ready = false;

  /// Whether the signed-in account's handset is currently registered, so a
  /// rebuild of the auth state — which happens on every profile edit — does
  /// not re-send the token each time.
  String? _registeredFor;

  // ── The inbox, kept live while the app is open ───────────────────────────
  //
  // A push both rings the phone and refreshes the bell. Without one — a build
  // with no Firebase project, a phone that refused permission, a Huawei
  // handset — the bell only moved when a screen happened to reload it, so a
  // reply from support sat unseen while she was looking straight at the app.
  // So while the app is in front of her, the unread count is asked for every
  // [_pulseEvery] and on every return to the foreground; the list is only
  // re-read when the count moves, and a new notice is announced in the app
  // when the phone itself is not going to announce it.
  static const Duration _pulseEvery = Duration(seconds: 45);
  Timer? _pulse;
  bool _foreground = true;
  bool _checking = false;
  int? _lastUnread;
  final Set<String> _seen = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // After the first frame: `initialize` touches platform channels, and the
    // auth listener can fire synchronously, both of which are unsafe during a
    // widget's own construction.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulse?.cancel();
    unawaited(_opened?.cancel());
    unawaited(_received?.cancel());
    _auth?.close();
    super.dispose();
  }

  Future<void> _start() async {
    final push = ref.read(pushServiceProvider);
    await push.initialize();
    if (!mounted) return;

    _opened = push.onOpened.listen(_handleTap);
    _received = push.onReceived.listen(_handleArrival);

    // Whatever launched the app, kept until the session has settled.
    _deferred = push.takePendingLaunch();

    _auth = ref.listenManual<AuthState>(
      authNotifierProvider,
      (previous, next) => _onAuthChanged(next),
      fireImmediately: true,
    );
  }

  // ── Keeping the server current ───────────────────────────────────────────

  void _onAuthChanged(AuthState state) {
    if (!state.isInitialized) return;

    // The session is known now, so a held tap can be routed to the screen it
    // actually belongs on rather than bounced off the auth guard.
    if (!_ready) {
      _ready = true;
      final deferred = _deferred;
      _deferred = null;
      if (deferred != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _navigate(deferred));
      }
    }

    final userId = state.user?.id;
    if (userId == null) {
      _stopPulse();
      _lastUnread = null;
      _seen.clear();
      if (_registeredFor != null) {
        _registeredFor = null;
        unawaited(ref.read(pushRegistrarProvider).detach());
      }
      return;
    }

    if (_registeredFor == userId) return;
    _registeredFor = userId;
    _lastUnread = null;
    _seen.clear();
    // The first read only learns what is already there: nothing she had
    // before opening the app is announced as new.
    unawaited(_checkInbox(announce: false));
    _armPulse();
    unawaited(
      ref.read(pushRegistrarProvider).attach(
            // The server keeps this so a notification composed on its side —
            // rather than translated on this one — is written in her language.
            locale: _locale,
          ),
    );
  }

  // ── A notification arrives, or is tapped ─────────────────────────────────

  void _handleArrival(PushMessage message) {
    // The phone said so before the inbox did; do not wait for the round trip
    // to bring an order screen up to date.
    if (message.type == 'order' || message.type == 'payment') {
      ref.read(orderActivityProvider.notifier).state++;
    }
    // The badge on the bell and the notification on her lock screen have to
    // agree. Without this they disagree for as long as she stays on whatever
    // screen she is on, which is exactly the moment she would look.
    // The phone has announced this one already; the pulse must not repeat it.
    unawaited(_checkInbox(announce: false, force: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      if (_registeredFor == null) return;
      // Back in front of her: whatever arrived meanwhile is what she came
      // back to see.
      unawaited(_checkInbox());
      _armPulse();
    } else {
      _stopPulse();
    }
  }

  void _armPulse() {
    if (_registeredFor == null || !_foreground) return;
    _pulse ??= Timer.periodic(_pulseEvery, (_) => unawaited(_checkInbox()));
  }

  void _stopPulse() {
    _pulse?.cancel();
    _pulse = null;
  }

  Future<void> _checkInbox({bool announce = true, bool force = false}) async {
    if (_checking || _registeredFor == null) return;
    _checking = true;
    try {
      final count = await _UnreadCount(ref.read(dioProvider)).read();
      if (!mounted || count == null) return;
      if (!force && count == _lastUnread) return;
      final first = _lastUnread == null;
      _lastUnread = count;

      final inbox = ref.read(notificationInboxProvider.notifier);
      await inbox.load();
      if (!mounted) return;
      final items = ref.read(notificationInboxProvider).items;
      final fresh = [
        for (final item in items)
          if (!item.isRead && !_seen.contains(item.id)) item,
      ];
      _seen.addAll(items.map((item) => item.id));

      // A new order for her shop, or news about one of her purchases: every
      // screen that lists orders re-reads now rather than when she next
      // happens to pull it down.
      if (!first && fresh.any(_isOrderActivity)) {
        ref.read(orderActivityProvider.notifier).state++;
      }

      if (!announce || first || fresh.isEmpty) return;
      if (await _phoneAnnounces()) return;
      _announce(fresh.first, more: fresh.length - 1);
    } catch (_) {
      // A missed beat is retried on the next one; it must never surface.
    } finally {
      _checking = false;
    }
  }

  static bool _isOrderActivity(NotificationEntity notification) =>
      notification.type == NotificationEntityType.order ||
      notification.type == NotificationEntityType.payment;

  /// Whether this phone draws notifications itself — in which case an in-app
  /// banner on top would say everything twice.
  Future<bool> _phoneAnnounces() async {
    final push = ref.read(pushServiceProvider);
    if (!push.isAvailable) return false;
    final permission = await push.permission();
    return permission == PushPermission.granted ||
        permission == PushPermission.provisional;
  }

  void _announce(NotificationEntity notification, {required int more}) {
    final context = rootNavigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final l10n = context.l10n;
    final destination = notificationDestination(notification);
    final title = notification.title.trim().isEmpty
        ? l10n.notifNewInApp
        : notification.title.trim();
    DsSnackbar.show(
      context,
      message: more > 0 ? '$title (+$more)' : title,
      duration: const Duration(seconds: 5),
      actionLabel: l10n.notifView,
      onAction: () {
        unawaited(
          ref.read(notificationInboxProvider.notifier).markRead(notification),
        );
        ref
            .read(goRouterProvider)
            .push(
              more == 0 && destination != null
                  ? destination
                  : RoutePaths.notifications,
            );
      },
    );
  }

  void _handleTap(PushMessage message) {
    if (!_ready) {
      // Tapped during launch, before the session was known. Held rather than
      // dropped; `_onAuthChanged` flushes it.
      _deferred = message;
      return;
    }
    _navigate(message);
  }

  void _navigate(PushMessage message) {
    final link = message.deepLink;
    if (link == null || link.isEmpty) return;

    final uri = Uri.tryParse(link);
    if (uri == null) return;

    // The same fold the router applies to a link the operating system hands
    // the app, so a notification and a pasted link reach the same screen. In
    // `reem://order/abc` the first segment is the URI's *authority*, not part
    // of its path, and GoRouter matches on the path alone.
    final path = deepLinkPath(uri) ?? (uri.hasScheme ? null : link);
    if (path == null) return;

    try {
      ref.read(goRouterProvider).go(path);
      ErrorReporter.leaveBreadcrumb('push', 'opened ${message.type}');
      // Whatever she just opened, she has now seen — and the rest of the
      // inbox may have moved on while the app was closed.
      unawaited(ref.read(notificationInboxProvider.notifier).load());
    } catch (error, stack) {
      // A link naming a route this build does not have must not crash the app
      // she just opened. It stays where it was.
      ErrorReporter.report(
        error,
        stack,
        context: 'push.navigate',
      );
    }
  }

  /// Arabic unless she has explicitly chosen otherwise. "Follow the device"
  /// means Arabic here for the same reason it does in `MyApp`: the English
  /// bundle is a deferred phase, so an English handset must not pick it up by
  /// accident.
  String get _locale =>
      AppBootstrap.localeController.locale?.languageCode ?? 'ar';

  @override
  Widget build(BuildContext context) => widget.child;
}

/// `GET /notifications/unread-count` — the cheap question the pulse asks.
final class _UnreadCount extends BaseRemoteDataSource {
  const _UnreadCount(super.dio);

  Future<int?> read() async {
    final json = await getJson(ApiEndpoints.notificationsUnreadCount);
    final count = json['count'];
    return count is num ? count.toInt() : null;
  }
}
