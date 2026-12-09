import 'package:spotube/models/database/database.dart';
import 'package:spotube/services/youtube_engine/newpipe_engine.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';
import 'package:spotube/services/youtube_engine/youtube_explode_engine.dart';
import 'package:spotube/services/youtube_engine/yt_dlp_engine.dart';
import 'package:spotube/services/youtube_engine/yt_extract_engine.dart';
import 'package:spotube/services/youtube_engine/yt_extract_native_engine.dart';

/// Builds the [YouTubeEngine] for a persisted [YoutubeClientEngine].
///
/// One mapping for every caller (the plugin-facing provider and the source
/// resolver cascade), so a newly added engine cannot work in one path and
/// silently fall back in the other. Callers that need a usable engine on a
/// platform where [mode] is unavailable must check
/// [YoutubeClientEngine.isAvailableForPlatform] first.
YouTubeEngine buildYouTubeEngine(YoutubeClientEngine mode) {
  return switch (mode) {
    YoutubeClientEngine.newPipe => NewPipeEngine(),
    YoutubeClientEngine.ytDlp => YtDlpEngine(),
    YoutubeClientEngine.youtubeExplode => YouTubeExplodeEngine(),
    YoutubeClientEngine.ytExtract => _ytExtract(),
  };
}

/// The native bridge when it is linked, the CLI otherwise.
///
/// Kept as an if/return rather than a conditional expression: Dart computes
/// the least upper bound of two unrelated implementing classes as `Object`,
/// so `cond ? A() : B()` is not a [YouTubeEngine] expression on its own.
YouTubeEngine _ytExtract() {
  if (YtExtractNativeEngine.isSupported) return YtExtractNativeEngine();
  return YtExtractEngine();
}
