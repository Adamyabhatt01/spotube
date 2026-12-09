import 'dart:ui';

/// One playable stream row from a real upstream extractor.
///
/// No synthetic rows. `hasAudio`/`hasVideo` describe what mpv can mount;
/// still-cover/official-audio rows are never labelled video by themselves.
class PlaybackStream {
  final Uri url;
  final String container;
  final String? videoCodec;
  final String? audioCodec;
  final int? bitrate;
  final int? width;
  final int? height;
  final int? fps;
  final bool hasVideo;
  final bool hasAudio;
  final bool isStillCover;
  final String engine;
  final int itag;
  final int? contentLength;
  final Map<String, String> httpHeaders;

  const PlaybackStream({
    required this.url,
    required this.container,
    required this.hasVideo,
    required this.hasAudio,
    required this.engine,
    this.videoCodec,
    this.audioCodec,
    this.bitrate,
    this.width,
    this.height,
    this.fps,
    this.isStillCover = false,
    this.itag = 0,
    this.contentLength,
    this.httpHeaders = const <String, String>{},
  });

  Size? get resolution => (width != null && height != null)
      ? Size(width!.toDouble(), height!.toDouble())
      : null;

  /// Signed CDN URLs carry their expiry as an `expire` epoch-seconds query
  /// parameter. Null when the URL has none (local/proxied/test rows).
  DateTime? get expiresAt {
    final raw = url.queryParameters['expire'];
    if (raw == null) return null;
    final seconds = int.tryParse(raw);
    if (seconds == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  }

  bool get isExpired {
    final expiry = expiresAt;
    return expiry != null && expiry.isBefore(DateTime.now().toUtc());
  }

  PlaybackStream copyWith({
    Uri? url,
    bool? hasAudio,
    bool? hasVideo,
    bool? isStillCover,
    Map<String, String>? httpHeaders,
  }) =>
      PlaybackStream(
        url: url ?? this.url,
        container: container,
        videoCodec: videoCodec,
        audioCodec: audioCodec,
        bitrate: bitrate,
        width: width,
        height: height,
        fps: fps,
        hasVideo: hasVideo ?? this.hasVideo,
        hasAudio: hasAudio ?? this.hasAudio,
        isStillCover: isStillCover ?? this.isStillCover,
        engine: engine,
        itag: itag,
        contentLength: contentLength,
        httpHeaders: httpHeaders ?? this.httpHeaders,
      );
}

/// Muxed + video-only + audio-only rows for one YouTube id.
///
/// `getStreamManifest` remains the audio-only projection; `getPlaybackManifest`
/// returns this. Empty lists mean no honest video; nothing is invented.
class PlaybackBundle {
  final String videoId;
  final String engine;
  final List<PlaybackStream> muxed;
  final List<PlaybackStream> videoOnly;
  final List<PlaybackStream> audioOnly;

  const PlaybackBundle({
    required this.videoId,
    required this.engine,
    this.muxed = const <PlaybackStream>[],
    this.videoOnly = const <PlaybackStream>[],
    this.audioOnly = const <PlaybackStream>[],
  });

  bool get hasVideo => muxed.isNotEmpty || videoOnly.isNotEmpty;

  bool get hasAudio => audioOnly.isNotEmpty || muxed.isNotEmpty;

  /// True when any picture row's signed URL is past its expiry. A bundle is
  /// refetched rather than mounted with a dead URL.
  bool get isExpired => videoRows.any((row) => row.isExpired);

  List<PlaybackStream> get videoRows =>
      <PlaybackStream>[...muxed, ...videoOnly];

  List<PlaybackStream> get audioRows =>
      <PlaybackStream>[...audioOnly, ...muxed];

  /// Another row of the *same* upload on a different host/engine/URL.
  /// Never a different song. [maxHeight] keeps recovery inside the quality
  /// the user picked; when that cap leaves no alternate, the caller falls
  /// back to refreshing the same row.
  List<PlaybackStream> alternateVideoRows(
    PlaybackStream current, {
    int? maxHeight,
  }) {
    final rows = videoRows.where((row) {
      if (identical(row, current)) return false;
      if (row.url == current.url) return false;
      return !row.isStillCover;
    }).toList();
    return _videoRowsAtOrBelow(rows, maxHeight);
  }

  List<PlaybackStream> alternateAudioRows(PlaybackStream current) {
    final rows = audioRows;
    return rows.where((row) {
      if (identical(row, current)) return false;
      if (row.url == current.url) return false;
      return true;
    }).toList();
  }

  static const empty = PlaybackBundle(videoId: '', engine: '');
}

/// Which video row + optional external audio row to mount.
///
/// Mixing engines is allowed: [video] from one, [audio] from another; session
/// gives each tokenized loopback URL. `sameSource` mounts same upload audio.
class VideoPlaybackSelection {
  final PlaybackStream video;
  final PlaybackStream? audio;
  final bool sameSource;
  final bool explicit;
  final bool isStillCover;

  const VideoPlaybackSelection({
    required this.video,
    this.audio,
    this.sameSource = false,
    this.explicit = false,
    this.isStillCover = false,
  });

  bool get hasAudio => video.hasAudio || audio != null;

  VideoPlaybackSelection copyWith({
    PlaybackStream? video,
    PlaybackStream? audio,
    bool? sameSource,
    bool? explicit,
    bool? isStillCover,
  }) =>
      VideoPlaybackSelection(
        video: video ?? this.video,
        audio: audio ?? this.audio,
        sameSource: sameSource ?? this.sameSource,
        explicit: explicit ?? this.explicit,
        isStillCover: isStillCover ?? this.isStillCover,
      );
}

List<PlaybackStream> videoCandidates(PlaybackBundle bundle) =>
    bundle.videoRows.where((row) => !row.isStillCover).toList();

List<PlaybackStream> audioCandidates(PlaybackBundle bundle) =>
    bundle.audioRows.where((row) => row.hasAudio).toList();

VideoPlaybackSelection? defaultSelection(
  PlaybackBundle bundle, {
  bool sameSource = false,
  int? maxHeight,
}) {
  final videos = videoCandidates(bundle);
  if (videos.isEmpty) return null;

  // [maxHeight] caps the picture, not the audio. Rows above the cap are
  // skipped; if every row is above it, the lowest available row wins instead
  // of leaving the video unplayable.
  final allowed = _videoRowsAtOrBelow(videos, maxHeight);

  // Prefer muxed first; then highest video-only. Same-source prefers same engine.
  PlaybackStream? pickVideo(List<PlaybackStream> rows) {
    if (rows.isEmpty) return null;
    rows.sort((a, b) {
      final ah = a.height ?? 0;
      final bh = b.height ?? 0;
      final hc = bh.compareTo(ah);
      if (hc != 0) return hc;
      return (b.bitrate ?? 0).compareTo(a.bitrate ?? 0);
    });
    return rows.first;
  }

  final muxed = pickVideo(
    bundle.muxed.where((r) => !r.isStillCover && allowed.contains(r)).toList(),
  );
  final videoOnly = pickVideo(
    bundle.videoOnly
        .where((r) => !r.isStillCover && allowed.contains(r))
        .toList(),
  );

  // Best picture wins; muxed breaks ties so embedded audio isn't dropped for
  // nothing. `sameSource` needs a muxed row or a paired audio row for sound,
  // so there embedded-audio safety wins over a marginally better video-only.
  final preferVideoOnly = !sameSource &&
      videoOnly != null &&
      pictureScore(videoOnly) > (muxed == null ? -1 : pictureScore(muxed));
  final video = preferVideoOnly ? videoOnly : (muxed ?? videoOnly);
  if (video == null) return null;

  if (muxed != null && !preferVideoOnly) {
    return VideoPlaybackSelection(video: muxed, sameSource: sameSource);
  }

  final audios = audioCandidates(bundle);
  audios.sort((a, b) => (b.bitrate ?? 0).compareTo(a.bitrate ?? 0));
  PlaybackStream? audio;
  if (sameSource) {
    audio = audios
        .where((a) => a.engine == video.engine)
        .followedBy(audios)
        .firstOrNull;
  } else {
    audio = audios.firstOrNull;
  }

  return VideoPlaybackSelection(
    video: video,
    audio: audio,
    sameSource: sameSource,
  );
}

/// Rows at or below [maxHeight]. `null` or `<= 0` means no cap. When the cap
/// excludes every row, the lowest available row is returned so a quality
/// request can never make the video unplayable.
List<PlaybackStream> _videoRowsAtOrBelow(
  List<PlaybackStream> rows,
  int? maxHeight,
) {
  if (maxHeight == null || maxHeight <= 0) return rows;

  final capped = rows
      .where((row) => row.height == null || row.height! <= maxHeight)
      .toList();
  if (capped.isNotEmpty) return capped;

  final sorted = [...rows]..sort((a, b) {
      final ah = a.height ?? 0;
      final bh = b.height ?? 0;
      final hc = ah.compareTo(bh);
      if (hc != 0) return hc;
      return (a.bitrate ?? 0).compareTo(b.bitrate ?? 0);
    });
  return <PlaybackStream>[sorted.first];
}

/// Resolution first, bitrate as tie-break; unknown dimensions sort low.
int pictureScore(PlaybackStream s) =>
    (s.height ?? 0) * 100000 + (s.width ?? 0) + (s.bitrate ?? 0);

VideoPlaybackSelection? explicitSelection(
  PlaybackBundle bundle,
  PlaybackStream video, {
  PlaybackStream? audio,
  bool sameSource = false,
}) {
  return VideoPlaybackSelection(
    video: video,
    audio: audio,
    sameSource: sameSource,
    explicit: true,
  );
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
