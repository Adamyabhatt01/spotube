import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/services/kv_store/kv_store.dart';
import 'package:spotube/services/sourced_track/exceptions.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';
import 'package:spotube/services/youtube_engine/video_stream_builder.dart';
import 'package:spotube/utils/platform.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:yt_dlp_dart/yt_dlp_dart.dart';
// ignore: depend_on_referenced_packages
import 'package:http_parser/http_parser.dart';

class YtDlpEngine implements YouTubeEngine {
  StreamManifest _parseFormats(List formats, videoId) {
    final audioOnlyStreams = formats
        .where((f) => f["resolution"] == "audio only")
        .sorted((a, b) => a["quality"] > b["quality"] ? 1 : -1)
        .map((f) {
      final filesize = f["filesize"] ?? f["filesize_approx"];
      return AudioOnlyStreamInfo(
        VideoId(videoId),
        0,
        Uri.parse(f["url"]),
        StreamContainer.parse(
          f["container"]?.replaceAll("_dash", "").replaceAll("m4a", "mp4") ??
              (f["protocol"] == "m3u8_native" ? "m3u8" : "mp4"),
        ),
        filesize != null ? FileSize(filesize) : FileSize.unknown,
        Bitrate(
          (((f["abr"] ?? f["tbr"] ?? 0) * 1000) as num).toInt(),
        ),
        f["acodec"] ?? "aac",
        f["format_note"],
        [],
        MediaType.parse(
          "audio/${f["audio_ext"]}",
        ),
        null,
      );
    });

    return StreamManifest(audioOnlyStreams);
  }

  Video _parseInfo(Map<String, dynamic> info) {
    final publishDate = info["upload_date"] != null
        ? DateTime.fromMillisecondsSinceEpoch(
            int.parse(info["upload_date"]) * 1000,
          )
        : DateTime.now();
    return Video(
      VideoId(info["id"]),
      info["title"],
      info["channel"],
      ChannelId(info["channel_id"]),
      publishDate,
      info["upload_date"] as String? ?? DateTime.now().toString(),
      publishDate,
      info["description"] ?? "",
      Duration(seconds: (info["duration"] as num).toInt()),
      ThumbnailSet(info["id"]),
      info["tags"]?.cast<String>() ?? <String>[],
      Engagement(
        info["view_count"],
        info["like_count"],
        null,
      ),
      info["is_live"] ?? false,
    );
  }

  /// Whether the engine can be offered on this platform.
  ///
  /// yt-dlp is a CPython program, so it needs a Python runtime next to it.
  /// Desktop ships one. Android does not — there is no official yt-dlp
  /// build for it, and the app cannot bundle one (see
  /// `.ai/MEMORY.md`) — but an app *may* exec a binary it can reach, so the
  /// engine is offered there too and simply reports "not installed" when
  /// there is none. iOS forbids exec entirely, so it stays off.
  static bool get isAvailableForPlatform => kIsDesktop || kIsAndroid;

  static const String binaryName = 'yt-dlp';

  /// Install directories that a GUI-launched process is usually never told
  /// about. A desktop session hands out a PATH built for packaged programs,
  /// so the most common way of installing yt-dlp on Linux — `pip --user`,
  /// `uv tool install`, `pipx`, all of which land in `~/.local/bin` — leaves
  /// the app reporting the engine missing and every call through it failing,
  /// with the binary sitting right there.
  static List<String> commonInstallDirs(Map<String, String> environment) {
    if (kIsAndroid) return androidInstallDirs;

    final home = environment['HOME'] ?? environment['USERPROFILE'];
    if (kIsWindows) {
      final localAppData = environment['LOCALAPPDATA'];
      return [
        if (localAppData != null)
          p.join(localAppData, 'Microsoft', 'WinGet', 'Links'),
        if (home != null) p.join(home, 'scoop', 'shims'),
      ];
    }
    return [
      if (home != null) p.join(home, '.local', 'bin'),
      if (home != null) p.join(home, 'bin'),
      if (home != null) p.join(home, '.cargo', 'bin'),
      '/usr/local/bin',
      '/opt/homebrew/bin',
      '/opt/local/bin',
      '/snap/bin',
      '/usr/bin',
    ];
  }

  /// Directories an Android install can put a yt-dlp in.
  ///
  /// `/data/local/tmp` is the one location Android still executes from that
  /// a device owner (or `adb`) can write to: the shared volume is `noexec`
  /// and one app cannot read another's private data. A file pushed there
  /// also needs its execute bit set — `adb push` writes 0644 — which
  /// [isExecutable] checks for.
  static const List<String> androidInstallDirs = [
    '/data/local/tmp',
  ];

  /// The app's own directories, where a seeded yt-dlp can live.
  ///
  /// On Android the sandbox is the only place the app can exec from without
  /// help, and a debuggable build can be seeded into it with
  /// `adb shell run-as <package>`. Returns empty when the platform channel
  /// is unavailable (unit tests).
  static Future<List<String>> appOwnedDirs() async {
    if (!kIsAndroid) return const [];
    try {
      final support = await getApplicationSupportDirectory();
      return [
        p.join(support.path, 'bin'),
        support.path,
      ];
    } catch (_) {
      // No platform channel: nothing app-owned to offer.
      return const [];
    }
  }

  /// Whether the file at [path] carries an execute bit.
  ///
  /// POSIX exposes the mode, Windows does not — and there the extension is
  /// the whole answer.
  static Future<bool> isExecutable(String path) async {
    if (kIsWindows) return true;
    try {
      final stat = await FileStat.stat(path);
      // Any of user/group/other execute.
      return (stat.mode & 0x49) != 0;
    } catch (_) {
      return false;
    }
  }

  /// Absolute path to a usable yt-dlp, or null if there is none.
  ///
  /// [fallbackDirs] exists for tests; production callers want the default,
  /// which is [commonInstallDirs] for [environment].
  static Future<String?> resolveBinaryPath({
    Map<String, String>? environment,
    List<String>? fallbackDirs,
  }) async {
    final env = environment ?? Platform.environment;
    final binary = kIsWindows ? '$binaryName.exe' : binaryName;
    final extraDirs =
        fallbackDirs ?? [...commonInstallDirs(env), ...await appOwnedDirs()];
    final searchedDirs = <String>[
      ...?env['PATH']?.split(kIsWindows ? ';' : ':'),
      ...extraDirs,
    ];

    for (final dir in searchedDirs) {
      if (dir.isEmpty) continue;
      final file = File(p.join(dir, binary));
      if (await file.exists()) return file.path;
    }
    return null;
  }

  static Future<bool> isInstalled() async {
    if (!isAvailableForPlatform) return false;
    final resolved = await resolveBinaryPath();
    if (resolved == null) return false;
    return await _isUsableBinary(resolved);
  }

  /// Whether a usable yt-dlp binary is reachable right now: a stored custom
  /// path that still exists, or one found on PATH / the well-known install
  /// dirs. Unlike [isInstalled], this honors the custom path — and unlike
  /// the package's `binaryLocation` getter, it answers instead of throwing.
  /// Entry points below throw [YtDlpNotInstalledError] when this is false.
  /// [environment]/[fallbackDirs] exist for tests; production wants the
  /// default, matching [resolveBinaryPath].
  static Future<bool> isBinaryReady({
    Map<String, String>? environment,
    List<String>? fallbackDirs,
  }) async {
    final customPath =
        KVStoreService.getYoutubeEnginePath(YoutubeClientEngine.ytDlp);
    if (customPath != null && await File(customPath).exists()) {
      return await _isUsableBinary(customPath);
    }
    final resolved = await resolveBinaryPath(
      environment: environment,
      fallbackDirs: fallbackDirs,
    );
    if (resolved == null) return false;
    return await _isUsableBinary(resolved);
  }

  /// Whether a found binary can actually be run.
  ///
  /// Desktop: existence is enough — a broken one fails loudly at exec time,
  /// which is a clearer error than a silent "not installed".
  ///
  /// Android: the file also needs an execute bit. Everything that lands a
  /// binary on a device (`adb push`, a file manager copy) writes 0644, and
  /// exec'ing that fails with a permission error that reads like a broken
  /// engine rather than a file that was never made runnable.
  static Future<bool> _isUsableBinary(String path) async {
    if (!kIsAndroid) return true;
    return isExecutable(path);
  }

  /// Parses one `--flat-playlist` search row.
  ///
  /// Flat rows are a different shape from full video info: `channel_id`,
  /// `uploader_*`, `upload_date`, `like_count` and sometimes `duration` are
  /// all `null`, and the rows missing them are music uploads — which is where
  /// the correct video for a track usually is. Nothing here may require a
  /// field yt-dlp is allowed to omit, or one such row costs the whole page.
  static YouTubeSearchResult? parseSearchResult(dynamic entry) {
    if (entry is! Map) return null;
    final info = entry.cast<String, dynamic>();
    final id = info["id"] as String?;
    final title = info["title"] as String?;
    if (id == null || id.isEmpty || title == null || title.isEmpty) {
      return null;
    }

    final duration = info["duration"];
    return YouTubeSearchResult(
      id: id,
      title: title,
      author: (info["channel"] ?? info["uploader"]) as String? ?? "",
      duration: duration is num ? Duration(seconds: duration.toInt()) : null,
      description: info["description"] as String?,
      viewCount: (info["view_count"] as num?)?.toInt(),
      isLive: info["live_status"] == "is_live",
    );
  }

  @override
  Future<StreamManifest> getStreamManifest(String videoId) async {
    if (!await isBinaryReady()) throw YtDlpNotInstalledError();
    final formats = await withinEngineCallBudget(
      'yt_dlp.getStreamManifest',
      () async {
        final extracted = await YtDlp.instance.extractInfo(
          "https://www.youtube.com/watch?v=$videoId",
          formatSpecifiers: "%(formats)j",
          extraArgs: const [
            "--no-check-certificate",
            "--geo-bypass",
            "--quiet",
            "--ignore-errors"
          ],
        );
        return extracted as List;
      },
    );

    return _parseFormats(formats, videoId);
  }

  @override
  Future<PlaybackBundle> getPlaybackManifest(String videoId) async {
    if (!await isBinaryReady()) throw YtDlpNotInstalledError();
    final formats = await withinEngineCallBudget(
      'yt_dlp.getPlaybackManifest',
      () async {
        final extracted = await YtDlp.instance.extractInfo(
          "https://www.youtube.com/watch?v=$videoId",
          formatSpecifiers: "%(formats)j",
          extraArgs: const [
            "--no-check-certificate",
            "--geo-bypass",
            "--quiet",
            "--ignore-errors"
          ],
        );
        return extracted as List;
      },
    );

    const engineName = 'YtDlpEngine';
    final muxed = <PlaybackStream>[];
    final videoOnly = <PlaybackStream>[];
    final audioOnly = <PlaybackStream>[];

    for (final raw in formats) {
      if (raw is! Map) continue;
      final f = raw.cast<String, dynamic>();
      final url = f["url"];
      if (url is! String || url.isEmpty) continue;

      final vcodec = (f["vcodec"] as String?)?.toLowerCase();
      final acodec = (f["acodec"] as String?)?.toLowerCase();
      final hasVideo = vcodec != null && vcodec != "none" && vcodec != "";
      final hasAudio = acodec != null && acodec != "none" && acodec != "";
      if (!hasVideo && !hasAudio) continue;

      final width = (f["width"] as num?)?.toInt();
      final height = (f["height"] as num?)?.toInt();
      final bitrate = (((f["vbr"] as num?) ??
                  (f["tbr"] as num?) ??
                  (f["abr"] as num?) ??
                  0) *
              1000)
          .toInt();
      final container = containerFromName(
        (f["container"] as String?) ??
            (f["ext"] as String?) ??
            (f["protocol"] as String?),
      );
      final isStillCover = hasVideo &&
          width != null &&
          height != null &&
          width == height &&
          height <= 360;

      final stream = PlaybackStream(
        url: Uri.parse(url),
        container: container,
        videoCodec: hasVideo ? vcodec : null,
        audioCodec: hasAudio ? acodec : null,
        bitrate: bitrate,
        width: width,
        height: height,
        fps: (f["fps"] as num?)?.toInt(),
        hasVideo: hasVideo,
        hasAudio: hasAudio,
        isStillCover: isStillCover,
        engine: engineName,
        itag: int.tryParse(
                (f["format_id"]?.toString() ?? '0').split('.').first) ??
            0,
      );

      if (hasVideo && hasAudio) {
        muxed.add(stream);
      } else if (hasVideo) {
        videoOnly.add(stream);
      } else {
        audioOnly.add(stream);
      }
    }

    return PlaybackBundle(
      videoId: videoId,
      engine: engineName,
      muxed: muxed,
      videoOnly: videoOnly,
      audioOnly: audioOnly,
    );
  }

  @override
  Future<Video> getVideo(String videoId) async {
    if (!await isBinaryReady()) throw YtDlpNotInstalledError();
    final info = await withinEngineCallBudget(
      'yt_dlp.getVideo',
      () async {
        final extracted = await YtDlp.instance.extractInfo(
          "https://www.youtube.com/watch?v=$videoId",
          formatSpecifiers: "%()j",
          extraArgs: const [
            "--skip-download",
            "--no-check-certificate",
            "--geo-bypass",
            "--quiet",
            "--ignore-errors",
          ],
        );
        return extracted as Map<String, dynamic>;
      },
    );

    return _parseInfo(info);
  }

  @override
  Future<List<YouTubeSearchResult>> searchVideos(String query) async {
    if (!await isBinaryReady()) throw YtDlpNotInstalledError();
    final stdout = await withinEngineCallBudget(
      'yt_dlp.searchVideos',
      () => YtDlp.instance.extractInfoString(
        "ytsearch10:$query",
        formatSpecifiers: "%()j",
        extraArgs: const [
          "--skip-download",
          "--no-check-certificate",
          "--geo-bypass",
          "--quiet",
          "--ignore-errors",
          "--flat-playlist",
          "--no-playlist",
        ],
      ),
    );

    final json = jsonDecode(
      "[${stdout.split("\n").where((s) => s.trim().isNotEmpty).join(",")}]",
    ) as List;

    return json.map(parseSearchResult).nonNulls.toList();
  }
}
