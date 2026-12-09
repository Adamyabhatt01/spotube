// `YtExtractEngine`: map `yt-extract manifest` JSON to a PlaybackBundle and
// expose full adaptive quality (muxed + video-only + audio-only).

import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/youtube_engine/yt_extract_engine.dart';

void main() {
  test('parseManifest builds muxed + video-only + audio-only', () {
    final json = <String, dynamic>{
      'videoId': 'kffacxfA7G4',
      'title': 'Justin Bieber - Baby ft. Ludacris',
      'isLive': false,
      'streams': [
        {
          'itag': 140,
          'mime': 'audio/mp4; codecs="mp4a.40.2"',
          'bitrate': 128000,
          'url': 'https://gv/audio140',
        },
        {
          'itag': 251,
          'mime': 'audio/webm; codecs="opus"',
          'bitrate': 130000,
          'url': 'https://gv/audio251',
        },
      ],
      'videoStreams': [
        {
          'itag': 18,
          'mime': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
          'bitrate': 500000,
          'width': 640,
          'height': 360,
          'fps': 24,
          'videoCodec': 'avc1.42001E',
          'audioCodec': 'mp4a.40.2',
          'hasVideo': true,
          'hasAudio': true,
          'muxed': true,
          'isStillCover': false,
          'url': 'https://gv/18',
        },
        {
          'itag': 137,
          'mime': 'video/mp4; codecs="avc1.640028"',
          'bitrate': 4000000,
          'width': 1920,
          'height': 1080,
          'fps': 30,
          'videoCodec': 'avc1.640028',
          'audioCodec': null,
          'hasVideo': true,
          'hasAudio': false,
          'muxed': false,
          'isStillCover': false,
          'url': 'https://gv/137',
        },
        {
          'itag': 134,
          'mime': 'video/mp4',
          'bitrate': 100000,
          'width': 360,
          'height': 360,
          'hasVideo': true,
          'hasAudio': false,
          'muxed': false,
          'isStillCover': true,
          'url': 'https://gv/134',
        },
      ],
    };

    final bundle = YtExtractEngine.parseManifest(json, videoId: 'kffacxfA7G4');

    expect(bundle.engine, 'YtExtractEngine');
    expect(bundle.muxed, hasLength(1));
    expect(bundle.muxed.single.itag, 18);
    expect(bundle.videoOnly.map((v) => v.itag), containsAll([137, 134]));
    expect(bundle.videoOnly.firstWhere((v) => v.itag == 137).height, 1080);
    expect(
        bundle.videoOnly.firstWhere((v) => v.itag == 134).isStillCover, isTrue);
    expect(bundle.audioOnly.map((a) => a.itag), containsAll([140, 251]));
    expect(bundle.hasVideo, isTrue);
  });

  test('empty / malformed rows are skipped, not fatal', () {
    final bundle = YtExtractEngine.parseManifest(
      <String, dynamic>{
        'videoStreams': [
          {'itag': 1, 'url': 'not a url at all ::'},
          'not a map',
          null,
          {
            'itag': 137,
            'mime': 'video/mp4',
            'url': 'https://gv/137',
            'hasAudio': false,
            'muxed': false
          },
        ],
        'streams': const [],
      },
      videoId: 'v',
    );
    expect(bundle.videoOnly, hasLength(1));
    expect(bundle.videoOnly.single.itag, 137);
  });

  test('no video streams => no picture, no invented rows', () {
    final bundle = YtExtractEngine.parseManifest(
      <String, dynamic>{'videoStreams': const [], 'streams': const []},
      videoId: 'v',
    );
    expect(bundle.hasVideo, isFalse);
    expect(bundle.videoRows, isEmpty);
  });

  test('contentLength reaches the playback row', () {
    final bundle = YtExtractEngine.parseManifest(
      <String, dynamic>{
        'streams': [
          {
            'itag': 251,
            'mime': 'audio/webm; codecs="opus"',
            'bitrate': 130000,
            'contentLength': '4567',
            'url': 'https://gv/audio251',
          },
        ],
        'videoStreams': const [],
      },
      videoId: 'v',
    );
    expect(bundle.audioOnly.single.contentLength, 4567);
  });

  group('audioManifestFromBundle', () {
    PlaybackStream audio(int itag, int bitrate, Uri url) => PlaybackStream(
          url: url,
          container: 'webm',
          hasVideo: false,
          hasAudio: true,
          engine: 'YtExtractEngine',
          itag: itag,
          bitrate: bitrate,
        );

    PlaybackStream muxed(int itag, int bitrate, Uri url) => PlaybackStream(
          url: url,
          container: 'mp4',
          hasVideo: true,
          hasAudio: true,
          engine: 'YtExtractEngine',
          itag: itag,
          bitrate: bitrate,
        );

    test('prefers audio-only rows over muxed', () {
      final manifest = YtExtractEngine.audioManifestFromBundle(
        PlaybackBundle(
          videoId: 'dQw4w9WgXcQ',
          engine: 'YtExtractEngine',
          audioOnly: [audio(251, 130000, Uri.parse('https://gv/a'))],
          muxed: [muxed(18, 999000, Uri.parse('https://gv/m'))],
        ),
        'dQw4w9WgXcQ',
      );

      expect(manifest.audioOnly, hasLength(1));
      expect(manifest.audioOnly.single.tag, 251);
      expect(manifest.audioOnly.single.url.toString(), 'https://gv/a');
    });

    test('falls back to muxed audio when no audio-only row exists', () {
      final manifest = YtExtractEngine.audioManifestFromBundle(
        PlaybackBundle(
          videoId: 'dQw4w9WgXcQ',
          engine: 'YtExtractEngine',
          muxed: [muxed(18, 500000, Uri.parse('https://gv/m'))],
        ),
        'dQw4w9WgXcQ',
      );

      expect(manifest.audioOnly, hasLength(1));
      expect(manifest.audioOnly.single.tag, 18);
    });

    test('sorts rows by bitrate, best first', () {
      final manifest = YtExtractEngine.audioManifestFromBundle(
        PlaybackBundle(
          videoId: 'dQw4w9WgXcQ',
          engine: 'YtExtractEngine',
          audioOnly: [
            audio(140, 128000, Uri.parse('https://gv/128')),
            audio(251, 160000, Uri.parse('https://gv/160')),
          ],
        ),
        'dQw4w9WgXcQ',
      );

      expect(manifest.audioOnly.map((s) => s.tag), [251, 140]);
    });
  });
}
