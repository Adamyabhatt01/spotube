import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/lyrics.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/database/database.dart';
import 'package:spotube/provider/dio/dio_provider.dart';
import 'package:spotube/services/kv_store/kv_store.dart';
import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/services/lyrics/better_lyrics_provider.dart';
import 'package:spotube/services/lyrics/lrclib_provider.dart';
import 'package:spotube/services/lyrics/lyrics_provider.dart';

/// Built-in lyric sources, in priority order.
///
/// A provider (rather than a mutable services-side registry) so the chain is
/// scoped to the container: tests override it instead of clearing and
/// repopulating process-wide state, and app startup no longer has to register
/// anything.
final lyricsProvidersProvider = Provider<List<LyricsProvider>>(
  (ref) {
    final dio = ref.read(appDioProvider);
    return [
      LRCLibLyricsProvider(dio),
      BetterLyricsLyricsProvider(dio),
    ];
  },
);

/// Resolutions currently running, keyed by track id.
///
/// Two family instances for the same track (different track objects, same id)
/// share one fetch instead of doubling the provider chain. Entries remove
/// themselves on completion, so the map holds only live work.
final Map<String, Future<SubtitleSimple>> _lyricsInFlight = {};

/// Tracks whose providers all missed recently, mapped to when the miss was
/// recorded. A miss is stable ("no lyrics" rarely becomes lyrics), so a
/// revisit within [_lyricsMissTtl] skips the whole provider chain — the way
/// HTTP clients cache 404s. Bounded; the oldest entry goes first.
final Map<String, DateTime> _lyricsMisses = {};

/// How long a recorded miss suppresses refetching.
const _lyricsMissTtl = Duration(hours: 24);

/// Cap on remembered misses, so pathological browsing cannot grow the map
/// without bound.
const _maxLyricsMisses = 200;

@visibleForTesting
bool isFreshLyricsMiss(String trackId) {
  final recordedAt = _lyricsMisses[trackId];
  if (recordedAt == null) return false;
  if (DateTime.now().difference(recordedAt) > _lyricsMissTtl) {
    _lyricsMisses.remove(trackId);
    return false;
  }
  return true;
}

void _recordLyricsMiss(String trackId) {
  _lyricsMisses[trackId] = DateTime.now();
  while (_lyricsMisses.length > _maxLyricsMisses) {
    _lyricsMisses.remove(_lyricsMisses.keys.first);
  }
}

/// Tracks with a plain (unsynced) cache row whose upgrade to synced lyrics
/// was already attempted recently, mapped to when the attempt completed.
///
/// A plain row is a *partial* hit, not a final answer: the next load is
/// allowed one upgrade attempt through the provider chain, and this memo
/// keeps that attempt from re-running on every revisit of a track that
/// genuinely has no synced version anywhere. Bounded like the miss cache.
final Map<String, DateTime> _lyricsUpgradeAttempts = {};

/// How long a completed upgrade attempt suppresses the next one.
const _lyricsUpgradeTtl = Duration(hours: 24);

/// Cap on remembered upgrade attempts.
const _maxLyricsUpgradeAttempts = 200;

@visibleForTesting
bool isFreshLyricsUpgradeAttempt(String trackId) {
  final recordedAt = _lyricsUpgradeAttempts[trackId];
  if (recordedAt == null) return false;
  if (DateTime.now().difference(recordedAt) > _lyricsUpgradeTtl) {
    _lyricsUpgradeAttempts.remove(trackId);
    return false;
  }
  return true;
}

void _recordLyricsUpgradeAttempt(String trackId) {
  _lyricsUpgradeAttempts[trackId] = DateTime.now();
  while (_lyricsUpgradeAttempts.length > _maxLyricsUpgradeAttempts) {
    _lyricsUpgradeAttempts.remove(_lyricsUpgradeAttempts.keys.first);
  }
}

/// Clears the miss and upgrade-attempt memos for one track, so an explicit
/// retry (the lyrics page's retry button, a theme's `prefetchLyrics`
/// action) re-runs the whole provider chain instead of serving the memo.
///
/// This deliberately does not touch the database cache: a track with
/// cached synced lyrics still serves those, and a track with cached plain
/// lyrics gets exactly one new upgrade attempt on the next load.
void clearLyricsRetryState(String trackId) {
  _lyricsMisses.remove(trackId);
  _lyricsUpgradeAttempts.remove(trackId);
}

/// Clears the miss, upgrade-attempt and in-flight maps. Test-only: static
/// lyric state would otherwise leak between cases.
@visibleForTesting
void clearLyricsFetchState() {
  _lyricsMisses.clear();
  _lyricsUpgradeAttempts.clear();
  _lyricsInFlight.clear();
  debugLyricsCascadeBudget = lyricsCascadeBudget;
}

/// Wall-clock ceiling for the whole provider cascade (all providers
/// combined). Each provider already bounds its own HTTP (LRCLib 10 s receive,
/// Better Lyrics 8 s, both on the shared client 15 s connect): two sequential misses
/// on a degraded network could otherwise block the lyrics build for ~60 s.
/// 30 s never fires on a healthy network (each provider answers in ~1 s) and
/// on timeout the held plain fallback still wins over a miss.
const lyricsCascadeBudget = Duration(seconds: 30);

/// The budget the cascade actually races. Identical to
/// [lyricsCascadeBudget] in production; tests shrink it through
/// [clearLyricsFetchState]'s reset rather than waiting out 30 s.
@visibleForTesting
Duration debugLyricsCascadeBudget = lyricsCascadeBudget;

/// Expected "this track has no lyrics" outcome, as opposed to a provider
/// failure. The UI renders both as the no-lyrics state, but only a real
/// failure deserves a stack trace in the on-device log: instrumentals and
/// local files are the common case, not an error.
class LyricsUnavailableException implements Exception {
  final String message;

  const LyricsUnavailableException([this.message = "Unable to find lyrics"]);

  @override
  String toString() => message;
}

class SyncedLyricsNotifier
    extends FamilyAsyncNotifier<SubtitleSimple, SpotubeTrackObject?> {
  @override
  FutureOr<SubtitleSimple> build(track) {
    if (track == null) return _load(null);
    final running = _lyricsInFlight[track.id];
    if (running != null) return running;
    final future = _load(track);
    _lyricsInFlight[track.id] = future;
    _releaseWhenDone(track.id, future);
    return future;
  }

  /// Removes a finished resolution from [_lyricsInFlight].
  ///
  /// Both handlers swallow (the entry removal is the whole result), so this
  /// telemetric future always completes cleanly: a `whenComplete` here would
  /// rethrow a failed resolution into an unobserved future and surface it as
  /// an unhandled zone error.
  void _releaseWhenDone(String trackId, Future<SubtitleSimple> future) {
    future.then(
      (_) {
        if (identical(_lyricsInFlight[trackId], future)) {
          _lyricsInFlight.remove(trackId);
        }
      },
      onError: (_) {
        if (identical(_lyricsInFlight[trackId], future)) {
          _lyricsInFlight.remove(trackId);
        }
      },
    );
  }

  Future<SubtitleSimple> _load(SpotubeTrackObject? track) async {
    try {
      final database = ref.watch(databaseProvider);

      if (track == null) {
        throw const LyricsUnavailableException("No track currently");
      }

      // `trackId` has no unique index (the primary key is an autoincrement
      // id), so a track can legitimately have several rows. Read them all and
      // keep the best: getSingleOrNull() throws on the second row, which used
      // to break that track's lyrics permanently.
      final rows = await (database.select(database.lyricsTable)
            ..where((tbl) => tbl.trackId.equals(track.id)))
          .get();
      final cached = _bestCachedRow(rows);

      // A cached row only counts if it says something. Blank answers used to
      // be stored and then treated as a hit forever.
      final fromCache = cached != null && cached.hasContent ? cached : null;
      var lyrics = fromCache;

      // A recent miss short-circuits the whole chain: no provider, no HTTP.
      if (lyrics == null &&
          track is SpotubeFullTrackObject &&
          isFreshLyricsMiss(track.id)) {
        throw const LyricsUnavailableException();
      }

      // A cached plain row is a partial hit, not a final answer. Serving it
      // without asking the providers again — the old behaviour — stranded
      // every track whose first fetch happened to land a plain answer (or
      // whose synced source was briefly down) on plain lyrics forever: the
      // chain below only ran when the cache was empty, so a synced upgrade
      // could never arrive. A plain row earns one upgrade attempt per
      // [_lyricsUpgradeTtl]; a synced row is final and never re-fetched.
      final hasPlainCache = fromCache != null && !fromCache.isSynced;
      final upgradeSuppressed =
          hasPlainCache && isFreshLyricsUpgradeAttempt(track.id);
      var cascadeTimedOut = false;

      if (track is SpotubeFullTrackObject &&
          (fromCache == null || (hasPlainCache && !upgradeSuppressed))) {
        // Only online tracks have provider-backed lyrics; local files have
        // none to fetch. Try each provider in priority order, isolating
        // failures so one broken source cannot prevent later providers.
        // The whole cascade races a single budget so two sequential stalls
        // cannot block the build for a minute.
        SubtitleSimple? plainFallback;
        SubtitleSimple? syncedWinner;
        final providers = ref.read(lyricsProvidersProvider);
        try {
          syncedWinner = await (() async {
            for (final provider in providers) {
              try {
                final candidate = await provider.fetchLyrics(track);
                if (!candidate.hasContent) continue;
                if (candidate.isSynced) return candidate;
                // Timestamps beat no timestamps, so an unsynced answer is
                // held while the remaining providers get a chance to beat it.
                plainFallback ??= candidate;
              } catch (e, stackTrace) {
                AppLogger.reportError(
                  e,
                  stackTrace,
                  'lyrics provider ${provider.id}',
                );
              }
            }
            return null;
          })()
              .timeout(debugLyricsCascadeBudget);
        } on TimeoutException catch (e, stackTrace) {
          cascadeTimedOut = true;
          AppLogger.reportError(
            e,
            stackTrace,
            'lyrics cascade budget $debugLyricsCascadeBudget',
          );
        }
        if (syncedWinner != null) {
          lyrics = syncedWinner;
        } else if (fromCache == null) {
          lyrics = plainFallback;
        }
        // With a plain cache row and no synced winner, `lyrics` still holds
        // the cached plain answer — a completed upgrade attempt that found
        // nothing new must not turn a readable panel into an error.
        if (!cascadeTimedOut && hasPlainCache && syncedWinner == null) {
          _recordLyricsUpgradeAttempt(track.id);
        }
      }

      if (lyrics == null || !lyrics.hasContent) {
        // Reachable only for a real track (a null track throws above), so
        // the miss is always attributable to this id. A cascade that ran
        // out of budget says nothing about whether lyrics exist — recording
        // it as a miss would suppress retries for a day after one slow
        // network — so only a completed cascade records one.
        if (!cascadeTimedOut) {
          _recordLyricsMiss(track.id);
        }
        throw const LyricsUnavailableException();
      }

      // A successful answer (fresh or upgraded) retires any recorded miss;
      // a synced answer also retires the upgrade memo, since synced cache
      // rows never trigger an upgrade attempt again.
      _lyricsMisses.remove(track.id);
      if (lyrics.isSynced) {
        _lyricsUpgradeAttempts.remove(track.id);
      }

      final shouldWrite = fromCache == null ||
          (lyrics.hasContent && lyrics.isSynced && !fromCache.isSynced);
      if (shouldWrite) {
        // Replace rather than append, so a track never accumulates rows that
        // the read above then has to arbitrate between. One transaction, so a
        // kill between the two statements can never leave the track with no
        // cached lyrics at all (the blob is re-fetched instead of lost).
        final toCache = lyrics;
        await database.transaction(() async {
          await (database.delete(database.lyricsTable)
                ..where((tbl) => tbl.trackId.equals(track.id)))
              .go();
          await database.into(database.lyricsTable).insert(
                LyricsTableCompanion.insert(
                  trackId: track.id,
                  data: toCache,
                ),
              );
        });
      }

      return lyrics;
    } catch (e, stackTrace) {
      // A miss is an expected answer. Reporting it writes a full stack trace
      // to the Android log file for every instrumental/local track; the UI
      // already renders the dedicated no-lyrics state from the AsyncError.
      if (e is! LyricsUnavailableException) {
        AppLogger.reportError(e, stackTrace);
      }
      rethrow;
    }
  }

  /// Newest row that has readable text, preferring one with real timestamps;
  /// falling back to the newest row at all so an empty cache still reads as
  /// empty rather than missing.
  SubtitleSimple? _bestCachedRow(List<LyricsTableData> rows) {
    if (rows.isEmpty) return null;

    final sorted = [...rows]..sort((a, b) => b.id.compareTo(a.id));
    SubtitleSimple? best;
    int bestScore(SubtitleSimple? s) {
      if (s == null) return -1;
      return (s.hasContent ? 2 : 0) + (s.isSynced ? 1 : 0);
    }

    for (final row in sorted) {
      if (bestScore(row.data) > bestScore(best)) best = row.data;
    }
    return best;
  }
}

/// The `read` capability [prefetchLyrics] needs, satisfied by both a
/// `ProviderContainer` (the theme action dispatcher) and a `WidgetRef`
/// (theme bindings, the lyrics page) via their `.read` tear-offs.
typedef LyricsReader = T Function<T>(ProviderListenable<T> provider);

/// Warms the lyrics cache for [track] without any widget subscribing.
///
/// Reading the family's future starts (or joins, via the single-flight map)
/// the same resolution the lyrics page would run — cache first, then the
/// provider chain — and leaves the result in `lyrics_table`, so the track
/// opens with lyrics already on screen when it is played. Every failure,
/// including the expected "this track has no lyrics", resolves to `null`:
/// prefetching is best-effort by definition and must never surface an error
/// for a track nobody has opened yet.
///
/// This is the host API behind the theme `prefetchLyrics` action and the
/// next-track warm in the theme bindings: a theme (or the host itself) can
/// ask for the upcoming track's lyrics while the current one is still
/// playing. It respects the miss and upgrade-attempt memos, so warming a
/// track that is known to have no (or no synced) lyrics costs no network.
/// Forcing a re-check is [clearLyricsRetryState]'s job, not prefetch's.
Future<SubtitleSimple?> prefetchLyrics(
  LyricsReader read,
  SpotubeTrackObject? track,
) async {
  if (track == null) return null;
  try {
    return await read(syncedLyricsProvider(track).future);
  } catch (_) {
    return null;
  }
}

/// Warms lyrics for several tracks, at most [concurrency] resolutions at a
/// time, de-duplicated by track id and skipping nulls.
///
/// Sequential batches of [concurrency]: each resolution is already
/// budget-bounded (see [lyricsCascadeBudget]) and single-flighted, so
/// parallelising further would only multiply concurrent stalls.
Future<void> prefetchLyricsForTracks(
  LyricsReader read,
  Iterable<SpotubeTrackObject?> tracks, {
  int concurrency = 3,
}) async {
  final seen = <String>{};
  final queue = <SpotubeTrackObject>[];
  for (final track in tracks) {
    if (track == null || !seen.add(track.id)) continue;
    queue.add(track);
  }
  final width = concurrency < 1 ? 1 : concurrency;
  for (var start = 0; start < queue.length; start += width) {
    final batch = queue.skip(start).take(width);
    await Future.wait(batch.map((track) => prefetchLyrics(read, track)));
  }
}

/// Session-wide default lyric offset in seconds, used for tracks without a
/// saved per-track offset (see [lyricsOffsetsProvider]).
final syncedLyricsDelayProvider = StateProvider<int>((ref) => 0);

/// Per-track lyric offsets in milliseconds, persisted across restarts.
///
/// Positive means the lyrics are shown later: the line is highlighted when
/// playback reaches its timestamp plus the offset. That is the correction for
/// lyrics that run ahead of the audio (the common case when the played source
/// is a different edit of the song than the one the timeline was authored
/// for).
final lyricsOffsetsProvider =
    NotifierProvider<LyricsOffsets, Map<String, int>>(LyricsOffsets.new);

class LyricsOffsets extends Notifier<Map<String, int>> {
  @override
  Map<String, int> build() => KVStoreService.lyricsOffsets();

  /// Saves [milliseconds] for [trackId]; zero clears the entry so the track
  /// falls back to the global default again.
  void set(String trackId, int milliseconds) {
    final next = {...state};
    if (milliseconds == 0) {
      next.remove(trackId);
    } else {
      next[trackId] = milliseconds;
    }
    state = next;
    unawaited(KVStoreService.setLyricsOffset(trackId, milliseconds));
  }
}

/// Milliseconds to shift the lyric clock for [trackId]: its saved offset when
/// one exists, the global default otherwise.
int lyricOffsetMs({
  required Map<String, int> perTrack,
  required int globalSeconds,
  required String? trackId,
}) {
  final saved = trackId == null ? null : perTrack[trackId];
  return saved ?? globalSeconds * 1000;
}

final syncedLyricsProvider = AsyncNotifierProviderFamily<SyncedLyricsNotifier,
    SubtitleSimple, SpotubeTrackObject?>(
  () => SyncedLyricsNotifier(),
);
