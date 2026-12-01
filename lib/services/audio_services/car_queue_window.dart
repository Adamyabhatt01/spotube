/// Window over the app's queue that is published to the platform media
/// session (`audio_service` `queue` + `PlaybackState.queueIndex`).
///
/// `audio_service` replaces the whole native queue on every `queue.add`, so a
/// multi-thousand-track collection cannot be pushed wholesale on every event
/// (hundreds of platform-channel items per ~1 s position tick). The car only
/// needs the current item, its history and what comes next, so a bounded
/// window around the current index is published and re-published with
/// hysteresis when the playing index approaches its edges.
///
/// Pure, so it is unit-tested without a player.
library;

/// How many queue items are published at once.
const int kCarQueueWindowSize = 200;

/// How far the playing index may drift from an edge of the window before it
/// is re-published.
const int kCarQueueWindowHysteresis = 20;

class CarQueueWindow {
  const CarQueueWindow({required this.start, required this.end});

  /// Inclusive app-queue index of the first published item.
  final int start;

  /// Exclusive app-queue index; `length` = [end] - [start].
  final int end;

  int get length => end - start;

  bool get isEmpty => length <= 0;

  bool contains(int appIndex) => appIndex >= start && appIndex < end;

  /// Native (session) queue index → app queue index, `null` when outside.
  int? appIndexFor(int nativeIndex) {
    if (nativeIndex < 0 || nativeIndex >= length) return null;
    return start + nativeIndex;
  }

  /// App queue index → native (session) queue index, `null` when outside.
  int? nativeIndexFor(int appIndex) {
    if (!contains(appIndex)) return null;
    return appIndex - start;
  }
}

/// The window that should be published for a queue of [length] with
/// [currentIndex] playing. Biased slightly backwards so the car can also
/// show "previous" entries; always clamped to `[0, length]`.
CarQueueWindow carQueueWindowFor({
  required int length,
  required int currentIndex,
  int size = kCarQueueWindowSize,
  int marginBefore = kCarQueueWindowHysteresis,
}) {
  if (length <= 0) return const CarQueueWindow(start: 0, end: 0);
  final index = currentIndex.clamp(0, length - 1);
  final maxStart = length > size ? length - size : 0;
  final start = (index - marginBefore).clamp(0, maxStart);
  final end = (start + size).clamp(0, length);
  return CarQueueWindow(start: start, end: end);
}

/// Whether a previously published [previous] window must be replaced.
///
/// Rebuilds when the playing index leaves the window, when it comes within
/// [hysteresis] of an edge (so it never falls off before re-publishing), or
/// when [queueChanged] says the queue itself changed. Otherwise only
/// `PlaybackState.queueIndex` needs updating.
bool carQueueWindowShouldRebuild({
  required CarQueueWindow? previous,
  required CarQueueWindow next,
  required int currentIndex,
  required bool queueChanged,
  int hysteresis = kCarQueueWindowHysteresis,
}) {
  if (queueChanged) return true;
  if (previous == null || previous.isEmpty) return true;
  if (!previous.contains(currentIndex)) return true;
  // `next` is derived from `currentIndex`; if the previous window already
  // covers it and isn't near an edge, keep it.
  if (previous.start != next.start || previous.end != next.end) {
    final nearStart = currentIndex - previous.start < hysteresis;
    final nearEnd = previous.end - currentIndex - 1 < hysteresis;
    return nearStart || nearEnd;
  }
  return false;
}
