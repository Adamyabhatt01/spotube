// Efficiency rules for the lyrics fetch path:
// the User-Agent is read once per process, misses suppress refetching,
// concurrent resolutions of one track share a single fetch, and large
// documents parse off the calling isolate.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/lyrics.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/database/database.dart';
import 'package:spotube/provider/lyrics/synced.dart';
import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/services/lyrics/better_lyrics_provider.dart';
import 'package:spotube/services/lyrics/lrclib_provider.dart';
import 'package:spotube/services/lyrics/lyrics_provider.dart';

class _CountingProvider implements LyricsProvider {
  _CountingProvider(this.id, this.result, [this.delay = Duration.zero]);

  @override
  final String id;
  final List<LyricSlice>? result;
  final Duration delay;
  int calls = 0;

  @override
  Future<SubtitleSimple> fetchLyrics(SpotubeFullTrackObject track) async {
    calls++;
    await Future<void>.delayed(delay);
    if (result == null) throw StateError('broken: $id');
    return SubtitleSimple(
      uri: Uri.parse('http://example.test'),
      name: track.name,
      lyrics: result!,
      rating: 100,
      provider: id,
    );
  }
}

SpotubeFullTrackObject _track(String id) {
  return SpotubeFullTrackObject(
    id: id,
    name: 'Test $id',
    externalUri: 'http://example.test/$id',
    artists: [
      SpotubeSimpleArtistObject(
        id: 'a1',
        name: 'Artist',
        externalUri: 'http://example.test/a1',
      ),
    ],
    album: SpotubeSimpleAlbumObject(
      id: 'al1',
      name: 'Album',
      externalUri: 'http://example.test/al1',
      artists: const [],
      albumType: SpotubeAlbumType.album,
    ),
    durationMs: 180000,
    isrc: 'ISRC$id',
    explicit: false,
  );
}

/// Drives one resolution to completion, rethrowing the notifier error.
Future<SubtitleSimple> _resolve(
  ProviderContainer container,
  SpotubeFullTrackObject track,
) async {
  final sub = container.listen(syncedLyricsProvider(track), (_, __) {});
  try {
    for (var i = 0; i < 500 && sub.read().isLoading; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    return sub.read().requireValue;
  } finally {
    sub.close();
  }
}

/// Like [_resolve] but polls on a real clock, for resolutions whose
/// providers answer slowly enough that zero-delay spins would give up
/// before the answer (or the cascade timeout) lands.
Future<SubtitleSimple> _resolveSettled(
  ProviderContainer container,
  SpotubeFullTrackObject track,
) async {
  final sub = container.listen(syncedLyricsProvider(track), (_, __) {});
  try {
    for (var i = 0; i < 600 && sub.read().isLoading; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return sub.read().requireValue;
  } finally {
    sub.close();
  }
}

late List<LyricsProvider> testProviders;

void main() {
  AppLogger.initialize(false);

  late AppDatabase database;

  setUp(() async {
    testProviders = [];
    clearLyricsFetchState();
    debugOverrideLyricsUserAgent(null);
    database = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    clearLyricsFetchState();
    debugOverrideLyricsUserAgent(null);
    await database.close();
  });

  ProviderContainer newContainer() {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        lyricsProvidersProvider.overrideWithValue(testProviders),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('user agent', () {
    test('read once per process, shared by every fetch', () async {
      var reads = 0;
      debugOverrideLyricsUserAgent(() async {
        reads++;
        return 'test-agent';
      });

      expect(await lyricsUserAgent(), 'test-agent');
      expect(await lyricsUserAgent(), 'test-agent');
      expect(await lyricsUserAgent(), 'test-agent');
      expect(reads, 1, reason: 'one platform read per process, not per track');
    });
  });

  group('miss cache', () {
    test('a repeated miss costs zero provider calls', () async {
      final broken = _CountingProvider('broken', null);
      final empty = _CountingProvider('empty', const []);
      testProviders.addAll([broken, empty]);
      final track = _track('miss-1');

      await expectLater(_resolve(newContainer(), track), throwsException);
      expect(broken.calls, 1);
      expect(empty.calls, 1);

      // Fresh container, same track: the recorded miss short-circuits the
      // whole chain before any provider runs.
      await expectLater(_resolve(newContainer(), track), throwsException);
      expect(broken.calls, 1, reason: 'miss must suppress refetching');
      expect(empty.calls, 1, reason: 'miss must suppress refetching');
    });

    test('a miss for one track does not suppress another', () async {
      testProviders.add(_CountingProvider('broken', null));

      await expectLater(
        _resolve(newContainer(), _track('miss-a')),
        throwsException,
      );

      final ok = _CountingProvider(
        'ok',
        [LyricSlice(text: 'hello', time: Duration.zero)],
      );
      testProviders.add(ok);
      final state = await _resolve(newContainer(), _track('miss-b'));
      expect(state.provider, 'ok');
      expect(ok.calls, 1);
    });
  });

  group('single-flight', () {
    test('two concurrent resolutions share one fetch', () async {
      final slow = _CountingProvider(
        'slow',
        [LyricSlice(text: 'hello', time: Duration.zero)],
        const Duration(milliseconds: 50),
      );
      testProviders.add(slow);
      final track = _track('shared-1');

      final first = newContainer();
      final second = newContainer();
      final sub1 = first.listen(syncedLyricsProvider(track), (_, __) {});
      final sub2 = second.listen(syncedLyricsProvider(track), (_, __) {});
      try {
        for (var i = 0;
            i < 200 && (sub1.read().isLoading || sub2.read().isLoading);
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(sub1.read().requireValue.provider, 'slow');
        expect(sub2.read().requireValue.provider, 'slow');
      } finally {
        sub1.close();
        sub2.close();
      }
      expect(slow.calls, 1,
          reason: 'concurrent resolutions of one track share the fetch');
    });
  });

  group('isolate parsing', () {
    test('large LRC document parses identically off the main isolate',
        () async {
      const line = '[00:01.00] hello world, this is a lyric line\n';
      const repeats = 20000 ~/ line.length + 1;
      final raw = List.filled(repeats, line).join();
      // Must exceed the isolate-parse threshold (16 KiB) to exercise the
      // compute() path rather than the inline one.
      expect(raw.length, greaterThan(16384));

      final parsed = await parseLrcDocument(raw);
      expect(parsed, isNotNull);
      expect(parsed!.length, repeats);
      expect(parsed.first.text, 'hello world, this is a lyric line');
    });

    test('small documents keep the inline result', () async {
      const raw = '[00:01.00] hello\n[00:05.00] world\n';
      final parsed = await parseLrcDocument(raw);
      expect(parsed?.map((s) => s.text).toList(), ['hello', 'world']);
    });

    test('a malformed line does not cost the whole document', () async {
      // The strict parser throws on the whole file for this; the lenient
      // salvage keeps the readable lines instead of falling back to plain.
      const raw = '[00:01.00] hello\n[xx:yy] broken\n[00:05.250] world\n';
      final parsed = await parseLrcDocument(raw);
      expect(parsed?.map((s) => s.text).toList(), ['hello', 'world']);
      expect(parsed?.last.time, const Duration(seconds: 5, milliseconds: 250));
    });

    test('a single-line document still parses as synced', () async {
      final parsed = await parseLrcDocument('[00:02.00] only line');
      expect(parsed, hasLength(1));
      expect(parsed!.single.text, 'only line');
      expect(parsed.single.time, const Duration(seconds: 2));
    });

    test('the [offset:] tag shifts the timeline', () async {
      const raw = '[offset:500]\n[00:01.00] hello\n[00:05.00] world\n';
      final parsed = await parseLrcDocument(raw);
      expect(parsed, hasLength(2));
      expect(parsed![0].time, const Duration(milliseconds: 1500));
      expect(parsed[1].time, const Duration(milliseconds: 5500));
    });

    test('a negative offset is clamped at zero', () async {
      const raw = '[offset:-2000]\n[00:01.00] hello\n[00:05.00] world\n';
      final parsed = await parseLrcDocument(raw);
      expect(parsed![0].time, Duration.zero);
      expect(parsed[1].time, const Duration(seconds: 3));
    });

    test('the lenient salvage path honors [offset:] too', () async {
      const raw = '[offset:1000]\n[00:01.00] hello\n[xx:yy] broken\n'
          '[00:05.25] world\n';
      final parsed = await parseLrcDocument(raw);
      expect(parsed?.map((s) => s.text).toList(), ['hello', 'world']);
      expect(parsed![0].time, const Duration(seconds: 2));
      expect(parsed[1].time, const Duration(seconds: 6, milliseconds: 250));
    });

    test('out-of-order documents are sorted for the highlight', () async {
      const raw = '[00:10.00] later\n[00:02.00] earlier\n';
      final parsed = await parseLrcDocument(raw);
      expect(parsed?.map((s) => s.text).toList(), ['earlier', 'later']);
      expect(parsed![0].time, const Duration(seconds: 2));
    });

    test('large TTML document parses identically off the main isolate',
        () async {
      const line =
          '<p begin="00:01.000">hello world, this is a lyric line</p>\n';
      const repeats = 20000 ~/ line.length + 1;
      final raw = List.filled(repeats, line).join();

      final parsed = await parseTtmlDocument(raw);
      expect(parsed.length, repeats);
      expect(parsed.first.text, 'hello world, this is a lyric line');
    });
  });

  group('cascade timeout', () {
    test('a timed-out cascade is not recorded as a miss', () async {
      final slow = _CountingProvider(
        'slow',
        [LyricSlice(text: 'hello', time: const Duration(seconds: 4))],
        const Duration(milliseconds: 200),
      );
      testProviders.add(slow);
      final track = _track('timeout-1');
      debugLyricsCascadeBudget = const Duration(milliseconds: 50);

      await expectLater(
        _resolveSettled(newContainer(), track),
        throwsException,
      );
      expect(slow.calls, 1);
      expect(isFreshLyricsMiss(track.id), isFalse,
          reason: 'one slow network must not suppress retries for a day');

      // With the real budget restored the very next load succeeds.
      debugLyricsCascadeBudget = lyricsCascadeBudget;
      final state = await _resolveSettled(newContainer(), track);
      expect(state.provider, 'slow');
      expect(slow.calls, 2);
    });
  });

  group('prefetch', () {
    test('prefetchLyrics warms the cache without a subscriber', () async {
      final ok = _CountingProvider(
        'ok',
        [LyricSlice(text: 'hello', time: const Duration(seconds: 4))],
      );
      testProviders.add(ok);
      final track = _track('prefetch-1');
      final container = newContainer();

      final warmed = await prefetchLyrics(container.read, track);
      expect(warmed?.provider, 'ok');
      expect(ok.calls, 1);

      // The warm result is the cached result: a later subscriber pays no
      // further provider call.
      final state = await _resolve(newContainer(), track);
      expect(state.provider, 'ok');
      expect(ok.calls, 1);
    });

    test('prefetchLyricsForTracks de-duplicates and skips nulls', () async {
      final ok = _CountingProvider(
        'ok',
        [LyricSlice(text: 'hello', time: Duration.zero)],
      );
      testProviders.add(ok);
      final track = _track('prefetch-2');

      await prefetchLyricsForTracks(newContainer().read, [track, null, track]);

      expect(ok.calls, 1, reason: 'the same track is warmed once');
    });

    test('prefetching a lyric-less track resolves null, never throws',
        () async {
      final empty = _CountingProvider('empty', const []);
      testProviders.add(empty);
      final track = _track('prefetch-3');

      expect(await prefetchLyrics(newContainer().read, track), isNull);
      expect(empty.calls, 1);

      // The completed miss is memoised, so a second prefetch is free.
      expect(await prefetchLyrics(newContainer().read, track), isNull);
      expect(empty.calls, 1);

      expect(await prefetchLyrics(newContainer().read, null), isNull);
      expect(empty.calls, 1);
    });
  });
}
