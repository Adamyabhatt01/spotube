import 'dart:async';

import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/utils/perf_counters.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

abstract interface class YouTubeEngine {
  Future<Video> getVideo(String videoId);
  Future<StreamManifest> getStreamManifest(String videoId);
  Future<List<YouTubeSearchResult>> searchVideos(String query);

  /// Muxed + video-only + audio-only playback rows. `getStreamManifest`
  /// remains the audio-only projection; this does not alter it. Default:
  /// audio-only bundle for engines that cannot answer video.
  Future<PlaybackBundle> getPlaybackManifest(String videoId) async {
    final manifest = await getStreamManifest(videoId);
    return PlaybackBundle(
      videoId: videoId,
      engine: runtimeType.toString(),
      audioOnly: manifest.audioOnly
          .map(
            (stream) => PlaybackStream(
              url: stream.url,
              container: stream.container.name,
              audioCodec: stream.audioCodec,
              bitrate: stream.bitrate.bitsPerSecond,
              hasVideo: false,
              hasAudio: true,
              engine: runtimeType.toString(),
              itag: stream.tag,
            ),
          )
          .toList(),
    );
  }
}

/// Optional engine capability: a search tier biased toward uploads that
/// actually contain footage.
///
/// The video resolver needs a picture, so the music-catalog tier is the wrong
/// page to ask: for a popular song it answers with auto-generated "- Topic"
/// art tracks whose only stream is a 360×360 still. The audio path keeps
/// [YouTubeEngine.searchVideos]. Engines that index regular YouTube results
/// do not need to implement this; callers fall back to `searchVideos`.
abstract interface class VideoFootageSearch {
  Future<List<YouTubeSearchResult>> searchVideoFootage(String query);
}

/// Wall-clock ceiling for a single call into a YouTube backend.
///
/// yt-dlp is killed when it misses this budget: `YtDlpProcess` swaps the
/// package's handle-free `Process.run` for `Process.start` (R-11). The other
/// backends cannot be — `flutter_new_pipe_extractor` exposes no process seam,
/// and explode waits on an isolate reply — so for those a timeout still only
/// abandons the await, and the CLI or isolate runs to its own completion while
/// its answer is discarded.
const engineCallBudget = Duration(seconds: 15);

/// Runs one engine [request] under [engineCallBudget], timing it either way.
Future<T> withinEngineCallBudget<T>(
  String call,
  Future<T> Function() request, {
  Duration budget = engineCallBudget,
}) async {
  final stopwatch = Stopwatch()..start();
  try {
    return await request().timeout(budget);
  } on TimeoutException {
    PerfCounters.note('engine.$call.timeout');
    rethrow;
  } finally {
    PerfCounters.time('engine.$call', stopwatch.elapsed);
  }
}

/// One row of a search result page.
///
/// Deliberately not [Video]: that model requires a parseable [ChannelId] and a
/// non-null view count, while search pages legitimately omit both. A yt-dlp
/// flat-playlist row for a music upload comes back with `channel_id: null`,
/// and music uploads are precisely where the wanted video usually lives — so
/// building a [Video] there made the whole page fail on its best candidate.
/// Search therefore only carries fields every provider can answer.
class YouTubeSearchResult {
  final String id;
  final String title;
  final String author;
  final Duration? duration;
  final String? description;
  final DateTime? uploadDate;
  final int? viewCount;
  final int? likeCount;
  final bool? isLive;

  /// A YouTube Short. Only some providers can answer this, so it is nullable.
  final bool? isShortForm;

  const YouTubeSearchResult({
    required this.id,
    required this.title,
    required this.author,
    this.duration,
    this.description,
    this.uploadDate,
    this.viewCount,
    this.likeCount,
    this.isLive,
    this.isShortForm,
  });

  factory YouTubeSearchResult.fromVideo(Video video) {
    return YouTubeSearchResult(
      id: video.id.value,
      title: video.title,
      author: video.author,
      duration: video.duration,
      description: video.description,
      uploadDate: video.uploadDate,
      viewCount: video.engagement.viewCount,
      likeCount: video.engagement.likeCount,
      isLive: video.isLive,
    );
  }
}
