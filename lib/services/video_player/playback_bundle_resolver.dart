import 'dart:async';

import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/services/youtube_engine/manifest_fallback.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';

/// Engine fallthrough for `getPlaybackManifest`.
///
/// Kept separate from audio `streamManifestWithFallback`.
///
/// Per engine timeout, plus a whole-chain [totalBudget]. Video chain
/// (`videoManifestChain`) adds `YtExtractEngine`; audio `streamManifestWithFallback`
/// uses the separate `manifestFallbackChain`. These must be
/// longer than the engine's own call budget (`engineCallBudget`, and
/// `NewPipeEngine.manifestBudget` for stream listing): a popular video takes
/// longer to extract, and abandoning a *successful* extraction at a short cap
/// is how a song that exists produced no picture.
///
/// In-flight resolves are coalesced per key. `sameSource` never crosses engines
/// on CDN-edge fallback; that policy is applied by `VideoSessionNotifier`.
class PlaybackBundleResolver {
  /// Must stay > `engineCallBudget` / `NewPipeEngine.manifestBudget`, with
  /// margin, so a call the engine would have answered isn't abandoned first.
  static const engineTimeout = Duration(seconds: 30);

  /// Ceiling for the whole engine chain.
  static const totalBudget = Duration(seconds: 60);

  /// Instance cap; defaults to [engineTimeout].
  final Duration perEngineTimeout;

  /// Instance cap; defaults to [totalBudget].
  final Duration chainBudget;

  PlaybackBundleResolver({Duration? perEngineTimeout, Duration? chainBudget})
      : perEngineTimeout = perEngineTimeout ?? engineTimeout,
        chainBudget = chainBudget ?? totalBudget;

  final Map<String, Future<PlaybackBundle>> _inFlight =
      <String, Future<PlaybackBundle>>{};
  final Map<String, PlaybackBundle> _cache = <String, PlaybackBundle>{};

  Future<PlaybackBundle> resolve({
    required String videoId,
    required YouTubeEngine primary,
    List<YouTubeEngine>? chain,
    bool requireVideo = true,
    bool sameSource = false,
    bool forceRefresh = false,
  }) {
    final key = '$videoId|${primary.runtimeType}|$sameSource';
    final existing = _inFlight[key];
    if (existing != null && !forceRefresh) {
      AppLogger.logEvent('[video] manifest join in-flight $key');
      return existing;
    }
    AppLogger.logEvent('[video] manifest create in-flight $key');

    // Block body on purpose: returning `_inFlight.remove(key)` would hand
    // `whenComplete` this very future to await, and `future` could then never
    // complete (self-deadlock) even though `_resolveUncached` already has.
    final future = _resolveUncached(
      videoId: videoId,
      chain: chain ?? videoManifestChain(primary),
      requireVideo: requireVideo,
    ).whenComplete(() {
      _inFlight.remove(key);
    });

    _inFlight[key] = future;
    return future;
  }

  Future<PlaybackBundle> _resolveUncached({
    required String videoId,
    required List<YouTubeEngine> chain,
    required bool requireVideo,
  }) async {
    final cached = _cache[videoId];
    if (cached != null) {
      if (cached.hasVideo && !cached.isExpired) return cached;
      // Signed URL expired (or cached without a picture): never serve it.
      _cache.remove(videoId);
    }

    Object? firstError;
    StackTrace? firstStack;
    PlaybackBundle? firstEmpty;
    PlaybackBundle? best;

    final stopwatch = Stopwatch()..start();
    for (final engine in chain) {
      // Whatever time is left, never past the engine's own cap.
      var remaining = chainBudget - stopwatch.elapsed;
      if (remaining <= Duration.zero) break;
      if (remaining > perEngineTimeout) remaining = perEngineTimeout;
      final callWatch = Stopwatch()..start();
      AppLogger.logEvent(
        '[video] manifest engine ${engine.runtimeType} start $videoId '
        'budget=${remaining.inMilliseconds}ms',
      );
      try {
        final bundle =
            await engine.getPlaybackManifest(videoId).timeout(remaining);
        AppLogger.logEvent(
          '[video] manifest engine ${engine.runtimeType} done $videoId '
          'ms=${callWatch.elapsedMilliseconds} hasVideo=${bundle.hasVideo} '
          'muxed=${bundle.muxed.length} videoOnly=${bundle.videoOnly.length} '
          'audio=${bundle.audioOnly.length}',
        );
        if (!requireVideo) {
          _cache[videoId] = bundle;
          return bundle;
        }
        if (_hasPicture(bundle)) {
          // Prefer the best picture across engines, not just the first
          // engine that answered. Stop early only when nothing can beat it.
          best = _betterPicture(best, bundle);
          if (_bestPictureScore(best) >= _kGoodEnoughHeight * 100000) {
            _cache[videoId] = best;
            return best;
          }
        } else {
          firstEmpty ??= bundle;
        }
      } catch (error, stack) {
        AppLogger.logEvent(
          '[video] manifest engine ${engine.runtimeType} failed $videoId '
          'ms=${callWatch.elapsedMilliseconds}: $error',
        );
        firstError ??= error;
        firstStack ??= stack;
      }
    }

    if (best != null) {
      _cache[videoId] = best;
      return best;
    }
    if (firstError != null && firstEmpty == null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
    return firstEmpty ?? PlaybackBundle(videoId: videoId, engine: '');
  }

  /// Whether the bundle has at least one non-still-cover picture row.
  static bool _hasPicture(PlaybackBundle bundle) =>
      bundle.videoRows.any((row) => !row.isStillCover);

  static int _bestPictureScore(PlaybackBundle bundle) => bundle.videoRows
      .where((row) => !row.isStillCover)
      .map(pictureScore)
      .fold(-1, (a, b) => b > a ? b : a);

  static PlaybackBundle _betterPicture(PlaybackBundle? a, PlaybackBundle b) =>
      (a == null || _bestPictureScore(b) > _bestPictureScore(a)) ? b : a;

  /// A picture at least this tall can't be meaningfully beaten; stop probing.
  static const int _kGoodEnoughHeight = 1080;

  /// True first-usable: hedges the engine chain and completes as soon as any
  /// engine returns a non-still picture. Engines already started keep running
  /// to fill the cache with a better picture; no new engine is started after
  /// the first success.
  Future<PlaybackBundle> resolveFirstUsable({
    required String videoId,
    required YouTubeEngine primary,
    List<YouTubeEngine>? chain,
    bool sameSource = false,
    Duration hedgeDelay = const Duration(milliseconds: 250),
  }) {
    final key = '$videoId|${primary.runtimeType}|$sameSource|first';
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final future = _resolveFirstUsableUncached(
      videoId: videoId,
      chain: chain ?? videoManifestChain(primary),
      hedgeDelay: hedgeDelay,
    ).whenComplete(() {
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }

  Future<PlaybackBundle> _resolveFirstUsableUncached({
    required String videoId,
    required List<YouTubeEngine> chain,
    required Duration hedgeDelay,
  }) async {
    final cached = _cache[videoId];
    if (cached != null) {
      if (cached.hasVideo && !cached.isExpired) return cached;
      _cache.remove(videoId);
    }
    if (chain.isEmpty) {
      return PlaybackBundle(videoId: videoId, engine: '');
    }

    final completer = Completer<PlaybackBundle>();
    final stopwatch = Stopwatch()..start();
    var next = 0;
    var pending = 0;
    Timer? hedge;
    PlaybackBundle? best;
    PlaybackBundle? firstEmpty;
    Object? firstError;
    StackTrace? firstStack;

    void maybeFinish() {
      if (pending > 0) return;
      hedge?.cancel();
      if (best != null) _cache[videoId] = best!;
      if (completer.isCompleted) return;
      if (best != null) {
        completer.complete(best);
      } else if (firstError != null) {
        completer.completeError(firstError!, firstStack);
      } else {
        completer.complete(
          firstEmpty ?? PlaybackBundle(videoId: videoId, engine: ''),
        );
      }
    }

    void startNext() {
      if (completer.isCompleted || next >= chain.length) return;
      if (stopwatch.elapsed >= chainBudget) {
        maybeFinish();
        return;
      }
      final engine = chain[next++];
      pending++;
      final callWatch = Stopwatch()..start();
      AppLogger.logEvent(
        '[video] first-usable engine ${engine.runtimeType} start $videoId',
      );
      engine.getPlaybackManifest(videoId).timeout(perEngineTimeout).then(
        (bundle) {
          AppLogger.logEvent(
            '[video] first-usable engine ${engine.runtimeType} done $videoId '
            'ms=${callWatch.elapsedMilliseconds} hasVideo=${bundle.hasVideo}',
          );
          if (bundle.hasVideo) {
            best = _betterPicture(best, bundle);
            if (!completer.isCompleted) completer.complete(bundle);
          } else {
            firstEmpty ??= bundle;
          }
        },
        onError: (Object error, StackTrace stack) {
          AppLogger.logEvent(
            '[video] first-usable engine ${engine.runtimeType} failed '
            '$videoId ms=${callWatch.elapsedMilliseconds}: $error',
          );
          firstError ??= error;
          firstStack ??= stack;
        },
      ).whenComplete(() {
        pending--;
        maybeFinish();
      });
      hedge?.cancel();
      hedge = Timer(hedgeDelay, startNext);
    }

    startNext();
    final result = await completer.future;
    hedge?.cancel();
    return result;
  }

  void invalidate(String videoId) => _cache.remove(videoId);
  void clear() {
    _cache.clear();
    _inFlight.clear();
  }
}
