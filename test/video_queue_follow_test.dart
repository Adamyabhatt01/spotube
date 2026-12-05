import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/pages/player/video.dart';

void main() {
  group('followedVideoId', () {
    test('manual videos stay pinned on automatic changes', () {
      expect(
        followedVideoId(
          currentVideoId: 'bLTVqTJ1hUQ',
          activeTrackId: 'abc',
        ),
        isNull,
      );
    });

    test('an explicit queue pick switches a manual video', () {
      expect(
        followedVideoId(
          currentVideoId: 'bLTVqTJ1hUQ',
          activeTrackId: 'abc',
          force: true,
        ),
        'track-abc',
      );
    });

    test('track pages follow a different active track', () {
      expect(
        followedVideoId(
          currentVideoId: 'track-a',
          activeTrackId: 'b',
        ),
        'track-b',
      );
    });

    test('the same active track is a no-op', () {
      expect(
        followedVideoId(
          currentVideoId: 'track-a',
          activeTrackId: 'a',
        ),
        isNull,
      );
    });

    test('a missing active track is a no-op', () {
      expect(
        followedVideoId(
          currentVideoId: 'track-a',
          activeTrackId: null,
        ),
        isNull,
      );
      expect(
        followedVideoId(
          currentVideoId: 'track-a',
          activeTrackId: '',
        ),
        isNull,
      );
    });
  });
}
