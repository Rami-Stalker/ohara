import 'package:flutter/widgets.dart';

import 'package:ohara/features/live/data/live_remote_datasource.dart';
import 'package:ohara/features/live/presentation/video/livekit_video_session.dart';

/// The app's side of the video provider. The server decides which provider a
/// stream uses and hands back a [LiveJoin]; this turns that into a picture.
///
/// Swapping providers is one class implementing this and one case in
/// [createLiveVideoSession] — nothing on the stream screens changes.
abstract class LiveVideoSession extends ChangeNotifier {
  /// Joins the room. A publishing join also turns her camera and mic on.
  Future<void> connect(LiveJoin join);

  bool get connected;

  /// Whether there is a picture to show yet (the host may still be joining).
  bool get hasVideo;

  /// Others in the room right now — what the host sees as «مشاهدة».
  int get audience;

  bool get cameraOn;
  bool get micOn;

  Future<void> setCamera({required bool on});
  Future<void> setMic({required bool on});
  Future<void> flipCamera();

  /// The main picture: the host's camera for everyone, her own for her.
  Widget buildView(BuildContext context, {required Widget placeholder});

  Future<void> close();
}

/// Null for a provider this build does not know: the stream screen then
/// shows the products and comments without the picture rather than failing.
LiveVideoSession? createLiveVideoSession(String provider) => switch (provider) {
  'livekit' => LiveKitVideoSession(),
  _ => null,
};
