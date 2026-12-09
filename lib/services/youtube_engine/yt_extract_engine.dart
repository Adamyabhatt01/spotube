import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http_parser/http_parser.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';
import 'package:spotube/services/youtube_engine/video_stream_builder.dart';
import 'package:spotube/utils/platform.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// `yt-extract`: lightweight in-process-capable Rust YouTube extractor.
///
/// `flutter_new_pipe_extractor` spawns a 27 MB JVM `NewPipeCLI` and returns
/// only a 360p muxed stream; this crate is a ~3 MB Rust binary that returns
/// full adaptive manifests (muxed + video-only + audio-only, up to source
/// resolution) with no JVM, and exposes a library for true in-process
/// embedding. Here it is reached as a thin CLI process for portability; the
/// JSON contract is `yt-extract manifest` / `search`.
///
/// Binary resolution: `YT_EXTRACT_BIN`, then `PATH`, then app dirs. Build
/// `rust/yt-extract` (`cargo build --release`).
class YtExtractEngine implements YouTubeEngine, VideoFootageSearch {
  YtExtractEngine({String? binaryPath}) : _binaryPath = binaryPath;

  static const String binaryName = 'yt-extract';

  /// Wall-clock ceiling for one CLI invocation.
  static const Duration callBudget = Duration(seconds: 30);

  final String? _binaryPath;

  static bool get isAvailableForPlatform => kIsAndroid || kIsDesktop;

  /// Resolve the `yt-extract` executable.
  static Future<String?> resolveBinaryPath() async {
    final env = Platform.environment['YT_EXTRACT_BIN'];
    if (env != null && env.isNotEmpty && await File(env).exists()) return env;
    final onPath = await _which(binaryName);
    if (onPath != null) return onPath;
    return null;
  }

  static Future<String?> _which(String bin) async {
    final sep = Platform.isWindows ? ';' : ':';
    final paths = (Platform.environment['PATH'] ?? '').split(sep);
    final name = Platform.isWindows ? '$bin.exe' : bin;
    for (final dir in paths) {
      if (dir.isEmpty) continue;
      final f = File('$dir${Platform.pathSeparator}$name');
      if (await f.exists()) return f.path;
    }
    return null;
  }

  Future<String> _binary() async {
    final explicit = _binaryPath;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final found = await resolveBinaryPath();
    if (found == null) {
      throw const YtExtractNotInstalledError();
    }
    return found;
  }

  Future<Map<String, dynamic>> _json(List<String> args) async {
    final binary = await _binary();
    final result = await Process.run(
      binary,
      args,
      workingDirectory: Directory.systemTemp.path,
    ).timeout(callBudget);
    final stdout = result.stdout.toString();
    if (result.exitCode != 0 && stdout.trim().isEmpty) {
      throw YtExtractException(
        'yt-extract exited ${result.exitCode}: ${result.stderr}',
      );
    }
    final decoded = jsonDecode(stdout);
    return decoded is Map<String, dynamic>
        ? decoded
        : throw const YtExtractException('unexpected output shape');
  }

  /// Pure mapping of `yt-extract manifest` JSON into a [PlaybackBundle].
  /// Exposed for testing without a binary.
  static PlaybackBundle parseManifest(
    Map<String, dynamic> json, {
    required String videoId,
    String engine = 'YtExtractEngine',
  }) {
    final videoStreams = (json['videoStreams'] as List? ?? const [])
        .whereType<Map<String, dynamic>>();
    final audioStreams = (json['streams'] as List? ?? const [])
        .whereType<Map<String, dynamic>>();

    Uri? url(Map<String, dynamic> s) =>
        Uri.tryParse((s['url'] ?? '') as String);

    int? asInt(Object? v) => v is num ? v.toInt() : int.tryParse('$v');

    final muxed = <PlaybackStream>[];
    final videoOnly = <PlaybackStream>[];
    for (final s in videoStreams) {
      final u = url(s);
      if (u == null) continue;
      final mime = (s['mime'] ?? '') as String;
      final isMuxed = s['muxed'] == true || s['hasAudio'] == true;
      final still = s['isStillCover'] == true;
      final container = containerFromMimeType(mime);
      if (isMuxed) {
        muxed.add(buildMuxedStream(
          url: u,
          videoId: videoId,
          container: container,
          videoCodec: s['videoCodec'] as String?,
          audioCodec: s['audioCodec'] as String?,
          bitrate: asInt(s['bitrate']),
          width: asInt(s['width']),
          height: asInt(s['height']),
          fps: asInt(s['fps']),
          itag: asInt(s['itag']) ?? 0,
          contentLength: asInt(s['contentLength']),
          engine: engine,
        ).copyWith(isStillCover: still));
      } else {
        videoOnly.add(buildVideoOnlyStream(
          url: u,
          videoId: videoId,
          container: container,
          videoCodec: s['videoCodec'] as String?,
          bitrate: asInt(s['bitrate']),
          width: asInt(s['width']),
          height: asInt(s['height']),
          fps: asInt(s['fps']),
          itag: asInt(s['itag']) ?? 0,
          contentLength: asInt(s['contentLength']),
          engine: engine,
        ).copyWith(isStillCover: still));
      }
    }

    final audioOnly = <PlaybackStream>[];
    for (final s in audioStreams) {
      final u = url(s);
      if (u == null) continue;
      audioOnly.add(buildAudioOnlyStream(
        url: u,
        videoId: videoId,
        container: containerFromMimeType((s['mime'] ?? '') as String),
        audioCodec: s['audioCodec'] as String?,
        bitrate: asInt(s['bitrate']),
        itag: asInt(s['itag']) ?? 0,
        contentLength: asInt(s['contentLength']),
        engine: engine,
      ));
    }

    return PlaybackBundle(
      videoId: videoId,
      engine: engine,
      muxed: muxed,
      videoOnly: videoOnly,
      audioOnly: audioOnly,
    );
  }

  @override
  Future<PlaybackBundle> getPlaybackManifest(String videoId) async {
    final json = await _json(['manifest', videoId]);
    return parseManifest(json, videoId: videoId);
  }

  @override
  Future<StreamManifest> getStreamManifest(String videoId) async =>
      audioManifestFromBundle(await getPlaybackManifest(videoId), videoId);

  /// Audio-only projection shared by the CLI and native engines.
  ///
  /// Audio-only rows win; a muxed row carries a video track that an audio
  /// player would download for nothing, so it is only used when the manifest
  /// has no audio-only row at all. Rows are sorted by bitrate so the first
  /// entry is the best fallback the plugin can offer.
  static StreamManifest audioManifestFromBundle(
    PlaybackBundle bundle,
    String videoId,
  ) {
    final rows = [
      ...(bundle.audioOnly.isNotEmpty
          ? bundle.audioOnly
          : bundle.muxed.where((row) => row.hasAudio)),
    ]..sort((a, b) => (b.bitrate ?? 0).compareTo(a.bitrate ?? 0));

    return StreamManifest([
      for (final stream in rows)
        AudioOnlyStreamInfo(
          VideoId(videoId),
          stream.itag,
          stream.url,
          _streamContainer(stream.container),
          (stream.contentLength ?? 0) > 0
              ? FileSize(stream.contentLength!)
              : FileSize.unknown,
          Bitrate(stream.bitrate ?? 0),
          stream.audioCodec ?? '',
          _audioQualityLabel(stream.bitrate),
          const [],
          MediaType.parse('audio/${stream.container}'),
          null,
        ),
    ]);
  }

  /// A [PlaybackStream] container is already normalized, but a manifest is
  /// untrusted input: an unknown name must not throw away every other row
  /// (`StreamContainer.parse` throws `ArgumentError`).
  static StreamContainer _streamContainer(String name) {
    return switch (name.toLowerCase()) {
      'webm' => StreamContainer.webM,
      '3gpp' => StreamContainer.tgpp,
      'm3u8' => StreamContainer.m3u8,
      _ => StreamContainer.mp4,
    };
  }

  static String _audioQualityLabel(int? bitrate) {
    final bits = bitrate ?? 0;
    if (bits > 130 * 1024) return 'high';
    if (bits > 64 * 1024) return 'medium';
    return 'low';
  }

  @override
  Future<Video> getVideo(String videoId) async {
    final json = await _json(['manifest', videoId]);
    return Video(
      VideoId(videoId),
      (json['title'] ?? '') as String,
      '',
      ChannelId(''),
      null,
      '',
      null,
      '',
      null,
      ThumbnailSet(videoId),
      const [],
      const Engagement(0, 0, 0),
      true,
    );
  }

  @override
  Future<List<YouTubeSearchResult>> searchVideos(String query) =>
      _search(query);

  /// `yt-extract search` already queries the regular videos tier.
  @override
  Future<List<YouTubeSearchResult>> searchVideoFootage(String query) =>
      _search(query);

  Future<List<YouTubeSearchResult>> _search(String query) async {
    final binary = await _binary();
    final result = await Process.run(
      binary,
      ['search', query, '--json'],
      workingDirectory: Directory.systemTemp.path,
    ).timeout(callBudget);
    final stdout = result.stdout.toString();
    if (result.exitCode != 0) {
      // A failed search is engine blockage, not "no such track": returning
      // an empty page here would let the resolver write a 6h negative cache
      // entry for a track the backend never actually looked for.
      throw YtExtractException(
        'yt-extract search exited ${result.exitCode}: ${result.stderr}',
      );
    }
    if (stdout.trim().isEmpty) return const [];
    final decoded = jsonDecode(stdout);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map((row) {
          final dur = (row['duration'] ?? '').toString();
          return YouTubeSearchResult(
            id: (row['id'] ?? '').toString(),
            title: (row['title'] ?? '').toString(),
            author: (row['author'] ?? '').toString(),
            duration: _parseDuration(dur),
          );
        })
        .where((r) => r.id.isNotEmpty)
        .toList();
  }

  static Duration? _parseDuration(String value) {
    final parts = value.trim().split(':').map(int.tryParse).toList();
    if (parts.length == 2 && parts[0] != null && parts[1] != null) {
      return Duration(minutes: parts[0]!, seconds: parts[1]!);
    }
    if (parts.length == 3 &&
        parts[0] != null &&
        parts[1] != null &&
        parts[2] != null) {
      return Duration(hours: parts[0]!, minutes: parts[1]!, seconds: parts[2]!);
    }
    final secs = int.tryParse(value.trim());
    return secs != null ? Duration(seconds: secs) : null;
  }
}

/// Thrown when no `yt-extract` binary can be found.
class YtExtractNotInstalledError implements Exception {
  const YtExtractNotInstalledError();
  @override
  String toString() =>
      '[YtExtractNotInstalledError] yt-extract binary not found';
}

/// Thrown when `yt-extract` fails to extract.
class YtExtractException implements Exception {
  const YtExtractException(this.message);
  final String message;
  @override
  String toString() => '[YtExtractException] $message';
}
