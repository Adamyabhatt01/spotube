// `defaultSelection` must not sacrifice picture quality for a muxed row.
//
// Previously any muxed stream was preferred over a higher-resolution
// video-only row, so a 360p muxed itag-18 beat a 1080p video-only stream when
// both were available. In `separate` mode the picture is what matters (music
// provides the audio), so the best non-still-cover picture wins; in
// `sameSource`, embedded/paired audio safety keeps muxed first.

import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';

PlaybackStream _video({
  required int itag,
  required int height,
  bool muxed = false,
  int bitrate = 1000000,
}) =>
    PlaybackStream(
      url: Uri.parse('https://example.test/$itag'),
      container: 'mp4',
      videoCodec: 'avc1',
      audioCodec: muxed ? 'mp4a.40.2' : null,
      bitrate: bitrate,
      width: height * 16 ~/ 9,
      height: height,
      hasVideo: true,
      hasAudio: muxed,
      engine: 'test',
      itag: itag,
    );

PlaybackStream _audio() => PlaybackStream(
      url: Uri.parse('https://example.test/a'),
      container: 'mp4',
      audioCodec: 'mp4a.40.2',
      bitrate: 128000,
      hasVideo: false,
      hasAudio: true,
      engine: 'test',
    );

void main() {
  test('a better video-only row beats a lower muxed row when separate', () {
    final muxed360 =
        _video(itag: 18, height: 360, muxed: true, bitrate: 500000);
    final videoOnly1080 = _video(itag: 137, height: 1080, bitrate: 4000000);

    final selection = defaultSelection(PlaybackBundle(
      videoId: 'v',
      engine: 'test',
      muxed: [muxed360],
      videoOnly: [videoOnly1080],
      audioOnly: [_audio()],
    ));

    expect(selection?.video, same(videoOnly1080));
  });

  test('muxed stays preferred at equal or better quality', () {
    final muxed1080 = _video(itag: 22, height: 1080, muxed: true);
    final videoOnly720 = _video(itag: 136, height: 720);

    final selection = defaultSelection(PlaybackBundle(
      videoId: 'v',
      engine: 'test',
      muxed: [muxed1080],
      videoOnly: [videoOnly720],
    ));

    expect(selection?.video, same(muxed1080));
    expect(selection?.audio, isNull);
  });

  test('sameSource keeps muxed preference', () {
    final muxed360 =
        _video(itag: 18, height: 360, muxed: true, bitrate: 500000);
    final videoOnly1080 = _video(itag: 137, height: 1080, bitrate: 4000000);

    final selection = defaultSelection(
      PlaybackBundle(
        videoId: 'v',
        engine: 'test',
        muxed: [muxed360],
        videoOnly: [videoOnly1080],
        audioOnly: [_audio()],
      ),
      sameSource: true,
    );

    expect(selection?.video, same(muxed360));
  });

  test('still-cover rows are never picked over real footage', () {
    final cover =
        _video(itag: 18, height: 360, muxed: true).copyWith(isStillCover: true);
    final real = _video(itag: 137, height: 720);

    final selection = defaultSelection(PlaybackBundle(
      videoId: 'v',
      engine: 'test',
      muxed: [cover],
      videoOnly: [real],
    ));

    expect(selection?.video, same(real));
  });

  test('maxHeight caps the picture and keeps the best audio', () {
    final video1080 = _video(itag: 137, height: 1080);
    final video720 = _video(itag: 136, height: 720);
    final audio = _audio();

    final selection = defaultSelection(
      PlaybackBundle(
        videoId: 'v',
        engine: 'test',
        videoOnly: [video1080, video720],
        audioOnly: [audio],
      ),
      maxHeight: 720,
    );

    expect(selection?.video, same(video720));
    expect(selection?.audio, same(audio));
  });

  test('maxHeight falls back to the lowest row when every row is above', () {
    final video1080 = _video(itag: 137, height: 1080);
    final video720 = _video(itag: 136, height: 720);

    final selection = defaultSelection(
      PlaybackBundle(
        videoId: 'v',
        engine: 'test',
        videoOnly: [video1080, video720],
      ),
      maxHeight: 480,
    );

    expect(selection?.video, same(video720));
  });

  test('maxHeight keeps sameSource on a muxed row within the cap', () {
    final muxed1080 = _video(itag: 22, height: 1080, muxed: true);
    final muxed360 = _video(itag: 18, height: 360, muxed: true);

    final selection = defaultSelection(
      PlaybackBundle(
        videoId: 'v',
        engine: 'test',
        muxed: [muxed1080, muxed360],
      ),
      sameSource: true,
      maxHeight: 720,
    );

    expect(selection?.video, same(muxed360));
  });

  test('alternateVideoRows respects the requested quality cap', () {
    final video1080 = _video(itag: 137, height: 1080);
    final video720 = _video(itag: 136, height: 720);
    final video360 = _video(itag: 134, height: 360);

    final alternates = PlaybackBundle(
      videoId: 'v',
      engine: 'test',
      videoOnly: [video1080, video720, video360],
    ).alternateVideoRows(video1080, maxHeight: 720);

    expect(alternates, isNotEmpty);
    expect(
      alternates.every((row) => (row.height ?? 0) <= 720),
      isTrue,
    );
  });
}
