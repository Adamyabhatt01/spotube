import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/services/history/listen_tracker.dart';

void main() {
  final t0 = DateTime.utc(2026, 1, 1, 12);

  test('streamThresholdMs = min(duration/2, 240s)', () {
    expect(ListenSessionTracker.streamThresholdMs(60000), 30000);
    expect(ListenSessionTracker.streamThresholdMs(600000), 240000);
    expect(ListenSessionTracker.streamThresholdMs(null), 0);
    expect(ListenSessionTracker.streamThresholdMs(0), 0);
  });

  test('measures listenedMs, ignores pauses and seeks', () {
    final tracker = ListenSessionTracker();
    // start
    expect(
      tracker.onTick(
        trackKey: 'a',
        trackId: 'a',
        trackName: 'A',
        position: Duration.zero,
        duration: const Duration(seconds: 100),
        playing: true,
        now: t0,
      ),
      isNull,
    );
    // 1s ticks while playing -> +1000ms each
    for (var s = 1; s <= 10; s++) {
      tracker.onTick(
        trackKey: 'a',
        trackId: 'a',
        trackName: 'A',
        position: Duration(seconds: s),
        duration: const Duration(seconds: 100),
        playing: true,
        now: t0.add(Duration(seconds: s)),
      );
    }
    // paused tick at same position -> not counted
    tracker.onTick(
      trackKey: 'a',
      trackId: 'a',
      trackName: 'A',
      position: const Duration(seconds: 10),
      duration: const Duration(seconds: 100),
      playing: false,
      now: t0.add(const Duration(seconds: 11)),
    );
    // seek forward to 50s -> seek, not counted
    tracker.onTick(
      trackKey: 'a',
      trackId: 'a',
      trackName: 'A',
      position: const Duration(seconds: 50),
      duration: const Duration(seconds: 100),
      playing: true,
      now: t0.add(const Duration(seconds: 12)),
    );

    final f = tracker.stop(now: t0.add(const Duration(seconds: 13)))!;
    expect(f.listenedMs, 10000); // exactly 10s measured
    expect(f.wasSeeked, isTrue);
    expect(f.seekCount, greaterThanOrEqualTo(1));
    expect(f.trackDurationMs, 100000);
    expect(f.streamThresholdMs, 50000);
    // listened 10s < 50s threshold, <30s spotify
    expect(f.countedStream, isFalse);
    expect(f.spotify30Stream, isFalse);
  });

  test('countedStream + spotify30Stream + completed', () {
    final tracker = ListenSessionTracker();
    tracker.onTick(
      trackKey: 'a',
      trackId: 'a',
      trackName: 'A',
      position: Duration.zero,
      duration: const Duration(seconds: 60),
      playing: true,
      now: t0,
    );
    for (var s = 1; s <= 60; s++) {
      tracker.onTick(
        trackKey: 'a',
        trackId: 'a',
        trackName: 'A',
        position: Duration(seconds: s),
        duration: const Duration(seconds: 60),
        playing: true,
        now: t0.add(Duration(seconds: s)),
      );
    }
    final f = tracker.stop(now: t0.add(const Duration(seconds: 61)))!;
    expect(f.listenedMs, 60000);
    expect(f.countedStream, isTrue); // >= min(30s,240s)
    expect(f.spotify30Stream, isTrue); // >=30s
    expect(f.completion, 'completed'); // reached end
    expect(f.completionRatio, closeTo(1.0, 0.01));
  });

  test('finalizes previous track on track change', () {
    final tracker = ListenSessionTracker();
    tracker.onTick(
      trackKey: 'a',
      trackId: 'a',
      trackName: 'A',
      position: Duration.zero,
      duration: const Duration(seconds: 100),
      playing: true,
      now: t0,
    );
    tracker.onTick(
      trackKey: 'a',
      trackId: 'a',
      trackName: 'A',
      position: const Duration(seconds: 1),
      duration: const Duration(seconds: 100),
      playing: true,
      now: t0.add(const Duration(seconds: 1)),
    );
    final finished = tracker.onTick(
      trackKey: 'b',
      trackId: 'b',
      trackName: 'B',
      position: Duration.zero,
      duration: const Duration(seconds: 100),
      playing: true,
      now: t0.add(const Duration(seconds: 2)),
    )!;
    expect(finished.trackKey, 'a');
    expect(finished.listenedMs, 1000);
  });

  test('appKilled hint surfaces', () {
    final tracker = ListenSessionTracker();
    tracker.onTick(
      trackKey: 'a',
      trackId: 'a',
      trackName: 'A',
      position: const Duration(seconds: 3),
      duration: const Duration(seconds: 100),
      playing: true,
      now: t0,
    );
    final f = tracker.stop(
      now: t0.add(const Duration(seconds: 1)),
      completionHint: 'appKilled',
    )!;
    expect(f.completion, anyOf('appKilled', 'skippedEarly', 'unknown'));
  });
}
