import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http_parser/http_parser.dart';
import 'package:path_provider/path_provider.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/youtube_engine/bridge/api.dart' as bridge;
import 'package:spotube/services/youtube_engine/bridge/frb_generated.dart';
import 'package:spotube/services/youtube_engine/yt_extract_engine.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// In-process `yt-extract` engine.
///
/// The Rust `yt-extract` crate is linked into the app (flutter_rust_bridge +
/// Cargokit) instead of spawning a CLI. Same JSON contract and same
/// [YtExtractEngine.parseManifest], but no `YT_EXTRACT_BIN`, no `PATH`, no
/// subprocess — which is what makes it work on Android, iOS and every desktop.
/// Added to `videoManifestChain` ahead of the CLI fallback; if the native
/// library can't load, this engine simply throws and the chain moves on.
class YtExtractNativeEngine implements YouTubeEngine, VideoFootageSearch {
  YtExtractNativeEngine({String? cacheDir}) : _cacheDirOverride = cacheDir;

  final String? _cacheDirOverride;

  static const String engineName = 'YtExtractNativeEngine';

  /// Whether a native build can be linked on this platform at all.
  static bool get isSupported {
    if (kIsWeb) return false;
    // Hard kill switch for debugging / forcing the CLI or NewPipe path.
    if (!kIsWeb && Platform.environment['YT_EXTRACT_NATIVE'] == '0') {
      return false;
    }
    return true;
  }

  Future<String?> _cacheDir() async {
    final override = _cacheDirOverride;
    if (override != null && override.isNotEmpty) return override;
    try {
      return (await getApplicationSupportDirectory()).path;
    } on Object {
      return null;
    }
  }

  // --- native bridge -------------------------------------------------------

  static Future<void>? _bridgeInit;

  /// Loads the native library once per isolate. Safe to call repeatedly;
  /// a failed attempt is not cached so a later call can retry; failures are
  /// rethrown so the caller can skip this engine.
  static Future<void> ensureBridge() async {
    final existing = _bridgeInit;
    if (existing != null) {
      await existing;
      return;
    }
    try {
      final init = RustLib.init();
      _bridgeInit = init;
      await init;
    } on Object {
      _bridgeInit = null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _manifestJson(String videoId) async {
    await ensureBridge();
    final raw = await bridge.manifestJson(
      videoId: videoId,
      cacheDir: await _cacheDir(),
    );
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const YtExtractNativeException('unexpected manifest shape');
    }
    return decoded;
  }

  Future<List<dynamic>> _searchJson(String query) async {
    await ensureBridge();
    final raw = await bridge.searchJson(
      query: query,
      cacheDir: await _cacheDir(),
    );
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded;
  }

  /// Build/version info; no network. Throws if the native library is absent.
  static Future<String> engineInfo() async {
    await ensureBridge();
    return bridge.engineInfo();
  }

  // --- YouTubeEngine -------------------------------------------------------

  @override
  Future<PlaybackBundle> getPlaybackManifest(String videoId) async {
    final json = await _manifestJson(videoId);
    return YtExtractEngine.parseManifest(json, videoId: videoId, engine: engineName);
  }

  @override
  Future<StreamManifest> getStreamManifest(String videoId) async {
    final bundle = await getPlaybackManifest(videoId);
    final rows = <PlaybackStream>[
      ...bundle.audioOnly,
      ...bundle.muxed.where((m) => m.hasAudio),
    ];
    final audio = rows
        .map((s) => AudioOnlyStreamInfo(
              VideoId(videoId),
              s.itag,
              s.url,
              StreamContainer.parse(s.container),
              FileSize.unknown,
              Bitrate(s.bitrate ?? 0),
              s.audioCodec ?? '',
              'medium',
              const [],
              MediaType.parse('audio/${s.container}'),
              null,
            ))
        .toList();
    return StreamManifest(audio);
  }

  @override
  Future<Video> getVideo(String videoId) async {
    final json = await _manifestJson(videoId);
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
  Future<List<YouTubeSearchResult>> searchVideos(String query) => _search(query);

  @override
  Future<List<YouTubeSearchResult>> searchVideoFootage(String query) =>
      _search(query);

  Future<List<YouTubeSearchResult>> _search(String query) async {
    try {
      final decoded = await _searchJson(query);
      return decoded.whereType<Map<String, dynamic>>().map((row) {
        final dur = (row['duration'] ?? '').toString();
        return YouTubeSearchResult(
          id: (row['id'] ?? '').toString(),
          title: (row['title'] ?? '').toString(),
          author: (row['author'] ?? '').toString(),
          duration: _parseDuration(dur),
        );
      }).where((r) => r.id.isNotEmpty).toList();
    } on Object {
      return const [];
    }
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
      return Duration(
          hours: parts[0]!, minutes: parts[1]!, seconds: parts[2]!);
    }
    final secs = int.tryParse(value.trim());
    return secs != null ? Duration(seconds: secs) : null;
  }
}

/// The native bridge answered with an unusable payload.
class YtExtractNativeException implements Exception {
  const YtExtractNativeException(this.message);

  final String message;

  @override
  String toString() => '[YtExtractNativeException] $message';
}
