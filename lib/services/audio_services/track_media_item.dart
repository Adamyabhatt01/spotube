import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:spotube/models/metadata/metadata.dart';

/// `SpotubeTrackObject` → `audio_service` `MediaItem`.
///
/// One mapper for every surface that needs it: the now-playing item, the
/// session queue and the car browse tree. Keeping it in one place means a
/// car sees exactly the same title/artist/album/art as the notification.
///
/// Art rules, because Android reads the notification art in-process but the
/// *browse* icons are resolved by the media client (Android Auto) in another
/// process:
///
/// - a real `http(s)` URL is always fine;
/// - [allowLocalFile] admits an existing on-disk file (`Uri.file`), which the
///   app can decode itself but a car cannot read from app-private storage;
/// - anything else — the bundled asset placeholder (`assets/images/…`, not a
///   real path at runtime), a missing file, a web URL on a web build — is
///   `null`, i.e. *no art*, rather than a `file://` URI that silently fails.
///
/// Without a placeholder `MediaItem`, Android Auto falls back to the app
/// icon instead of a broken image.
MediaItem trackToMediaItem(
  SpotubeTrackObject track, {
  String? id,
  bool playable = true,
  bool allowLocalFile = true,
}) {
  return MediaItem(
    id: id ?? track.id,
    album: track.album.name,
    title: track.name,
    artist: track.artists.asString(),
    duration: Duration(milliseconds: track.durationMs),
    artUri: trackArtUri(track, allowLocalFile: allowLocalFile),
    playable: playable,
  );
}

/// Best-readable art URI for [track], or `null`.
Uri? trackArtUri(
  SpotubeTrackObject track, {
  bool allowLocalFile = true,
}) {
  return _artUri(
    track.album.images,
    ImagePlaceholder.albumArt,
    allowLocalFile: allowLocalFile,
  );
}

Uri? _artUri(
  List<SpotubeImageObject>? images,
  ImagePlaceholder placeholder, {
  required bool allowLocalFile,
}) {
  if (images == null || images.isEmpty) return null;
  final url = images.from200PxTo300PxOrSmallestImage(placeholder);
  return _safeArtUri(url, allowLocalFile: allowLocalFile);
}

Uri? _safeArtUri(String url, {required bool allowLocalFile}) {
  if (url.startsWith('http://') || url.startsWith('https://')) {
    return Uri.parse(url);
  }
  if (!allowLocalFile || kIsWeb) return null;
  // `Uri.file` on a relative asset path (`assets/images/…`) or a missing
  // file produces a URI nothing can open; drop it instead.
  try {
    // Absolute only: a bundled `assets/…` path is inside the app package,
    // not a readable file, even when it happens to resolve against CWD.
    final file = File(url);
    if (file.isAbsolute && file.existsSync()) return Uri.file(url);
  } catch (_) {
    // Not a filesystem path (content://, malformed, unreadable).
  }
  return null;
}
