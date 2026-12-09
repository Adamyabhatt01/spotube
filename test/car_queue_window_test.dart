// Pure queue-window math for what is published to the platform media
// session (Android Auto "Up next").
import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/services/audio_services/car_queue_window.dart';

void main() {
  group('carQueueWindowFor', () {
    test('empty queue', () {
      final w = carQueueWindowFor(length: 0, currentIndex: 0);
      expect(w.start, 0);
      expect(w.end, 0);
      expect(w.isEmpty, isTrue);
      expect(w.length, 0);
    });

    test('small queue is published whole', () {
      final w = carQueueWindowFor(length: 10, currentIndex: 5);
      expect(w.start, 0);
      expect(w.end, 10);
      expect(w.length, 10);
    });

    test('large queue is bounded and biased backwards', () {
      const size = kCarQueueWindowSize;
      final w = carQueueWindowFor(length: 10000, currentIndex: 5000);
      expect(w.length, size);
      expect(w.start, 5000 - kCarQueueWindowHysteresis);
      expect(w.end, w.start + size);
      expect(w.contains(5000), isTrue);
    });

    test('clamps at both ends', () {
      final first = carQueueWindowFor(length: 10000, currentIndex: 0);
      expect(first.start, 0);
      expect(first.end, kCarQueueWindowSize);

      final last = carQueueWindowFor(length: 10000, currentIndex: 9999);
      expect(last.end, 10000);
      expect(last.start, 10000 - kCarQueueWindowSize);
      expect(last.contains(9999), isTrue);
    });

    test('current index is clamped', () {
      final w = carQueueWindowFor(length: 5, currentIndex: -3);
      expect(w.contains(0), isTrue);
      final w2 = carQueueWindowFor(length: 5, currentIndex: 99);
      expect(w2.contains(4), isTrue);
    });
  });

  group('CarQueueWindow', () {
    const w = CarQueueWindow(start: 10, end: 30);

    test('contains / nativeIndexFor / appIndexFor', () {
      expect(w.contains(10), isTrue);
      expect(w.contains(29), isTrue);
      expect(w.contains(9), isFalse);
      expect(w.contains(30), isFalse);

      expect(w.nativeIndexFor(10), 0);
      expect(w.nativeIndexFor(29), 19);
      expect(w.nativeIndexFor(9), isNull);
      expect(w.nativeIndexFor(30), isNull);

      expect(w.appIndexFor(0), 10);
      expect(w.appIndexFor(19), 29);
      expect(w.appIndexFor(20), isNull);
      expect(w.appIndexFor(-1), isNull);
    });

    test('empty window maps nothing', () {
      const empty = CarQueueWindow(start: 0, end: 0);
      expect(empty.nativeIndexFor(0), isNull);
      expect(empty.appIndexFor(0), isNull);
    });
  });

  group('carQueueWindowShouldRebuild', () {
    test('rebuilds when nothing is published yet', () {
      expect(
        carQueueWindowShouldRebuild(
          previous: null,
          next: const CarQueueWindow(start: 0, end: 10),
          currentIndex: 0,
          queueChanged: false,
        ),
        isTrue,
      );
    });

    test('rebuilds on queue change', () {
      expect(
        carQueueWindowShouldRebuild(
          previous: const CarQueueWindow(start: 0, end: 200),
          next: const CarQueueWindow(start: 0, end: 200),
          currentIndex: 5,
          queueChanged: true,
        ),
        isTrue,
      );
    });

    test('stable window does not rebuild', () {
      const previous = CarQueueWindow(start: 100, end: 300);
      expect(
        carQueueWindowShouldRebuild(
          previous: previous,
          next: carQueueWindowFor(length: 10000, currentIndex: 150),
          currentIndex: 150,
          queueChanged: false,
        ),
        isFalse,
      );
    });

    test('rebuilds when nearing an edge', () {
      const previous = CarQueueWindow(start: 100, end: 300);
      // Within hysteresis of the start edge.
      expect(
        carQueueWindowShouldRebuild(
          previous: previous,
          next: carQueueWindowFor(length: 10000, currentIndex: 105),
          currentIndex: 105,
          queueChanged: false,
        ),
        isTrue,
      );
      // Within hysteresis of the end edge.
      expect(
        carQueueWindowShouldRebuild(
          previous: previous,
          next: carQueueWindowFor(length: 10000, currentIndex: 285),
          currentIndex: 285,
          queueChanged: false,
        ),
        isTrue,
      );
    });
  });
}
