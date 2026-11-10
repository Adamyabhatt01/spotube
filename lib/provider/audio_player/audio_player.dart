import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:spotube/extensions/list.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/blacklist_provider.dart';
import 'package:spotube/provider/database/database.dart';
import 'package:spotube/provider/discord_provider.dart';
import 'package:spotube/provider/server/server.dart';
import 'package:spotube/provider/server/sourced_track_provider.dart';
import 'package:spotube/services/audio_player/audio_player.dart';
import 'package:spotube/services/audio_player/audio_player_port.dart';
import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/utils/debounced_writer.dart';
import 'package:spotube/utils/perf_counters.dart';

/// Initialization status of [audioPlayerProvider]'s saved-state restore.
/// `AsyncLoading` while [AudioPlayerNotifier.syncSavedState] runs,
/// `AsyncData` once the queue is restored (or confirmed empty),
/// `AsyncError` when restore failed (degraded — playback starts with an
/// empty queue instead of crashing; the error is reported, never silent).
final audioPlayerInitStatusProvider =
    StateProvider<AsyncValue<void>>((_) => const AsyncLoading());

class AudioPlayerNotifier extends Notifier<AudioPlayerState> {
  BlackListNotifier get _blacklist => ref.read(blacklistProvider.notifier);

  /// The music backend as tests see it: read through [audioPlayerPortProvider]
  /// so a fake can be supplied instead of the process-wide player.
  AudioPlayerPort get _player => ref.read(audioPlayerPortProvider);

  /// Phase 2 perf: collapses flap-prone flag persistence (playing/loop/
  /// shuffle — e.g. buffering toggles playing false->true per stall) into a
  /// single trailing-edge write. UI `state` still updates synchronously at
  /// each event; only the Drift UPDATE is deferred. Queue/index writes stay
  /// immediate for resume accuracy. Flushed on dispose (see [build]).
  late final _flagPersistDebouncer = DebouncedWriter(
    const Duration(milliseconds: 400),
    (e, stack) => AppLogger.reportError(e, stack),
  );

  /// The blacklisted ids, or an empty set when the blacklist could not be
  /// read.
  ///
  /// A degraded blacklist must never empty the queue, so a failure here is
  /// reported and treated as "nothing is blacklisted".
  Future<Set<String>> _blacklistedIds() async {
    try {
      return BlackListNotifier.idsOf(await ref.read(blacklistProvider.future));
    } catch (e, stack) {
      AppLogger.reportError(e, stack);
      return const {};
    }
  }

  /// Turns the shuffle on or off.
  ///
  /// The mode is applied to the player and mirrored into the state, so the
  /// button reflects it immediately instead of waiting for the player's
  /// shuffle stream.
  Future<void> setShuffle(bool value) async {
    if (value) {
      await _player.setShuffle(true);
      state = state.copyWith(shuffled: true);
      return;
    }
    await cancelShuffle();
  }

  /// Turns the shuffle off.
  ///
  /// The shuffle belongs to the queue it was applied to: mpv's shuffle also
  /// decides where later entries land, so a queue that inherits it does not
  /// play in the order the app published, and the song the user picked is
  /// not the song that plays.
  Future<void> cancelShuffle() async {
    // The app's mirror of the player's shuffle flag is the guard: the player
    // is only touched when there is a shuffle to cancel, so a queue
    // replacement never reaches for a backend it does not need.
    if (!state.shuffled) return;
    await _player.setShuffle(false);
    state = state.copyWith(shuffled: false);
  }

  /// Removes every queued track the blacklist now covers.
  ///
  /// The blacklist used to be read only when the queue was built: a row
  /// blacklisted while it was playing stayed in the queue, kept playing, and
  /// came back with the next launch.
  Future<void> removeBlacklistedTracks() async {
    final doomed = state.tracks
        .where((track) => _blacklist.contains(track))
        .map((track) => track.id)
        .toSet();
    if (doomed.isEmpty) return;
    await removeTracks(doomed);
  }

  void _assertAllowedTracks(Iterable<SpotubeTrackObject> tracks) {
    assert(
      tracks.every(
        (track) =>
            track is SpotubeFullTrackObject || track is SpotubeLocalTrackObject,
      ),
      'All tracks must be either SpotubeFullTrackObject or SpotubeLocalTrackObject',
    );
  }

  void _assertAllowedTrack(SpotubeTrackObject tracks) {
    assert(
      tracks is SpotubeFullTrackObject || tracks is SpotubeLocalTrackObject,
      'Track must be either SpotubeFullTrackObject or SpotubeLocalTrackObject',
    );
  }

  /// Backend seam for playlist mutation. media_kit exposes only single
  /// add/insert/remove calls (no bulk API), so bulk methods must loop —
  /// but through these methods, which tests override with a recording
  /// fake to verify call counts, order and backend/state consistency.
  /// Production implementations delegate straight to [audioPlayer].
  /// `SpotubeMedia` is a wrapper; the backend only ever sees real `Media`.
  Future<void> addMediaToBackend(SpotubeMedia media) =>
      _player.addTrack(media.toMedia);

  Future<void> insertMediaIntoBackend(SpotubeMedia media, int index) =>
      _player.addTrackAt(media.toMedia, index);

  Future<void> removeMediaFromBackend(int index) => _player.removeTrack(index);

  /// Backend seam for seeks; tests replace the native player.
  Future<void> jumpToBackend(int index) => _player.jumpTo(index);

  Future<void> openPlaylistOnBackend(
    List<SpotubeMedia> medias, {
    required int initialIndex,
    required bool autoPlay,
  }) =>
      _player.openPlaylist(
        medias.map((m) => m.toMedia).toList(),
        initialIndex: initialIndex,
        autoPlay: autoPlay,
      );

  int get backendCurrentIndex => _player.currentIndex;

  /// Waits for the playback-server port every remote [SpotubeMedia] URI embeds.
  ///
  /// A bind failure used to be cached by [playbackServerPortProvider] for the
  /// rest of the process: every later play path threw here before touching the
  /// queue, so the previous track kept playing and each tap looked dead. Drop
  /// the cached failure and let the provider rebuild once; a port that is
  /// genuinely unusable still surfaces the second error to the caller.
  Future<void> _awaitPlaybackServerPort() async {
    try {
      await ref.read(playbackServerPortProvider.future);
    } catch (e, stack) {
      AppLogger.reportError(e, stack);
      ref.invalidate(serverProvider);
      await ref.read(playbackServerPortProvider.future);
    }
  }

  /// The backend's current media list, used to remember *which* queue a
  /// persistence write describes (see [_lastSyncedMedias]). A seam for the
  /// same reason as [backendCurrentIndex]: tests replace the native player.
  List<Media> get backendMedias => _player.playlist.medias;

  /// The media list the persisted `tracks` column describes, element-identical
  /// to what the backend holds. A playlist event whose medias are the same
  /// objects is an index/flag-only change, so re-decoding every media
  /// (`SpotubeMedia.media` → `fromJson`) and re-encoding the whole
  /// `tracks` column would persist what is already stored.
  List<Media>? _lastSyncedMedias;

  /// Depth of in-progress bulk native-queue mutations. While > 0, the
  /// playlistStream listener skips its state+DB sync: the native queue is
  /// transiently inconsistent mid-loop, and each event would otherwise
  /// trigger a rebuild plus a Drift write per track (N+1 writes and
  /// flicker for an N-track bulk op). Bulk methods perform exactly one
  /// final sync via [_persistQueueState].
  int _bulkMutationDepth = 0;

  /// Completes when the last in-flight bulk mutation ends. A jump that
  /// targets an entry the backend has not been given yet must wait here
  /// instead of writing an out-of-range `playlist-pos` (mpv clamps that to
  /// the last entry, so the tap looked dead or played the wrong song).
  Completer<void>? _bulkIdle;

  /// Set when a queue rebuild was requested while a bulk mutation was
  /// running. Dropping it left every remote URI on the port that just went
  /// away, so mpv skipped through the whole queue.
  bool _rebindPending = false;

  /// Bumped whenever the queue is replaced ([_load], [stop]). A background
  /// tail append captured under an older epoch must stop instead of
  /// appending its old collection into the new queue.
  int _queueEpoch = 0;

  /// The current queue epoch, read by [appendCollectionTail] callers so a
  /// paginated walk that finishes after a queue replacement drops its tail.
  int get queueEpoch => _queueEpoch;

  void _beginBulk() => _bulkMutationDepth++;

  void _endBulk() {
    _bulkMutationDepth--;
    if (_bulkMutationDepth > 0) return;

    final idle = _bulkIdle;
    _bulkIdle = null;
    idle?.complete();

    if (_rebindPending) {
      _rebindPending = false;
      unawaited(rebindQueueMedia());
    }
  }

  /// Waits (bounded) for in-flight bulk queue mutations to settle.
  Future<void> _awaitBulkIdle(Duration timeout) async {
    if (_bulkMutationDepth == 0) return;
    final idle = _bulkIdle ??= Completer<void>();
    try {
      await idle.future.timeout(timeout);
    } on TimeoutException {
      // The caller re-checks the backend bounds and falls back.
    }
  }

  /// Single persistence point for queue/index changes: one Drift
  /// transaction per logical mutation. The index is read back from the
  /// backend (native truth — e.g. removals ahead of the cursor shift it)
  /// and clamped, so a track ending mid-bulk cannot leave a stale index.
  Future<void> _persistQueueState() async {
    final database = ref.read(databaseProvider);
    // The backend's playlist event is dropped while a bulk mutation runs
    // (see [_bulkMutationDepth]), so the order the backend ended up with has
    // to be read back here: mpv decides where an appended entry lands, and
    // that is not always the end the app published it at.
    _resyncQueueOrder();
    final nativeIndex = backendCurrentIndex;
    final clamped = state.tracks.isEmpty
        ? 0
        : nativeIndex.clamp(0, state.tracks.length - 1);
    if (state.currentIndex != clamped) {
      final previousActiveId = state.activeTrack?.id;
      final nextActiveId =
          state.tracks.isEmpty ? null : state.tracks[clamped].id;
      state = state.copyWith(
        currentIndex: clamped,
        hasStarted:
            previousActiveId == nextActiveId ? state.hasStarted : state.playing,
      );
    }
    await database.transaction(() async {
      await _updatePlayerState(
        AudioPlayerStateTableCompanion(
          tracks: Value(state.tracks),
          currentIndex: Value(state.currentIndex),
        ),
      );
    });
  }

  /// Restores the persisted queue/index into state and the backend.
  /// Public so tests can drive the real restore path against a stub
  /// database. A failed restore marks degraded status and leaves an
  /// empty, usable queue instead of failing the provider build.
  Future<void> syncSavedState() async {
    final status = ref.read(audioPlayerInitStatusProvider.notifier);
    // The generation this restore belongs to. A user load that lands while
    // the database read is in flight owns the queue from then on, and the
    // restore must not overwrite it with the previous session's queue.
    final epoch = _queueEpoch;
    try {
      final database = ref.read(databaseProvider);

      var playerState = await database
          .select(database.audioPlayerStateTable)
          .getSingleOrNull();

      if (playerState == null) {
        await database.into(database.audioPlayerStateTable).insert(
              AudioPlayerStateTableCompanion.insert(
                playing: _player.isPlaying,
                loopMode: _player.loopMode,
                shuffled: _player.isShuffled,
                collections: <String>[],
                tracks: const Value(<SpotubeTrackObject>[]),
                currentIndex: const Value(0),
                id: const Value(0),
              ),
            );

        playerState =
            await database.select(database.audioPlayerStateTable).getSingle();
      } else {
        await _player.setLoopMode(playerState.loopMode);
        await _player.setShuffle(playerState.shuffled);
      }

      if (_queueEpoch != epoch) {
        AppLogger.logEvent(
          '[startup] queueRestore: superseded by a user load, not restoring',
        );
        status.state = const AsyncData(null);
        return;
      }

      final currentIndex = playerState.currentIndex;

      // A blacklisted row must not come back with the restored queue: the
      // restore used to bring it back, so the blacklist only held until the
      // next launch.
      final blacklistedIds = await _blacklistedIds();
      final restoredTracks = playerState.tracks;
      final tracks = blacklistedIds.isEmpty
          ? restoredTracks
          : restoredTracks
              .where(
                  (track) => !BlackListNotifier.matches(blacklistedIds, track))
              .toList();
      // The cursor must follow the row it pointed at: filtering a row ahead
      // of it shifts every index after it.
      final restoredIndex =
          currentIndex.clamp(0, max(restoredTracks.length - 1, 0)).toInt();
      final activeId =
          restoredTracks.isEmpty ? null : restoredTracks[restoredIndex].id;
      final activeIndex = activeId == null
          ? -1
          : tracks.indexWhere((track) => track.id == activeId);
      final safeIndex = activeIndex != -1
          ? activeIndex
          : (tracks.isEmpty ? 0 : min(restoredIndex, tracks.length - 1));
      if (tracks.isEmpty && state.tracks.isNotEmpty) {
        await _updatePlayerState(
          AudioPlayerStateTableCompanion(
            tracks: Value(state.tracks),
            currentIndex: Value(currentIndex),
          ),
        );
      } else if (tracks.isNotEmpty) {
        // Restored entries become [SpotubeMedia], whose URI embeds the local
        // playback server's port. This restore runs as soon as the app root
        // watches the player — before the post-splash server subscription —
        // so opening it eagerly produced `http://127.0.0.1:0/stream/...` for
        // every track. mpv failed each load and advanced through the whole
        // playlist, which is why a restart ended with an exhausted queue that
        // would not play.
        if (tracks.any((track) => track is! SpotubeLocalTrackObject)) {
          await _awaitPlaybackServerPort();
        }

        if (_queueEpoch != epoch) {
          AppLogger.logEvent(
            '[startup] queueRestore: superseded while waiting for the '
            'playback server, not restoring',
          );
          status.state = const AsyncData(null);
          return;
        }

        state = state.copyWith(
          tracks: tracks,
          currentIndex: safeIndex,
        );
        AppLogger.logStartupLine(
          '[startup] queueRestore: ${tracks.length} tracks at index '
          '$safeIndex (serverPort=${SpotubeMedia.serverPort})',
        );
        await _player.openPlaylist(
          tracks.asMediaList().map((m) => m.toMedia).toList(),
          initialIndex: safeIndex,
          autoPlay: false,
        );

        if (_queueEpoch != epoch) {
          // The user loaded something while the backend was opening the
          // restored playlist. The load owns the queue; this restore must not
          // persist its tracks over it.
          AppLogger.logEvent(
            '[startup] queueRestore: superseded while opening the playlist',
          );
          status.state = const AsyncData(null);
          return;
        }
      }

      if (playerState.collections.isNotEmpty) {
        state = state.copyWith(
          collections: playerState.collections,
        );
      }

      status.state = const AsyncData(null);
    } catch (e, stack) {
      AppLogger.reportError(e, stack);
      try {
        status.state = AsyncError(e, stack);
      } catch (_) {
        // Provider already disposed; the report above is the record.
      }
    }
  }

  Future<void> _updatePlayerState(
    AudioPlayerStateTableCompanion companion,
  ) async {
    final database = ref.read(databaseProvider);

    // Whatever `tracks` is being stored now describes the backend queue at this
    // instant; a later playlist event over the same media objects is therefore
    // an index-only change and must not rewrite the column.
    if (companion.tracks.present) {
      _lastSyncedMedias = backendMedias;
      PerfCounters.note('queue.tracksWrite');
    }

    await (database.update(database.audioPlayerStateTable)
          ..where((tb) => tb.id.equals(0)))
        .write(companion);
  }

  /// Serializes [rebindQueueMedia] runs: rapid port flips each schedule a
  /// rebuild, and every rebuild reads the *current* port when it executes,
  /// so the last one in the chain always produces the freshest URIs.
  Future<void> _mediaRebindChain = Future.value();

  /// Re-opens the backend playlist with URIs rebuilt against the current
  /// playback-server port, preserving order, index and play state. Called
  /// by [playbackServerPortRebindProvider] when the bound port moves, and
  /// by tests. Position is restored best-effort: mpv may not have the new
  /// file open yet, in which case the track simply restarts — strictly
  /// better than every remote URI pointing at a dead socket.
  Future<void> rebindQueueMedia() {
    _mediaRebindChain = _mediaRebindChain
        .then((_) => _rebuildQueueMedia())
        .catchError((Object error, StackTrace stack) {
      // A rebuild that throws must not poison the chain: every later port
      // change would otherwise be skipped, leaving the queue on dead URIs.
      AppLogger.reportError(error, stack);
    });
    return _mediaRebindChain;
  }

  Future<void> _rebuildQueueMedia() async {
    if (_bulkMutationDepth > 0) {
      // Defer instead of dropping: the port changed, and when the bulk
      // mutation ends the whole queue still points at the old socket.
      _rebindPending = true;
      return;
    }
    if (state.tracks.isEmpty ||
        state.tracks.every((track) => track is SpotubeLocalTrackObject)) {
      return;
    }

    // Rebuild the queue one media per entry. `addTracks` allows the same
    // track twice, and deduping here would drop those entries and remap the
    // current index onto a different track.
    final medias = state.tracks.asMediaList();
    if (medias.isEmpty) return;

    final index = state.currentIndex.clamp(0, medias.length - 1);
    try {
      final position = _player.position;
      await openPlaylistOnBackend(
        medias,
        initialIndex: index,
        autoPlay: state.playing,
      );
      if (position > Duration.zero) {
        await _player.seek(position);
      }
    } catch (e, stack) {
      AppLogger.reportError(e, stack);
    }
  }

  /// Response to one native playlist event: publish the queue and persist it.
  ///
  /// A seam (like the mutation seams above) because media_kit's stream cannot
  /// be fed in a test.
  ///
  /// `setShuffle` arrives here as a list of bare `Media(uri)` — media_kit
  /// rebuilds it from mpv's own playlist — and it still works, because
  /// `Media.new` restores `extras` from media_kit's static uri→payload cache
  /// (`media_native.dart:111`), which stays warm for as long as the playlist
  /// itself holds a `Media` for each uri. `test/queue_persistence_test.dart`
  /// pins that contract; do not "fix" the missing extras without checking it.
  Future<void> onBackendPlaylist(Playlist playlist) async {
    // Skipped inside bulk mutations (see [_bulkMutationDepth]): the
    // native queue is mid-loop and each event would otherwise cause
    // a rebuild + DB write per track. Bulk methods sync once after.
    if (_bulkMutationDepth > 0) return;

    final isSameQueue = _sameMedias(_lastSyncedMedias, playlist.medias);
    PerfCounters.note('queue.playlistEvent');
    if (!isSameQueue) PerfCounters.note('queue.playlistDecode');

    // The backend's order is the truth: the app's queue is re-derived from
    // it by URI (see [_tracksForBackend]). The old fast path indexed the
    // app's tracks with positions taken from the *last synced media list* —
    // two lists that only share an order while nothing has reordered the
    // playlist. A shuffle, or an append mpv placed elsewhere, breaks that,
    // and every row then stands for the wrong song: the title and the album
    // art (both read from `activeTrack`) stop matching the audio.
    final nextTracks =
        isSameQueue ? state.tracks : (_tracksForBackend(playlist.medias) ??
            state.tracks);
    if (!isSameQueue) {
      PerfCounters.note('queue.shufflePermute');
      if (!_sameTrackOrder(nextTracks, state.tracks)) {
        // The backend and the app disagree about the order: log it, because
        // this is the state a frozen title/art comes from.
        AppLogger.logEvent(
          '[queue] backend order differs from the app order: '
          'backend=${playlist.medias.map((m) => m.uri).toList()} '
          'app=${state.tracks.map((t) => t.id).toList()}',
        );
      }
    }
    final previousActiveId = state.activeTrack?.id;
    final nextActiveId = nextTracks.isEmpty
        ? null
        : nextTracks[playlist.index.clamp(0, nextTracks.length - 1)].id;

    // One state emission per event, as before: publishing `tracks` and
    // `currentIndex` separately would rebuild every queue listener twice.
    state = state.copyWith(
      tracks: nextTracks,
      currentIndex: playlist.index,
      // A different track starts a new audible-session boundary. If the
      // backend already reports playing, the new track is audible now;
      // otherwise it must resolve before the spinner can be replaced.
      hasStarted:
          previousActiveId == nextActiveId ? state.hasStarted : state.playing,
    );

    await _updatePlayerState(
      AudioPlayerStateTableCompanion(
        currentIndex: Value(state.currentIndex),
        // The column already holds this exact queue; rewriting it would be a
        // full `jsonEncode` of the queue for a change it does not describe.
        tracks: isSameQueue ? const Value.absent() : Value(state.tracks),
      ),
    );
  }

  /// The app's queue as the backend holds it: every backend entry mapped
  /// back to the track it stands for.
  ///
  /// The mapping is by URI and never by position. The backend's playlist and
  /// the app's queue are two separate lists that only share an order while
  /// nothing has reordered the playlist; a shuffle, or an append mpv placed
  /// somewhere else, breaks that, and indexing one list with the other's
  /// positions hands the UI the wrong song for every row.
  ///
  /// A URI the app does not know falls back to the media's own extras, and a
  /// media without extras keeps the track that stood at that position. The
  /// mapping never throws: a throw here leaves the queue frozen, because
  /// the index and the order stop following the audio.
  ///
  /// Null when a backend entry cannot be named at all — the caller then keeps
  /// the order it has rather than dropping rows.
  List<SpotubeTrackObject>? _tracksForBackend(List<Media> medias) {
    if (medias.isEmpty) return const [];

    // One URI can be in the queue twice (duplicates are allowed), so each
    // URI keeps its tracks in queue order and the lookup consumes them in
    // order — the same first-occurrence rule the queue has always used.
    final byUri = <String, List<SpotubeTrackObject>>{};
    for (final track in state.tracks) {
      byUri.putIfAbsent(SpotubeMedia.uriFor(track), () => []).add(track);
    }

    final previous = state.tracks;
    final result = <SpotubeTrackObject>[];
    for (var i = 0; i < medias.length; i++) {
      final media = medias[i];
      final pending = byUri[media.uri];
      SpotubeTrackObject? track;
      if (pending != null && pending.isNotEmpty) {
        track = pending.removeAt(0);
      } else {
        track = _trackFromExtras(media) ??
            (i < previous.length ? previous[i] : null);
      }
      if (track == null) return null;
      result.add(track);
    }
    return result;
  }

  /// The track a backend [Media] carries in its extras, or null when it
  /// carries none (or carries something unreadable).
  SpotubeTrackObject? _trackFromExtras(Media media) {
    final extras = media.extras;
    if (extras == null) return null;
    try {
      return SpotubeTrackObject.fromJson(extras);
    } catch (e, stack) {
      AppLogger.reportError(e, stack);
      return null;
    }
  }

  /// Re-derives the app's queue order from the backend's.
  ///
  /// Called after a bulk mutation: the backend's playlist event is dropped
  /// while the mutation runs, and mpv places an appended entry itself, so
  /// the order the app published and the order the backend holds can differ.
  void _resyncQueueOrder() {
    final backend = backendMedias;
    // Only a pure reorder is taken over. A backend with a different number of
    // entries means the two are out of step for another reason (an append in
    // flight, a queue that was set directly); taking the backend's list then
    // would drop rows the app still holds.
    if (backend.isEmpty || backend.length != state.tracks.length) return;
    final mapped = _tracksForBackend(backend);
    if (mapped == null) return;
    if (_sameTrackOrder(mapped, state.tracks)) return;
    state = state.copyWith(tracks: mapped);
  }

  /// Whether two queues hold the same tracks in the same order.
  static bool _sameTrackOrder(
    List<SpotubeTrackObject> a,
    List<SpotubeTrackObject> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  static bool _sameMedias(List<Media>? previous, List<Media> current) {
    if (previous == null) return false;
    if (identical(previous, current)) return true;
    if (previous.length != current.length) return false;
    for (var i = 0; i < current.length; i++) {
      if (!identical(previous[i], current[i])) return false;
    }
    return true;
  }

  @override
  build() {
    final subscriptions = [
      _player.playingStream.listen((playing) async {
        try {
          state = state.copyWith(
            playing: playing,
            // Sticky for the lifetime of the active track: the moment audio
            // starts, a later pause must show the play icon, not a spinner.
            hasStarted: state.hasStarted || playing,
          );

          _flagPersistDebouncer(
            () => _updatePlayerState(
              AudioPlayerStateTableCompanion(
                playing: Value(playing),
              ),
            ),
          );
        } catch (e, stack) {
          AppLogger.reportError(e, stack);
        }
      }),
      _player.loopModeStream.listen((loopMode) async {
        try {
          state = state.copyWith(loopMode: loopMode);

          _flagPersistDebouncer(
            () => _updatePlayerState(
              AudioPlayerStateTableCompanion(
                loopMode: Value(loopMode),
              ),
            ),
          );
        } catch (e, stack) {
          AppLogger.reportError(e, stack);
        }
      }),
      _player.shuffledStream.listen((shuffled) async {
        try {
          state = state.copyWith(shuffled: shuffled);

          _flagPersistDebouncer(
            () => _updatePlayerState(
              AudioPlayerStateTableCompanion(
                shuffled: Value(shuffled),
              ),
            ),
          );
        } catch (e, stack) {
          AppLogger.reportError(e, stack);
        }
      }),
      _player.playlistStream.listen((playlist) async {
        try {
          await onBackendPlaylist(playlist);
        } catch (e, stack) {
          AppLogger.reportError(e, stack);
        }
      }),
    ];

    // Blacklisting must reach the live queue: the blacklisted row used to
    // stay in the queue and keep playing, and it came back on the next
    // launch (the restore did not filter it either).
    ref.listen(blacklistedIdsProvider, (previous, next) {
      if (next.isEmpty) return;
      unawaited(
        removeBlacklistedTracks().catchError((Object error, StackTrace stack) {
          AppLogger.reportError(error, stack);
        }),
      );
    });

    // Fire-and-forget by design (see syncSavedState docs): restore must
    // not block provider creation, and failures degrade explicitly.
    unawaited(syncSavedState());

    ref.onDispose(() {
      for (final subscription in subscriptions) {
        subscription.cancel();
      }
      // Persist the latest debounced flag value. Dispose is synchronous so
      // this is fire-and-forget; failures route to AppLogger via the
      // debouncer's onError instead of the zone.
      _flagPersistDebouncer.flush();
    });

    return AudioPlayerState(
      loopMode: _player.loopMode,
      playing: _player.isPlaying,
      shuffled: _player.isShuffled,
      tracks: [],
      collections: [],
    );
  }

  // Collection related methods
  Future<void> addCollections(List<String> collectionIds) async {
    state = state.copyWith(collections: [
      ...state.collections,
      ...collectionIds,
    ]);

    await _updatePlayerState(
      AudioPlayerStateTableCompanion(
        collections: Value(state.collections),
      ),
    );
  }

  Future<void> addCollection(String collectionId) async {
    await addCollections([collectionId]);
  }

  Future<void> removeCollections(List<String> collectionIds) async {
    state = state.copyWith(
      collections: state.collections
          .where((element) => !collectionIds.contains(element))
          .toList(),
    );

    await _updatePlayerState(
      AudioPlayerStateTableCompanion(
        collections: Value(state.collections),
      ),
    );
  }

  Future<void> removeCollection(String collectionId) async {
    await removeCollections([collectionId]);
  }

  Future<void> addTracksAtFirst(
    Iterable<SpotubeTrackObject> tracks, {
    bool allowDuplicates = false,
  }) async {
    _assertAllowedTracks(tracks);
    if (state.tracks.length <= 1) {
      return addTracks(tracks);
    }

    final addableTracks = _blacklist
        .filter(tracks)
        .where(
          (track) =>
              allowDuplicates ||
              !state.tracks.any((element) => _compareTracks(element, track)),
        )
        .toList();
    if (addableTracks.isEmpty) return;

    final previousState = state;
    // "Play next" means *after the playing entry*, which is also where the
    // backend inserts. Prepending here made state.tracks and mpv disagree
    // about every index to the left of the cursor, so every later
    // jumpToTrack landed on the wrong row.
    final cursor = max(previousState.currentIndex, 0);
    state = state.copyWith(
      tracks: [
        ...previousState.tracks.take(cursor + 1),
        ...addableTracks,
        ...previousState.tracks.skip(cursor + 1),
      ],
    );

    // The generation this insert belongs to. A queue replacement that lands
    // mid-insert owns the queue; this insert must not keep writing into the
    // backend playlist the replacement is about to open.
    final epoch = _queueEpoch;

    // Indexes of inserted backend entries, for rollback if a mid-loop
    // insert fails (they are contiguous from insertBase onward, but
    // recording each index keeps the revert straightforward).
    final insertedIndexes = <int>[];
    var stale = false;
    _beginBulk();
    try {
      for (int i = 0; i < addableTracks.length; i++) {
        if (_queueEpoch != epoch) {
          stale = true;
          break;
        }
        final track = addableTracks.elementAt(i);
        if (track is! SpotubeLocalTrackObject) {
          await _awaitPlaybackServerPort();
          // Re-check after the await: a load can land while the port future
          // is pending.
          if (_queueEpoch != epoch) {
            stale = true;
            break;
          }
        }
        final insertAt = cursor + i + 1;

        await insertMediaIntoBackend(
          SpotubeMedia(track),
          insertAt,
        );
        insertedIndexes.add(insertAt);
      }
    } catch (_) {
      // Only roll back while this insert still owns the queue: after a
      // replacement the indexes belong to the new playlist, and removing
      // them would delete the new queue's entries.
      if (_queueEpoch == epoch) {
        await _rollbackBulkAdditions(insertedIndexes);
        state = previousState;
      }
      rethrow;
    } finally {
      _endBulk();
    }

    if (stale) {
      AppLogger.logEvent(
        '[playback] addTracksAtFirst: queue replaced mid-insert, dropped '
        '${addableTracks.length - insertedIndexes.length} tracks',
      );
      // The queue belongs to the replacement now; its own persist follows.
      return;
    }

    await _persistQueueState();
  }

  /// Removes backend entries that were added by a bulk op before it
  /// failed. Highest index first so earlier removals never shift the
  /// positions of later ones. Individual rollback failures are reported
  /// but never mask the original error.
  Future<void> _rollbackBulkAdditions(List<int> insertedIndexes) async {
    for (var i = insertedIndexes.length - 1; i >= 0; i--) {
      try {
        await removeMediaFromBackend(insertedIndexes[i]);
      } catch (e, stack) {
        AppLogger.reportError(e, stack);
      }
    }
  }

  /// Re-adds backend entries that a bulk removal deleted before it
  /// failed, in ascending order so positions rebuild correctly.
  Future<void> _rollbackBulkRemovals(
    List<({int index, SpotubeTrackObject track})> removed,
  ) async {
    for (final entry in removed..sort((a, b) => a.index.compareTo(b.index))) {
      if (entry.track is! SpotubeLocalTrackObject) {
        await _awaitPlaybackServerPort();
      }
      try {
        await insertMediaIntoBackend(SpotubeMedia(entry.track), entry.index);
      } catch (e, stack) {
        AppLogger.reportError(e, stack);
      }
    }
  }

  Future<void> addTrack(SpotubeTrackObject track) async {
    _assertAllowedTrack(track);

    if (_blacklist.contains(track)) return;
    if (state.tracks.any((element) => _compareTracks(element, track))) return;

    // A bulk mutation in flight means the backend and `state.tracks` do not
    // agree on the queue yet; appending now would put this entry at a
    // backend index that does not match its position in the state.
    await _awaitBulkIdle(const Duration(seconds: 3));

    final previousState = state;
    state = state.copyWith(
      tracks: [...state.tracks, track],
    );

    if (track is! SpotubeLocalTrackObject) {
      await _awaitPlaybackServerPort();
    }
    try {
      await _player.addTrack(SpotubeMedia(track).toMedia);
    } catch (_) {
      state = previousState;
      rethrow;
    }

    await _updatePlayerState(
      AudioPlayerStateTableCompanion(
        tracks: Value(state.tracks),
        currentIndex: Value(max(state.currentIndex, 0)),
      ),
    );
  }

  Future<void> addTracks(Iterable<SpotubeTrackObject> tracks) async {
    _assertAllowedTracks(tracks);

    // Note: unlike addTrack/addTracksAtFirst, duplicates are intentionally
    // allowed here (long-standing behavior); only the blacklist filters.
    final addableTracks = _blacklist.filter(tracks).toList();
    if (addableTracks.isEmpty) return;

    // A queue replacement (load/stop) bumps the epoch. This tail belongs to
    // the queue that was current when the append started; appending it into
    // the replacement put foreign tracks in the backend that `/stream`
    // could not resolve — mpv then skipped every one of them.
    final epoch = _queueEpoch;

    final previousState = state;
    state = state.copyWith(
      tracks: [...state.tracks, ...addableTracks],
    );

    // Appends land at the (pre-mutation) tail, growing one slot at a time.
    final baseIndex = previousState.tracks.length;
    final addedIndexes = <int>[];
    var stale = false;

    _beginBulk();
    try {
      for (final track in addableTracks) {
        if (_queueEpoch != epoch) {
          stale = true;
          break;
        }
        if (track is! SpotubeLocalTrackObject) {
          await _awaitPlaybackServerPort();
        }
        // Re-check after the await: a load can land while the port future
        // is pending and would otherwise get this entry appended to the new
        // playlist.
        if (_queueEpoch != epoch) {
          stale = true;
          break;
        }
        await addMediaToBackend(SpotubeMedia(track));
        addedIndexes.add(baseIndex + addedIndexes.length);
      }
    } catch (_) {
      // Only roll back while this append still owns the queue: after a
      // replacement the indexes belong to the new playlist, and removing
      // them would delete the new queue's entries.
      if (_queueEpoch == epoch) {
        await _rollbackBulkAdditions(addedIndexes);
        state = previousState;
      }
      rethrow;
    } finally {
      _endBulk();
    }

    if (stale) {
      AppLogger.logEvent(
        '[playback] addTracks: queue replaced mid-append, '
        'dropped ${addableTracks.length - addedIndexes.length} tail tracks',
      );
      // `state` now describes the replacement queue, not ours; the partial
      // backend appends were replaced by the load's `openPlaylist`.
      return;
    }

    await _persistQueueState();
  }

  Future<void> removeTrack(String trackId) async {
    // A bulk mutation in flight means the backend's indexes and
    // `state.tracks` disagree, so removing by the state's index removed the
    // wrong native entry (and left the removed one in the backend, invisible
    // to the UI). Wait for the bulk to settle, then index against the queue
    // the backend actually holds.
    await _awaitBulkIdle(const Duration(seconds: 3));

    final index = state.tracks.indexWhere((element) => element.id == trackId);

    if (index == -1) return;

    final previousState = state;
    state = state.copyWith(
      tracks: List.of(state.tracks)..removeAt(index),
    );

    try {
      // Through the backend seam, like every other removal: the native
      // player is not reachable in a test, and the bulk removal already
      // goes through it.
      await removeMediaFromBackend(index);
    } catch (_) {
      state = previousState;
      rethrow;
    }

    // The safe persist path: it re-reads the backend index (the native
    // truth — a removal ahead of the cursor shifts it) instead of keeping
    // the state's own index, which was one too high whenever the removal
    // happened in front of the cursor during a bulk mutation.
    await _persistQueueState();
  }

  Future<void> removeTracks(Iterable<String> trackIds) async {
    final ids = trackIds.toSet();
    if (ids.isEmpty) return;

    // Indexes are computed against the FULL pre-mutation queue (the old
    // code indexed the filtered subset, removing the wrong native tracks)
    // and applied highest-first so earlier removals never shift later ones.
    final indexesToRemove = state.tracks.indexed
        .where((entry) => ids.contains(entry.$2.id))
        .map((entry) => entry.$1)
        .toList()
      ..sort((a, b) => b.compareTo(a));
    if (indexesToRemove.isEmpty) return;

    final previousState = state;
    state = state.copyWith(
      tracks:
          state.tracks.where((element) => !ids.contains(element.id)).toList(),
    );

    // (index, track) pairs of what was actually removed from the backend,
    // so a mid-loop failure can re-insert exactly the same entries.
    final removedFromBackend = <({int index, SpotubeTrackObject track})>[];

    _beginBulk();
    try {
      for (final index in indexesToRemove) {
        await removeMediaFromBackend(index);
        removedFromBackend
            .add((index: index, track: previousState.tracks[index]));
      }
    } catch (_) {
      await _rollbackBulkRemovals(removedFromBackend);
      state = previousState;
      rethrow;
    } finally {
      _endBulk();
    }

    await _persistQueueState();
  }

  bool _compareTracks(SpotubeTrackObject a, SpotubeTrackObject b) {
    if (a.runtimeType != b.runtimeType) {
      return false;
    }

    return a is SpotubeLocalTrackObject && b is SpotubeLocalTrackObject
        ? a.path == b.path
        : a.id == b.id;
  }

  /// The queue-membership predicate: a local track matches a same-path local
  /// entry or a same-id remote entry; anything else matches by id. Kept equal
  /// to [AudioPlayerState.listContainsTrack] so "the queue has this row" and
  /// "jump to this row" can never disagree.
  bool _sameQueuedTrack(SpotubeTrackObject a, SpotubeTrackObject b) {
    if (a is SpotubeLocalTrackObject && b is SpotubeLocalTrackObject) {
      return a.path == b.path;
    }
    return a.id == b.id;
  }

  int _indexOfQueuedTrack(SpotubeTrackObject track) =>
      state.tracks.indexWhere((entry) => _sameQueuedTrack(entry, track));

  /// Serializes queue replacements: two taps seconds apart used to interleave
  /// at [_awaitPlaybackServerPort], leaving `state.tracks` describing one
  /// collection while the backend held another.
  ///
  /// Lazily started: chaining the first load onto an eager `Future.value()`
  /// added a microtask hop that widget tests (which own the fake clock) can
  /// leave pending forever, so the tap callback awaited a load that never ran.
  Future<void>? _loadChain;

  /// Replaces the queue with [tracks] and starts at [startAt] (or
  /// [initialIndex]).
  ///
  /// Returns whether the queue was actually replaced. False means the call
  /// was a no-op: the input was empty, every track was filtered out, the
  /// start row was filtered out, or a newer generation of the queue took
  /// over while this load was in flight. The previous queue is still in
  /// place in that case, so a caller that appends to the queue afterwards
  /// must check the result — appending to a queue that was never replaced
  /// glued another collection onto the one that was playing.
  Future<bool> load(
    List<SpotubeTrackObject> tracks, {
    int initialIndex = 0,
    bool autoPlay = false,
    SpotubeTrackObject? startAt,
  }) {
    Future<bool> run() => _load(
          tracks,
          initialIndex: initialIndex,
          autoPlay: autoPlay,
          startAt: startAt,
        );

    final previous = _loadChain;
    final result = previous == null ? run() : previous.then((_) => run());
    _loadChain =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  /// [startAt] wins over [initialIndex] and is resolved against the
  /// *filtered* queue by identity, never by the caller's row number: the
  /// blacklist and URI dedupe above can remove entries, and a positional
  /// index then starts on the next song — the "tapped song was skipped"
  /// report.
  Future<bool> _load(
    List<SpotubeTrackObject> tracks, {
    required int initialIndex,
    required bool autoPlay,
    SpotubeTrackObject? startAt,
  }) async {
    _assertAllowedTracks(tracks);

    final hasRemoteTracks = tracks.any(
      (track) => track is! SpotubeLocalTrackObject,
    );
    if (hasRemoteTracks) {
      await _awaitPlaybackServerPort();
    }

    // Keyed dedupe: same first-occurrence result as the nested scan, but
    // O(n) — a 2k-track load did ~n²/2 URI compares here before audio start.
    final medias = _blacklist
        .filter(tracks)
        .toList()
        .asMediaList()
        .uniqueByKey((media) => media.uri);

    if (medias.isEmpty) return false;

    final int safeInitialIndex;
    if (startAt != null) {
      final wanted = medias.indexWhere(
        (media) => _sameQueuedTrack(media.track, startAt),
      );
      if (wanted == -1) {
        // The tapped row was filtered out (blacklist, or it is not part of
        // this collection). Starting a neighbour would play a different song;
        // leaving the queue untouched makes the tap an honest no-op.
        AppLogger.logEvent(
          '[playback] load: start track filtered out id=${startAt.id} '
          'input=${tracks.length} kept=${medias.length}',
        );
        return false;
      }
      safeInitialIndex = wanted;
    } else {
      // A caller-supplied [initialIndex] may no longer be in range after the
      // filter and dedupe above. Clamp before indexing instead of throwing.
      safeInitialIndex = initialIndex.clamp(0, medias.length - 1);
    }

    // A queue replacement starts unshuffled. The shuffle was applied to the
    // queue that is being replaced, and mpv's shuffle also decides where
    // later entries land — so a queue that inherits it neither plays in the
    // published order nor plays the row the user tapped.
    await cancelShuffle();

    // Committed to replacing the queue from here on: invalidate background
    // appends, then let an in-flight one notice the new epoch and stop
    // *before* the playlist is replaced. Without the wait, an append already
    // awaiting its native `add` can land after `openPlaylist` and inject the
    // old collection into the new queue.
    //
    // This load's own generation. Every await below re-checks it: a stop, or
    // any other generation that took the queue meanwhile, owns the queue now
    // and this load must not overwrite it (it used to re-open the old
    // collection over the user's new one).
    final epoch = ++_queueEpoch;
    // The playlist is about to be replaced with medias built for the current
    // port, so a deferred rebuild of the *old* queue is obsolete; dropping it
    // keeps a second `openPlaylist` from racing this load.
    _rebindPending = false;
    await _awaitBulkIdle(const Duration(seconds: 3));
    if (_queueEpoch != epoch) {
      AppLogger.logEvent(
        '[playback] load: superseded before the playlist was opened',
      );
      return false;
    }

    // Giving the initial track a boost so MediaKit won't skip
    // because of timeout
    final intendedActiveTrack = medias[safeInitialIndex];
    if (intendedActiveTrack.track is! SpotubeLocalTrackObject) {
      ref.read(
        sourcedTrackProvider(
          intendedActiveTrack.track as SpotubeFullTrackObject,
        ).future,
      );
    }

    final previousState = state;
    state = state.copyWith(
      // These are filtered tracks as well
      tracks: medias.map((media) => media.track).toList(),
      currentIndex: safeInitialIndex,
      collections: [],
      hasStarted: false,
    );

    try {
      await openPlaylistOnBackend(
        medias,
        initialIndex: safeInitialIndex,
        autoPlay: autoPlay,
      );
    } catch (_) {
      // The backend rejected the new queue; the previously loaded
      // playlist (if any) is still what the player holds.
      state = previousState;
      rethrow;
    }

    if (_queueEpoch != epoch) {
      // A stop landed while the backend was opening the playlist. The stop
      // owns the queue and will clear the backend right after this load
      // settles, so this load must not persist its tracks over it.
      AppLogger.logEvent(
        '[playback] load: superseded while the playlist was opening',
      );
      return false;
    }

    await _updatePlayerState(
      AudioPlayerStateTableCompanion(
        tracks: Value(state.tracks),
        currentIndex: Value(max(state.currentIndex, 0)),
      ),
    );
    return true;
  }

  Future<void> swapActiveSource() async {
    if (state.tracks.isEmpty || state.activeTrack is! SpotubeFullTrackObject) {
      return;
    }

    final oldState = state;
    await _player.stop();

    await load(
      oldState.tracks,
      initialIndex: oldState.currentIndex,
      autoPlay: true,
    );
    state = state.copyWith(
      collections: oldState.collections,
      loopMode: oldState.loopMode,
      playing: oldState.playing,
      shuffled: false,
      hasStarted: oldState.hasStarted,
    );
    await _player.setLoopMode(oldState.loopMode);
    await _updatePlayerState(
      AudioPlayerStateTableCompanion(
        tracks: Value(state.tracks),
        currentIndex: Value(state.currentIndex),
        collections: Value(state.collections),
        loopMode: Value(state.loopMode),
        playing: Value(state.playing),
        shuffled: Value(state.shuffled),
      ),
    );
  }

  /// Jumps to [track] in the queue.
  ///
  /// Returns false when the row is not in the queue, or when the backend
  /// still lacks the entry (the background tail append publishes state
  /// before mpv has the media). Callers fall back to loading the collection
  /// rather than leaving a dead tap.
  Future<bool> jumpToTrack(SpotubeTrackObject track) async {
    // A bulk mutation in flight means the backend's indexes and
    // `state.tracks` disagree, so an index computed from the state can land
    // on a different entry in the backend. Wait for the bulk to settle
    // before computing the index.
    await _awaitBulkIdle(const Duration(seconds: 3));

    // No defensive copy: indexWhere never mutates, and cloning the whole
    // queue per jump costs O(queue) allocation on every seek.
    var index = _indexOfQueuedTrack(track);
    if (index == -1) {
      AppLogger.logEvent(
        '[playback] jump: track not in queue id=${track.id} '
        'queue=${state.tracks.length}',
      );
      return false;
    }

    if (index >= backendMedias.length) {
      // Writing an out-of-range playlist-pos makes mpv clamp to the last
      // entry — often the one already playing, which is why the row's
      // spinner cleared and nothing changed.
      await _awaitBulkIdle(const Duration(seconds: 3));
      index = _indexOfQueuedTrack(track);
      if (index == -1 || index >= backendMedias.length) {
        AppLogger.logEvent(
          '[playback] jump: backend has not reached the row id=${track.id} '
          'index=$index backend=${backendMedias.length} '
          'queue=${state.tracks.length}',
        );
        return false;
      }
    }

    await jumpToBackend(index);
    return true;
  }

  Future<void> moveTrack(int oldIndex, int newIndex) async {
    if (oldIndex == newIndex ||
        newIndex < 0 ||
        oldIndex < 0 ||
        newIndex > state.tracks.length - 1 ||
        oldIndex > state.tracks.length - 1) {
      return;
    }

    // A bulk mutation in flight means the backend's indexes and
    // `state.tracks` disagree. The playlist event that would carry the new
    // order into the state is dropped while a bulk op runs, so a move
    // issued during one silently reverted in the UI while mpv kept the new
    // order. Wait for the bulk to settle so the event is not dropped.
    await _awaitBulkIdle(const Duration(seconds: 3));

    await _player.moveTrack(oldIndex, newIndex);
  }

  Future<void> stop() async {
    // Bump the generation first: an in-flight load or append must notice and
    // stop touching the queue. The backend work below waits for the load
    // chain, so the two cannot interleave — otherwise the load re-opened
    // its playlist after the stop and the queue came back.
    _queueEpoch++;
    final pending = _loadChain;
    if (pending != null) {
      await pending.timeout(
        const Duration(seconds: 15),
        onTimeout: () {},
      );
    }
    state = state.copyWith(
      tracks: [],
      currentIndex: 0,
      collections: [],
      loopMode: PlaylistMode.none,
      playing: false,
      shuffled: false,
      hasStarted: false,
    );
    await _player.stop();
    await _updatePlayerState(
      AudioPlayerStateTableCompanion(
        tracks: Value(state.tracks),
        currentIndex: const Value(0),
        collections: const Value(<String>[]),
        loopMode: const Value(PlaylistMode.none),
        playing: const Value(false),
        shuffled: const Value(false),
      ),
    );
    ref.read(discordProvider.notifier).clear();
  }
}

/// Rebuilds the backend playlist when the playback server rebinds on a
/// different port. Queue URIs embed the port at [SpotubeMedia] construction,
/// so a `connectPort` edit — or the remembered random port losing to another
/// process — would otherwise leave every remote track pointing at a dead
/// socket until the user reloads the queue.
///
/// This lives outside [audioPlayerProvider] on purpose: subscribing inside
/// the notifier's `build` made the player depend on
/// `playbackServerPortProvider → serverProvider → serverRouterProvider`,
/// and the playback routes' `ref.read(audioPlayerProvider)` then closed a
/// provider cycle (`CircularDependencyError` on every `/stream` request).
/// Kept alive by a `listenManual` in `main.dart`.
final playbackServerPortRebindProvider = Provider<void>((ref) {
  var lastPort = 0;
  ref.listen(playbackServerPortProvider, (_, next) {
    final port = next.asData?.value;
    if (port == null) return;
    final stale = lastPort != 0 && port != lastPort;
    lastPort = port;
    if (!stale) return;
    unawaited(ref.read(audioPlayerProvider.notifier).rebindQueueMedia());
  });
});

final audioPlayerProvider =
    NotifierProvider<AudioPlayerNotifier, AudioPlayerState>(
  () => AudioPlayerNotifier(),
);
