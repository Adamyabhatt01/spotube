import 'package:spotube/services/video_player/playback_bundle.dart';

export 'package:spotube/services/video_player/playback_bundle.dart'
    show
        PlaybackBundle,
        PlaybackStream,
        VideoPlaybackSelection,
        videoCandidates,
        audioCandidates,
        defaultSelection,
        explicitSelection;

/// Build `VideoPlaybackSelection` from a `PlaybackBundle`.
/// Re-exports `defaultSelection`/`explicitSelection`.
VideoPlaybackSelection? selectionFor(
  PlaybackBundle bundle, {
  bool sameSource = false,
}) =>
    defaultSelection(bundle, sameSource: sameSource);
