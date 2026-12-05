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
    if (cached != null && cached.hasVideo) return cached;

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

  /// `resolveFirstUsable`: complete on first engine with a playable video row.
  /// Full bundle still caches in background when available.
  Future<PlaybackBundle> resolveFirstUsable({
    required String videoId,
    required YouTubeEngine primary,
    List<YouTubeEngine>? chain,
    bool sameSource = false,
  }) {
    return resolve(
      videoId: videoId,
      primary: primary,
      chain: chain,
      sameSource: sameSource,
      requireVideo: true,
    );
  }

  void invalidate(String videoId) => _cache.remove(videoId);
  void clear() {
    _cache.clear();
    _inFlight.clear();
  }
}
