import 'dart:io';
import 'dart:typed_data';

import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A photograph or screenshot she took a moment ago — what the conversation
/// offers to send, as WhatsApp does after a screenshot.
class RecentPhoto {
  const RecentPhoto({
    required this.id,
    required this.thumbnail,
    required this.isScreenshot,
    required Future<Uint8List?> Function() load,
  }) : _load = load;

  /// The gallery's id for it — remembered once offered, so the same picture
  /// is suggested once and never again.
  final String id;

  /// A small square preview for the suggestion card.
  final Uint8List thumbnail;
  final bool isScreenshot;

  final Future<Uint8List?> Function() _load;

  /// The picture itself as a JPEG, at most 2048 px on its long side — always
  /// a JPEG, whatever the camera wrote (an iPhone's HEIC is not something the
  /// upload endpoint accepts), and small enough for a Syrian mobile link.
  Future<Uint8List?> loadJpeg() => _load();
}

/// Reads the newest picture in her gallery — and only once she has said yes.
///
/// Off by default. The conversation shows a one-time invitation; turning it on
/// is the only thing that ever asks for photo access, and saying "not now"
/// means the app never reads the gallery for this at all. With limited access
/// (iOS «Selected Photos», Android 14's partial access) it simply sees fewer
/// pictures; that is fine.
class RecentPhotoService {
  RecentPhotoService({
    this.window = const Duration(minutes: 3),
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  /// How recent "just took" is.
  final Duration window;
  final DateTime Function() _now;

  static const _enabledKey = 'chat.recent_photo.enabled';
  static const _inviteDismissedKey = 'chat.recent_photo.invite_dismissed';
  static const _handledKey = 'chat.recent_photo.handled_id';

  static const _request = PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.image,
      mediaLocation: false,
    ),
  );

  static const bool featureEnabled = false;

bool get _supported =>
    featureEnabled && (Platform.isAndroid || Platform.isIOS);

  Future<bool> isEnabled() async {
    if (!_supported) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey) ?? false;
  }

  /// Whether to show the one-time invitation: not on, and not declined.
  Future<bool> shouldInvite() async {
    if (!_supported) return false;
    final prefs = await SharedPreferences.getInstance();
    return !(prefs.getBool(_enabledKey) ?? false) &&
        !(prefs.getBool(_inviteDismissedKey) ?? false);
  }

  Future<void> dismissInvite() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_inviteDismissedKey, true);
  }

  /// Asks for photo access — the one place that does — and remembers her
  /// answer. Returns whether suggestions are now on.
  Future<bool> enable() async {
    if (!_supported) return false;
    final state = await PhotoManager.requestPermissionExtend(
      requestOption: _request,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_inviteDismissedKey, true);
    if (!state.hasAccess) return false;
    await prefs.setBool(_enabledKey, true);
    // Whatever is already in the gallery is not "just taken": start from now.
    final newest = await _newest(since: null);
    if (newest != null) await markHandled(newest.id);
    return true;
  }

  /// The picture taken within [window], if there is one she has not already
  /// been offered. Never asks for permission; a revoked one simply yields
  /// nothing.
  Future<RecentPhoto?> latest() async {
    if (!await isEnabled()) return null;
    final state = await PhotoManager.getPermissionState(
      requestOption: _request,
    );
    if (!state.hasAccess) return null;

    final asset = await _newest(since: _now().subtract(window));
    if (asset == null) return null;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_handledKey) == asset.id) return null;

    final thumbnail = await asset.thumbnailDataWithSize(
      const ThumbnailSize.square(240),
      quality: 80,
    );
    if (thumbnail == null) return null;
    return RecentPhoto(
      id: asset.id,
      thumbnail: thumbnail,
      isScreenshot: _isScreenshot(asset),
      load: () => asset.thumbnailDataWithOption(
        Platform.isIOS
            ? ThumbnailOption.ios(
                size: const ThumbnailSize.square(2048),
                quality: 88,
                deliveryMode: DeliveryMode.highQualityFormat,
                resizeMode: ResizeMode.exact,
              )
            : const ThumbnailOption(
                size: ThumbnailSize.square(2048),
                quality: 88,
              ),
      ),
    );
  }

  /// Offered once — sent or waved away, it is not suggested again.
  Future<void> markHandled(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_handledKey, id);
  }

  Future<AssetEntity?> _newest({required DateTime? since}) async {
    final now = _now();
    final assets = await PhotoManager.getAssetListPaged(
      page: 0,
      pageCount: 1,
      type: RequestType.image,
      filterOption: FilterOptionGroup(
        createTimeCond: since == null
            ? null
            : DateTimeCond(
                min: since,
                // A little ahead, for a camera clock a second off the phone's.
                max: now.add(const Duration(minutes: 1)),
              ),
        orders: const [OrderOption()],
      ),
    );
    return assets.isEmpty ? null : assets.first;
  }

  /// iOS marks screenshots outright; Android files them in a Screenshots
  /// folder.
  static bool _isScreenshot(AssetEntity asset) {
    if (Platform.isIOS) {
      // PHAssetMediaSubtypePhotoScreenshot.
      return asset.subtype & 4 != 0;
    }
    final path = '${asset.relativePath ?? ''}/${asset.title ?? ''}'
        .toLowerCase();
    return path.contains('screenshot');
  }
}
