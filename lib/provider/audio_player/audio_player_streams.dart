import 'dart:async';
import 'dart:math';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/discord_provider.dart';
import 'package:spotube/provider/history/history.dart';
import 'package:spotube/provider/history/listen_events.dart';
import 'package:spotube/services/history/listen_tracker.dart';
import 'package:spotube/provider/metadata_plugin/core/scrobble.dart';
import 'package:spotube/provider/server/sourced_track_provider.dart';
import 'package:spotube/provider/skip_segments/skip_segments.dart';
import 'package:spotube/provider/scrobbler/scrobbler.dart';
import 'package:spotube/provider/car_browse/car_browse_delegate.dart';
import 'package:spotube/services/audio_player/audio_player_port.dart';
import 'package:spotube/services/audio_services/audio_services.dart';
import 'package:spotube/services/audio_services/car_queue_window.dart';
import 'package:spotube/services/audio_services/track_media_item.dart';
import 'package:spotube/services/logger/logger.dart';

class AudioPlayerStreamListeners {
  final Ref ref;

  /// Created asynchronously: playlist events arriving before it resolves
  /// are buffered in [_pendingNotification] and flushed on readiness
  /// instead of being lost to a LateInitializationError (the previous
  /// `late final` dropped early notifications into a logged error).
  AudioServices? notificationService;
  final _pendingNotification = PendingNotificationBuffer();

  /// Segments cached per track: the provider future is awaited only when
  /// [shouldRefreshSegments] reports a track change, not on every
  /// ~200ms position tick.
  String? _segmentsForTrackId;
  dynamic _cachedSegments;

  /// Guards the sponsor seek loop: ticks arriving mid-seek skip instead
  /// of piling up concurrent seeks.
  bool _seekingSponsorSkip = false;

  // ------------------------------------------------------- listen tracking
  final ListenSessionTracker _listenTracker = ListenSessionTracker();
  final String _listenSessionId =
      'ses-${DateTime.now().toUtc().microsecondsSinceEpoch}';
  SpotubeTrackObject? _lastListenedTrack;

  // ------------------------------------------------------------ car queue
  /// Last queue published to the platform media session (Android Auto),
  /// keyed for change detection. See `car_queue_window.dart`.
  List<SpotubeTrackObject> _lastCarQueueTracks = const [];
  CarQueueWindow _carQueueWindow = const CarQueueWindow(start: 0, end: 0);
  int _lastCarCurrentIndex = -1;
  ProviderSubscription<AudioPlayerState>? _carQueueSub;

  AudioPlayerStreamListeners(this.ref) {
    AudioServices.create(
      ref.read(audioPlayerProvider.notifier).stop,
      player,
      carBrowse: ref.read(carBrowseDelegateProvider),
    ).then((value) {
      notificationService = value;
      final pending = _pendingNotification.take();
      if (pending != null) {
        try {
          value.addTrack(pending);
        } catch (e, stack) {
          AppLogger.reportError(e, stack);
        }
      }
      // A queue may already exist before the service is ready.
      _syncCarQueue(ref.read(audioPlayerProvider));
    }).catchError((Object e, StackTrace stack) {
      // No session bus / MPRIS registration failure (Linux), a platform
      // init failure elsewhere: playback must not die with the media
      // session. notificationService stays null and playlist events keep
      // buffering into _pendingNotification instead of crashing.
      AppLogger.reportError(e, stack, 'AudioServices.create');
    });

    _startCarQueueSync();

    final subscriptions = [
      subscribeToPlaylist(),
      subscribeToSkipSponsor(),
      subscribeToScrobbleChanged(),
      subscribeToListenTracking(),
      subscribeToPosition(),
      subscribeToPlayerError(),
    ];

    ref.onDispose(() {
      for (final subscription in subscriptions) {
        subscription.cancel();
      }
      _carQueueSub?.close();
      _carQueueSub = null;
      final pending = _listenTracker.stop(
        now: DateTime.now(),
        completionHint: 'appKilled',
      );
      final last = _lastListenedTrack;
      if (pending != null && last != null) {
        // best-effort flush on teardown; not awaited
        ref
            .read(listenEventActionsProvider)
            .recordTrack(
              pending,
              track: last,
              context: ListenContext(
                sessionId: _listenSessionId,
                kind: 'track',
              ),
            )
            .catchError((Object _) {});
      }
    });
  }

  void _startCarQueueSync() {
    _carQueueSub = ref.listen<AudioPlayerState>(
      audioPlayerProvider,
      (previous, next) => _syncCarQueue(next),
    );
  }

  /// Publish the current track window to the platform media session
  /// (Android Auto / MPRIS "queue"). Rebuilds only on queue change or when
  /// the playing index nears the window edges; otherwise just moves
  /// `PlaybackState.queueIndex`.
  Future<void> _syncCarQueue(AudioPlayerState state) async {
    final service = notificationService;
    if (service == null) return;
    try {
      final tracks = state.tracks;
      final currentIndex = state.currentIndex;
      final length = tracks.length;

      final queueChanged = !_sameTracks(tracks, _lastCarQueueTracks);
      final window =
          carQueueWindowFor(length: length, currentIndex: currentIndex);
      final rebuild = carQueueWindowShouldRebuild(
        previous: _carQueueWindow,
        next: window,
        currentIndex: currentIndex,
        queueChanged: queueChanged,
      );

      if (rebuild) {
        _lastCarQueueTracks = List.of(tracks);
        _carQueueWindow = window;
        await service.syncCarQueue(
          window: [
            for (final track in tracks.sublist(window.start, window.end))
              trackToMediaItem(track),
          ],
          queueWindow: window,
          currentIndex: currentIndex,
        );
      } else if (currentIndex != _lastCarCurrentIndex) {
        await service.syncCarQueueIndex(currentIndex);
      }
      _lastCarCurrentIndex = currentIndex;
    } catch (e, stack) {
      AppLogger.reportError(e, stack);
    }
  }

  static bool _sameTracks(
    List<SpotubeTrackObject> a,
    List<SpotubeTrackObject> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  ScrobblerNotifier get scrobbler => ref.read(scrobblerProvider.notifier);
  DiscordNotifier get discord => ref.read(discordProvider.notifier);
  AudioPlayerPort get player => ref.read(audioPlayerPortProvider);
  AudioPlayerState get audioPlayerState => ref.read(audioPlayerProvider);
  PlaybackHistoryActions get history =>
      ref.read(playbackHistoryActionsProvider);

  StreamSubscription subscribeToPlaylist() {
    return player.playlistStream.listen((mpvPlaylist) {
      try {
        if (audioPlayerState.activeTrack == null) return;
        final service = notificationService;
        if (service == null) {
          // Service not ready yet: buffer the latest track for flush.
          _pendingNotification.stage(audioPlayerState.activeTrack!);
          return;
        }
        service.addTrack(audioPlayerState.activeTrack!);
        discord.updatePresence(audioPlayerState.activeTrack!);
      } catch (e, stack) {
        AppLogger.reportError(e, stack);
      }
    });
  }

  /// Pure per-tick sponsor decision: segments are (re)fetched only when
  /// the active track changed since the last fetch. Unit-tested; the
  /// listener below applies it.
  bool shouldRefreshSegments(String? activeTrackId) {
    return shouldRefreshSponsorSegments(
      activeTrackId: activeTrackId,
      cachedTrackId: _segmentsForTrackId,
    );
  }

  void _noteSegmentsRefreshed(String? activeTrackId, dynamic segments) {
    _segmentsForTrackId = activeTrackId;
    _cachedSegments = segments;
  }

  StreamSubscription subscribeToSkipSponsor() {
    return player.positionStream.listen((position) async {
      try {
        if (_seekingSponsorSkip) return;
        final activeTrackId = audioPlayerState.activeTrack?.id;
        final currentSegments = shouldRefreshSegments(activeTrackId)
            ? await ref.read(segmentProvider.future).then((segments) {
                _noteSegmentsRefreshed(activeTrackId, segments);
                return segments;
              })
            : _cachedSegments;

        if (currentSegments?.segments.isNotEmpty != true ||
            position < const Duration(seconds: 3)) {
          return;
        }

        _seekingSponsorSkip = true;
        try {
          for (final segment in currentSegments!.segments) {
            final seconds = position.inSeconds;

            if (seconds < segment.start || seconds >= segment.end) continue;

            await player.seek(Duration(seconds: segment.end + 1));
          }
        } finally {
          _seekingSponsorSkip = false;
        }
      } catch (e, stack) {
        AppLogger.reportError(e, stack);
      }
    });
  }

  StreamSubscription subscribeToScrobbleChanged() {
    String? lastScrobbled;
    // Scrobble thresholds are in whole seconds, so the shared ~1 Hz tick is
    // the resolution this listener can act on. The sponsor-skip listener above
    // deliberately stays on the raw ~5 Hz stream.
    return player.positionTickStream.listen((position) async {
      try {
        final uid = audioPlayerState.activeTrack is SpotubeLocalTrackObject
            ? (audioPlayerState.activeTrack as SpotubeLocalTrackObject).path
            : audioPlayerState.activeTrack?.id;

        /// According to Listenbrainz and Last.fm, a scrobble should be sent
        /// after 4 minutes of listening or 50% of the track duration,
        /// whichever is less.
        final minimumListenTime = min(player.duration.inSeconds ~/ 2, 240);

        if (audioPlayerState.activeTrack == null ||
            lastScrobbled == uid ||
            position.inSeconds < minimumListenTime ||
            player.duration == Duration.zero ||
            position == Duration.zero) {
          return;
        }

        scrobbler.scrobble(audioPlayerState.activeTrack!);
        ref
            .read(metadataPluginScrobbleProvider.notifier)
            .scrobble(audioPlayerState.activeTrack!);
        lastScrobbled = uid;

        await history.addTrack(audioPlayerState.activeTrack!);
      } catch (e, stack) {
        AppLogger.reportError(e, stack);
      }
    });
  }

  /// Append-only [listen_event] capture. Independent of scrobbling: records
  /// *every* track instance (including skipped / unscrobbled ones) with
  /// measured listening time. Honest NULLs for anything not known.
  StreamSubscription subscribeToListenTracking() {
    return player.positionTickStream.listen((position) async {
      try {
        final active = audioPlayerState.activeTrack;
        final key = active == null
            ? null
            : (active is SpotubeLocalTrackObject ? active.path : active.id);

        final repeat = switch (audioPlayerState.loopMode) {
          PlaylistMode.single => 'one',
          PlaylistMode.loop => 'all',
          _ => 'none',
        };

        final finished = _listenTracker.onTick(
          trackKey: key,
          trackId: active?.id,
          trackName: active?.name,
          position: position,
          duration: player.duration,
          playing: audioPlayerState.playing,
          now: DateTime.now(),
        );

        if (finished != null && _lastListenedTrack != null) {
          final previous = _lastListenedTrack!;
          await ref.read(listenEventActionsProvider).recordTrack(
                finished,
                track: previous,
                context: ListenContext(
                  sourceKind:
                      previous is SpotubeLocalTrackObject ? 'local' : 'unknown',
                  queueIndex: audioPlayerState.currentIndex,
                  queueLength: audioPlayerState.tracks.length,
                  repeatMode: repeat,
                  shuffle: audioPlayerState.shuffled,
                  sessionId: _listenSessionId,
                  kind: 'track',
                ),
              );
        }

        _lastListenedTrack = active;
      } catch (e, stack) {
        AppLogger.reportError(e, stack);
      }
    });
  }

  StreamSubscription subscribeToPosition() {
    String lastTrack = ""; // used to prevent multiple calls to the same track
    String? failedTrackId;
    DateTime? retryAfter;
    var prewarming = false;

    // Whole-second ticks: the 80% threshold it watches is expressed in
    // seconds, so the raw ~5 Hz stream only re-evaluated the same comparison.
    return player.positionTickStream.listen((event) async {
      final percentProgress =
          (event.inSeconds / max(player.duration.inSeconds, 1)) * 100;
      try {
        if (percentProgress < 80 ||
            audioPlayerState.currentIndex == -1 ||
            audioPlayerState.currentIndex ==
                audioPlayerState.tracks.length - 1) {
          return;
        }
        // Resolution can take seconds while ticks keep arriving; without this
        // guard every tick launches another resolve for the same track (the
        // retry-storm finding).
        if (prewarming) return;

        final nextTrack = audioPlayerState.tracks
            .elementAtOrNull(audioPlayerState.currentIndex + 1);

        if (nextTrack == null ||
            lastTrack == nextTrack.id ||
            nextTrack is! SpotubeFullTrackObject) {
          // Also covers local tracks, which need no sourcing.
          return;
        }

        // A failed prewarm is retried only after a cooldown — otherwise a
        // permanently unresolvable track re-ran the whole source cascade
        // every position tick.
        if (!shouldPrewarmNow(
          failedTrackId: failedTrackId,
          retryAfter: retryAfter,
          candidateId: nextTrack.id,
          now: DateTime.now(),
        )) {
          return;
        }

        prewarming = true;
        try {
          await ref.read(
            sourcedTrackProvider(nextTrack).future,
          );
          lastTrack = nextTrack.id;
          failedTrackId = null;
          retryAfter = null;
        } catch (_) {
          failedTrackId = nextTrack.id;
          retryAfter = DateTime.now().add(prewarmRetryCooldown);
        } finally {
          prewarming = false;
        }
      } catch (e, stack) {
        AppLogger.reportError(e, stack);
      }
    });
  }

  /// The application's only mpv/libmpv error sink.
  ///
  /// This used to be `listen((event) {})` — an empty body, so every decoder
  /// failure, broken stream or demux error reached nothing at all: not the log,
  /// not the UI, not the widget. That made the recurring "playback silently did
  /// nothing" reports impossible to root-cause, because the one stream that
  /// would have said why was discarded on arrival.
  ///
  /// It stays non-fatal on purpose: an mpv error is informational here, not an
  /// exception the player should unwind from — the cascade in
  /// `routes/playback.dart` owns recovery. This mirrors the radio backend's
  /// sink (`provider/radio/radio_playback.dart`).
  StreamSubscription subscribeToPlayerError() {
    return player.errorStream.listen((event) {
      final message = event.trim();
      if (message.isEmpty) return;
      AppLogger.reportError(
        message,
        StackTrace.current,
        'player.errorStream',
      );
    });
  }
}

final audioPlayerStreamListenersProvider =
    Provider<AudioPlayerStreamListeners>(AudioPlayerStreamListeners.new);

/// Cooldown before a failed next-track prewarm may be attempted again.
const Duration prewarmRetryCooldown = Duration(seconds: 15);

/// Pure prewarm retry decision: a candidate may be attempted unless it is
/// the track whose prewarm recently failed and the cooldown has not elapsed.
bool shouldPrewarmNow({
  required String? failedTrackId,
  required DateTime? retryAfter,
  required String candidateId,
  required DateTime now,
}) {
  if (failedTrackId != candidateId) return true;
  if (retryAfter == null) return true;
  return !now.isBefore(retryAfter);
}

/// Pure per-tick sponsor-segment decision: (re)fetch only when the active
/// track differs from the track whose segments are cached (including the
/// initial null state). Keeps the ~200ms position ticks from awaiting the
/// segment provider future every tick.
bool shouldRefreshSponsorSegments({
  required String? activeTrackId,
  required String? cachedTrackId,
}) {
  return activeTrackId != cachedTrackId;
}

/// Buffers at most the latest track until the notification service is
/// ready, then flushes exactly once. Replaces the previous `late final`
/// service field, which dropped early playlist events into a logged
/// LateInitializationError instead of delivering them.
class PendingNotificationBuffer {
  SpotubeTrackObject? _pending;

  bool get hasPending => _pending != null;

  void stage(SpotubeTrackObject track) => _pending = track;

  /// Returns the buffered track (if any), clearing the buffer. Later
  /// stages overwrite earlier ones: only the latest track matters.
  SpotubeTrackObject? take() {
    final track = _pending;
    _pending = null;
    return track;
  }
}
