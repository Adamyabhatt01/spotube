/// Pure, testable listening-time accounting. No provider/UI imports.
///
/// Feed it ~1 Hz position ticks for the active track; it measures *actual*
/// listening time (playing intervals only; pauses, and seeks-forward /
/// seeks-backward are not counted), detects seeks, and emits a [ListenFinal]
/// for a track instance when the active track changes or [stop] is called.
///
/// Honesty: it never invents data. Where it cannot know something it returns
/// null / `unknown`, and callers persist that.
library;

/// Outcome of one track-listening instance.
class ListenFinal {
  final String trackKey;
  final String? trackId;
  final String? trackName;

  /// Measured listening time, milliseconds.
  final int listenedMs;

  /// Position when listening on this instance began.
  final int startPositionMs;

  /// Last observed position.
  final int endPositionMs;

  /// Track duration as reported by the player, if known.
  final int? trackDurationMs;

  final int seekCount;
  final bool wasSeeked;

  /// When listening on this instance began (UTC).
  final DateTime startedAt;

  /// When finalized (UTC).
  final DateTime endedAt;

  /// `completed` | `ended` | `skippedEarly` | `skippedAfterThreshold` |
  /// `appKilled` | `error` | `unknown`.
  final String completion;

  /// listened / duration, clamped 0..1; null if duration unknown.
  final double? completionRatio;

  /// Current app policy `min(duration/2, 240s)`.
  final int? streamThresholdMs;

  /// Counts as a "stream" under the current app policy.
  final bool countedStream;

  /// Counts under Spotify's 30-second rule.
  final bool spotify30Stream;

  const ListenFinal({
    required this.trackKey,
    required this.trackId,
    required this.trackName,
    required this.listenedMs,
    required this.startPositionMs,
    required this.endPositionMs,
    required this.trackDurationMs,
    required this.seekCount,
    required this.wasSeeked,
    required this.startedAt,
    required this.endedAt,
    required this.completion,
    required this.completionRatio,
    required this.streamThresholdMs,
    required this.countedStream,
    required this.spotify30Stream,
  });
}

class ListenSessionTracker {
  ListenSessionTracker({
    this.seekThresholdMs = 1500,
    this.maxNaturalStepMs = 2500,
    this.spotify30ThresholdMs = 30000,
    this.completedRatio = 0.95,
    this.completedTailMs = 2000,
  });

  /// |delta| above this between ticks is treated as a seek, not natural play.
  final int seekThresholdMs;

  /// Largest natural positive step between ~1 Hz ticks that counts as listened.
  final int maxNaturalStepMs;

  final int spotify30ThresholdMs;
  final double completedRatio;
  final int completedTailMs;

  String? _key;
  String? _trackId;
  String? _trackName;

  Duration _lastPos = Duration.zero;
  Duration _lastDuration = Duration.zero;
  int _listenedMs = 0;
  int _startPositionMs = 0;
  int _endPositionMs = 0;
  int _seekCount = 0;
  DateTime? _startedAt;

  /// App counting policy, shared with `audio_player_streams`.
  static int streamThresholdMs(int? durationMs) {
    if (durationMs == null || durationMs <= 0) return 0;
    final half = durationMs ~/ 2;
    return half < 240000 ? half : 240000;
  }

  /// Feed one tick. Returns a finalized event if the active track changed
  /// (finalizing the previous instance); null otherwise.
  ListenFinal? onTick({
    required String? trackKey,
    required String? trackId,
    required String? trackName,
    required Duration position,
    required Duration duration,
    required bool playing,
    required DateTime now,
  }) {
    ListenFinal? finished;

    if (trackKey != _key) {
      if (_key != null) {
        finished = _finalize(
          completionHint: 'unknown',
          now: now,
        );
      }
      _resetFor(
        key: trackKey,
        trackId: trackId,
        trackName: trackName,
        position: position,
        duration: duration,
        now: now,
      );
      _lastPos = position;
      _lastDuration = duration;
      return finished;
    }

    // same track instance
    final posMs = position.inMilliseconds;
    final lastMs = _lastPos.inMilliseconds;

    if (playing) {
      final delta = posMs - lastMs;
      if (delta > 0 && delta <= maxNaturalStepMs) {
        _listenedMs += delta;
      } else if (delta > maxNaturalStepMs) {
        _seekCount++; // seek forward
      } else if (delta < -seekThresholdMs) {
        _seekCount++; // seek backward / repeat reset
      }
    }

    _endPositionMs = posMs;
    _lastPos = position;
    if (duration != Duration.zero) _lastDuration = duration;

    return null;
  }

  /// Explicitly finalize the current instance (track change handled internally;
  /// call this on stop/app-pause/dispose). `appKilled` when flushing on teardown
  /// without a clean track end.
  ListenFinal? stop({required DateTime now, String completionHint = 'ended'}) {
    if (_key == null) return null;
    final f = _finalize(completionHint: completionHint, now: now);
    _key = null;
    _trackId = null;
    _trackName = null;
    _startedAt = null;
    _listenedMs = 0;
    _seekCount = 0;
    _lastPos = Duration.zero;
    return f;
  }

  ListenFinal _finalize({
    required String completionHint,
    required DateTime now,
  }) {
    final durationMs =
        _lastDuration == Duration.zero ? null : _lastDuration.inMilliseconds;
    final threshold = streamThresholdMs(durationMs);

    double? ratio;
    if (durationMs != null && durationMs > 0) {
      ratio = (_endPositionMs / durationMs).clamp(0.0, 1.0);
    }

    final completedByPosition = durationMs != null &&
        durationMs > 0 &&
        (_endPositionMs >= durationMs - completedTailMs ||
            (ratio ?? 0) >= completedRatio);

    String completion;
    if (completedByPosition) {
      completion = 'completed';
    } else if (_listenedMs < threshold && threshold > 0) {
      completion = _listenedMs >= spotify30ThresholdMs
          ? 'skippedAfterThreshold'
          : 'skippedEarly';
    } else if (completionHint == 'appKilled') {
      completion = 'appKilled';
    } else if (completionHint == 'ended') {
      completion = 'ended';
    } else if (completionHint == 'error') {
      completion = 'error';
    } else {
      completion = _listenedMs >= threshold && threshold > 0
          ? 'skippedAfterThreshold'
          : 'unknown';
    }

    return ListenFinal(
      trackKey: _key!,
      trackId: _trackId,
      trackName: _trackName,
      listenedMs: _listenedMs,
      startPositionMs: _startPositionMs,
      endPositionMs: _endPositionMs,
      trackDurationMs: durationMs,
      seekCount: _seekCount,
      wasSeeked: _seekCount > 0,
      startedAt: _startedAt ?? now,
      endedAt: now,
      completion: completion,
      completionRatio: ratio,
      streamThresholdMs: threshold == 0 ? null : threshold,
      countedStream: threshold > 0 && _listenedMs >= threshold,
      spotify30Stream: _listenedMs >= spotify30ThresholdMs,
    );
  }

  void _resetFor({
    required String? key,
    required String? trackId,
    required String? trackName,
    required Duration position,
    required Duration duration,
    required DateTime now,
  }) {
    _key = key;
    _trackId = trackId;
    _trackName = trackName;
    _lastPos = position;
    _lastDuration = duration;
    _startPositionMs = position.inMilliseconds;
    _endPositionMs = position.inMilliseconds;
    _listenedMs = 0;
    _seekCount = 0;
    _startedAt = now;
  }
}
