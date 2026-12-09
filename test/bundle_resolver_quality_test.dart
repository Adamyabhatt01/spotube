// `PlaybackBundleResolver` must not stop at the first engine that merely has
// a picture; prefer the best-quality, non-still-cover source across engines.
//
// Regression for "official video but bad quality": a low-resolution muxed
// row from the selected engine used to win immediately, so a higher-quality
// video-only source from a fallback (e.g. yt-dlp) was never consulted.

import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/video_player/playback_bundle_resolver.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

PlaybackStream _video({
  required int height,
  required bool muxed,
  bool stillCover = false,
  int bitrate = 1000000,
}) =>
    PlaybackStream(
      url: Uri.parse('https://example.test/$height${muxed ? 'm' : 'o'}'),
      container: 'mp4',
      videoCodec: 'avc1',
      audioCodec: muxed ? 'mp4a.40.2' : null,
      bitrate: bitrate,
      width: height * 16 ~/ 9,
      height: height,
      hasVideo: true,
      hasAudio: muxed,
      isStillCover: stillCover,
      engine: 'test',
    );

PlaybackBundle _bundle(String engine, List<PlaybackStream> rows,
        {bool muxed = true}) =>
    PlaybackBundle(
      videoId: 'v',
      engine: engine,
      muxed: muxed ? rows : const [],
      videoOnly: muxed ? const [] : rows,
    );

class _QEngine implements YouTubeEngine {
  _QEngine(this.bundle);

  final PlaybackBundle bundle;
  int calls = 0;

  @override
  Future<PlaybackBundle> getPlaybackManifest(String videoId) async {
    calls++;
    return bundle;
  }

  @override
  Future<StreamManifest> getStreamManifest(String videoId) =>
      throw UnimplementedError();

  @override
  Future<Video> getVideo(String videoId) => throw UnimplementedError();

  @override
  Future<List<YouTubeSearchResult>> searchVideos(String query) =>
      throw UnimplementedError();
}

void main() {
  test('a better picture from a later engine wins over a first low-res answer',
      () async {
    final low = _QEngine(_bundle('a', [_video(height: 360, muxed: true)]));
    final high = _QEngine(
        _bundle('b', [_video(height: 1080, muxed: false)], muxed: false));

    final resolver = PlaybackBundleResolver();
    final bundle = await resolver.resolve(
      videoId: 'v',
      primary: low,
      chain: [low, high],
    );

    expect(defaultSelection(bundle)?.video.height, 1080);
    expect(low.calls, 1);
    expect(high.calls, 1, reason: 'asked only because first was low quality');
  });

  test('a first answer that is already high quality stops early', () async {
    final good = _QEngine(_bundle('a', [_video(height: 1080, muxed: true)]));
    final later = _QEngine(
        _bundle('b', [_video(height: 2160, muxed: false)], muxed: false));

    final resolver = PlaybackBundleResolver();
    final bundle = await resolver.resolve(
      videoId: 'v',
      primary: good,
      chain: [good, later],
    );

    expect(defaultSelection(bundle)?.video.height, 1080);
    expect(later.calls, 0, reason: 'nothing can meaningfully beat 1080p');
  });

  test('a still-cover-only engine does not count as a picture', () async {
    final cover = _QEngine(_bundle('a', [
      _video(height: 360, muxed: true, stillCover: true),
    ]));
    final real = _QEngine(_bundle('b', [_video(height: 720, muxed: true)]));

    final resolver = PlaybackBundleResolver();
    final bundle = await resolver.resolve(
      videoId: 'v',
      primary: cover,
      chain: [cover, real],
    );

    expect(defaultSelection(bundle)?.video.height, 720);
  });
}
