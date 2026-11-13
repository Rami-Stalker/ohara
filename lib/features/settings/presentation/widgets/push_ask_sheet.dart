import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/notifications/push_notification_service.dart';
import 'package:ohara/core/notifications/push_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The moments worth asking for phone notifications.
enum PushAskMoment {
  /// She has just placed an order and is about to wait for it.
  order,

  /// She has just written to support and is about to wait for the answer.
  support,

  /// A boutique opening her dashboard. Sellers never check out or open a
  /// ticket, so without this they were never asked — and Android 13 keeps
  /// every notification of an app that never asked hidden.
  store,

  /// Support and admin staff opening the console, for the same reason.
  staff,
}

/// Asks for phone notifications at the moment she has a reason to want them.
///
/// Both platforms show the system prompt once, and a "no" is permanent. The
/// only place it used to be asked was the switch in «الإشعارات» settings,
/// which most women never open — so on Android 13+ and on every iPhone, the
/// news that her parcel shipped reached almost nobody's lock screen.
///
/// So this asks right after she does something she will wait on, in our own
/// words first: the system dialog only appears once she has said yes here.
/// «مش هلّق» costs nothing — the system question is still unspent — and is
/// not asked again for [_cooldown].
///
/// Does nothing when push is unavailable in this build, already decided by the
/// system, or asked recently. When permission already exists it quietly makes
/// sure this handset is registered.
Future<void> maybeAskForPush(
  BuildContext context,
  WidgetRef ref,
  PushAskMoment moment,
) async {
  final push = ref.read(pushServiceProvider);
  if (!push.isAvailable) return;

  final permission = await push.permission();
  if (!context.mounted) return;
  if (permission == PushPermission.granted ||
      permission == PushPermission.provisional) {
    await ref
        .read(pushRegistrarProvider)
        .attach(locale: context.l10n.localeName);
    return;
  }
  if (permission != PushPermission.notDetermined) return;
  if (!await _dueToAsk()) return;
  if (!context.mounted) return;

  final wants = await DsBottomSheet.show<bool>(
    context,
    builder: (_) => _PushAskSheet(moment: moment),
  );
  await _remember();
  if (wants != true || !context.mounted) return;

  final answer = await push.request();
  ref.invalidate(pushPermissionProvider);
  if (!context.mounted) return;
  if (answer == PushPermission.granted ||
      answer == PushPermission.provisional) {
    await ref
        .read(pushRegistrarProvider)
        .attach(locale: context.l10n.localeName);
    if (context.mounted) {
      DsSnackbar.success(context, context.l10n.pushAskEnabled);
    }
  }
}

const _askedAtKey = 'push_ask_last_at';
const _cooldown = Duration(days: 14);

Future<bool> _dueToAsk() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt(_askedAtKey);
    if (last == null) return true;
    final askedAt = DateTime.fromMillisecondsSinceEpoch(last);
    return DateTime.now().difference(askedAt) >= _cooldown;
  } catch (_) {
    // Storage unavailable: asking once more is better than never asking.
    return true;
  }
}

Future<void> _remember() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_askedAtKey, DateTime.now().millisecondsSinceEpoch);
  } catch (_) {}
}

class _PushAskSheet extends StatelessWidget {
  const _PushAskSheet({required this.moment});

  final PushAskMoment moment;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    final (title, body) = switch (moment) {
      PushAskMoment.order => (l10n.pushAskOrderTitle, l10n.pushAskOrderBody),
      PushAskMoment.support => (
        l10n.pushAskSupportTitle,
        l10n.pushAskSupportBody,
      ),
      PushAskMoment.store => (l10n.pushAskStoreTitle, l10n.pushAskStoreBody),
      PushAskMoment.staff => (l10n.pushAskStaffTitle, l10n.pushAskStaffBody),
    };

    return DsSheetScaffold(
      scrollable: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            Icons.notifications_active_rounded,
            size: DsSizes.iconXl,
            color: colors.primary,
          ),
          DsGaps.vMd,
          Text(
            title,
            textAlign: TextAlign.center,
            style: context.dsText.sectionTitle.bold.tint(colors.onSurface),
          ),
          DsGaps.vXs,
          Text(
            body,
            textAlign: TextAlign.center,
            style: context.dsText.body.tint(colors.onSurfaceVariant),
          ),
          DsGaps.vXl,
          PrimaryButton(
            label: l10n.pushAskAllow,
            icon: Icons.notifications_rounded,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          DsGaps.vXs,
          DsButton(
            label: l10n.pushAskLater,
            variant: DsButtonVariant.tonal,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }
}

/// Asks once the screen it wraps has appeared — for the places a role
/// arrives at rather than acts in, like a seller's dashboard.
class PushAskOnArrival extends ConsumerStatefulWidget {
  const PushAskOnArrival({
    super.key,
    required this.moment,
    required this.child,
  });

  final PushAskMoment moment;
  final Widget child;

  @override
  ConsumerState<PushAskOnArrival> createState() => _PushAskOnArrivalState();
}

class _PushAskOnArrivalState extends ConsumerState<PushAskOnArrival> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeAskForPush(context, ref, widget.moment);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
