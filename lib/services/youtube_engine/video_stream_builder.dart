import 'package:spotube/services/video_player/playback_bundle.dart';

String containerFromName(String? name) {
  if (name == null || name.isEmpty) return 'unknown';
  final lower = name.toLowerCase();
  if (lower.contains('mp4') || lower == 'm4a' || lower == 'aac') return 'mp4';
  if (lower.contains('webm') || lower == 'weba' || lower == 'opus') {
    return 'webm';
  }
  if (lower == 'm3u8' || lower.contains('hls')) return 'm3u8';
  if (lower.contains('dash')) return 'mpd';
  return lower;
}

String containerFromMimeType(String? mimeType) {
  if (mimeType == null || mimeType.isEmpty) return 'unknown';
  final slash = mimeType.indexOf('/');
  if (slash < 0) return containerFromName(mimeType);
  return containerFromName(mimeType.substring(slash + 1).split(';').first);
}

PlaybackStream buildMuxedStream({
  required Uri url,
  required String videoId,
  String? container,
  String? videoCodec,
  String? audioCodec,
  int? bitrate,
  int? width,
  int? height,
  int? fps,
  int itag = 0,
  int? contentLength,
  String engine = 'unknown',
  Map<String, String> httpHeaders = const <String, String>{},
}) =>
    PlaybackStream(
      url: url,
      container: containerFromName(container),
      videoCodec: videoCodec,
      audioCodec: audioCodec,
      bitrate: bitrate,
      width: width,
      height: height,
      fps: fps,
      hasVideo: true,
      hasAudio: true,
      engine: engine,
      itag: itag,
      contentLength: contentLength,
      httpHeaders: httpHeaders,
    );

PlaybackStream buildVideoOnlyStream({
  required Uri url,
  required String videoId,
  String? container,
  String? videoCodec,
  int? bitrate,
  int? width,
  int? height,
  int? fps,
  int itag = 0,
  int? contentLength,
  String engine = 'unknown',
  Map<String, String> httpHeaders = const <String, String>{},
}) =>
    PlaybackStream(
      url: url,
      container: containerFromName(container),
      videoCodec: videoCodec,
      bitrate: bitrate,
      width: width,
      height: height,
      fps: fps,
      hasVideo: true,
      hasAudio: false,
      engine: engine,
      itag: itag,
      contentLength: contentLength,
      httpHeaders: httpHeaders,
    );

PlaybackStream buildAudioOnlyStream({
  required Uri url,
  required String videoId,
  String? container,
  String? audioCodec,
  int? bitrate,
  int itag = 0,
  int? contentLength,
  String engine = 'unknown',
  Map<String, String> httpHeaders = const <String, String>{},
}) =>
    PlaybackStream(
      url: url,
      container: containerFromName(container),
      audioCodec: audioCodec,
      bitrate: bitrate,
      hasVideo: false,
      hasAudio: true,
      engine: engine,
      itag: itag,
      contentLength: contentLength,
      httpHeaders: httpHeaders,
    );

int videoQualityForHeight(int? height) {
  if (height == null || height <= 0) return 0;
  return height;
}

String videoQualityLabel(PlaybackStream stream) {
  final h = stream.height;
  if (h == null || h <= 0) return 'unknown';
  return '${h}p';
}

PlaybackBundle playbackManifestFrom(
  PlaybackBundle bundle,
) =>
    bundle;
