import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/video_player/video_source_resolver.dart';

enum VideoSessionStatus {
  idle,
  loading,
  ready,
  failed,
  unsupported,
  stopped,
}

enum VideoSoundMode { separate, sameSource }

/// What the session is currently doing, so the surface can say something
/// truer than "Loading…". `none` when nothing is in flight.
enum VideoStage { none, searching, stream, mounting }

class VideoSessionState {
  final String videoId;
  final VideoSessionStatus status;
  final PlaybackBundle? bundle;
  final VideoPlaybackSelection? selection;
  final VideoMatchKind matchKind;
  final String? matchLabel;
  final String? error;
  final VideoSoundMode soundMode;
  final bool mountedAudio;
  final bool prefetching;
  final bool pictureActive;
  final VideoStage stage;

  const VideoSessionState({
    required this.videoId,
    required this.status,
    this.bundle,
    this.selection,
    this.matchKind = VideoMatchKind.unknown,
    this.matchLabel,
    this.error,
    this.soundMode = VideoSoundMode.separate,
    this.mountedAudio = false,
    this.prefetching = false,
    this.pictureActive = false,
    this.stage = VideoStage.none,
  });

  bool get hasPicture =>
      status == VideoSessionStatus.ready && selection != null;

  VideoSessionState copyWith({
    String? videoId,
    VideoSessionStatus? status,
    PlaybackBundle? bundle,
    VideoPlaybackSelection? selection,
    VideoMatchKind? matchKind,
    String? matchLabel,
    String? error,
    VideoSoundMode? soundMode,
    bool? mountedAudio,
    bool? prefetching,
    bool? pictureActive,
    VideoStage? stage,
    bool clearSelection = false,
    bool clearBundle = false,
    bool clearError = false,
  }) =>
      VideoSessionState(
        videoId: videoId ?? this.videoId,
        status: status ?? this.status,
        bundle: clearBundle ? null : (bundle ?? this.bundle),
        selection: clearSelection ? null : (selection ?? this.selection),
        matchKind: matchKind ?? this.matchKind,
        matchLabel: matchLabel ?? this.matchLabel,
        error: clearError ? null : (error ?? this.error),
        soundMode: soundMode ?? this.soundMode,
        mountedAudio: mountedAudio ?? this.mountedAudio,
        prefetching: prefetching ?? this.prefetching,
        pictureActive: pictureActive ?? this.pictureActive,
        stage: stage ?? this.stage,
      );

  static const initial = VideoSessionState(
    videoId: '',
    status: VideoSessionStatus.idle,
  );
}
