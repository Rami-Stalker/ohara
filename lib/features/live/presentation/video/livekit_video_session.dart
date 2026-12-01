import 'package:flutter/widgets.dart';
import 'package:livekit_client/livekit_client.dart';

import 'package:ohara/features/live/data/live_remote_datasource.dart';
import 'package:ohara/features/live/presentation/video/live_video_session.dart';

/// [LiveVideoSession] over LiveKit. The only file that knows LiveKit exists.
class LiveKitVideoSession extends LiveVideoSession {
  final Room _room = Room(
    roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
  );
  EventsListener<RoomEvent>? _events;
  bool _publishing = false;
  bool _connected = false;
  bool _closed = false;
  CameraPosition _position = CameraPosition.front;

  @override
  Future<void> connect(LiveJoin join) async {
    _room.addListener(_changed);
    _events = _room.createListener()..on<RoomEvent>((_) => _changed());
    await _room.connect(join.url, join.token);
    _connected = true;
    _publishing = join.canPublish;
    if (_publishing) {
      await _room.localParticipant?.setCameraEnabled(true);
      await _room.localParticipant?.setMicrophoneEnabled(true);
    }
    _changed();
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  VideoTrack? get _track {
    if (_publishing) {
      return _room.localParticipant?.videoTrackPublications
          .map((publication) => publication.track)
          .whereType<VideoTrack>()
          .firstOrNull;
    }
    return _room.remoteParticipants.values
        .expand((participant) => participant.videoTrackPublications)
        .map((publication) => publication.track)
        .whereType<VideoTrack>()
        .firstOrNull;
  }

  @override
  bool get connected => _connected && !_closed;

  @override
  bool get hasVideo => _track != null;

  @override
  int get audience => _room.remoteParticipants.length;

  @override
  bool get cameraOn => _room.localParticipant?.isCameraEnabled() ?? false;

  @override
  bool get micOn => _room.localParticipant?.isMicrophoneEnabled() ?? false;

  @override
  Future<void> setCamera({required bool on}) async {
    await _room.localParticipant?.setCameraEnabled(on);
    _changed();
  }

  @override
  Future<void> setMic({required bool on}) async {
    await _room.localParticipant?.setMicrophoneEnabled(on);
    _changed();
  }

  @override
  Future<void> flipCamera() async {
    final track = _track;
    if (track is! LocalVideoTrack) return;
    _position = _position == CameraPosition.front
        ? CameraPosition.back
        : CameraPosition.front;
    await track.setCameraPosition(_position);
    _changed();
  }

  @override
  Widget buildView(BuildContext context, {required Widget placeholder}) {
    final track = _track;
    if (track == null) return placeholder;
    return VideoTrackRenderer(
      track,
      key: ValueKey(track.sid),
      fit: VideoViewFit.cover,
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _room.removeListener(_changed);
    await _events?.dispose();
    await _room.disconnect();
    await _room.dispose();
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }
}
