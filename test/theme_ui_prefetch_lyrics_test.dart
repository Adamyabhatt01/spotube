// The theme `prefetchLyrics` verb: warms the lyrics cache for a row's item
// or for queue scopes (current / next / upcoming) so a theme can have the
// next track's lyrics ready before the queue flips — through the same
// single-flight, memoised resolution the lyrics page runs.

import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart' show PlaylistMode;
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/lyrics.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/modules/theme_ui/theme_ui_action.dart';
import 'package:spotube/modules/theme_ui/theme_ui_action_dispatcher.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/database/database.dart';
import 'package:spotube/provider/lyrics/synced.dart';
import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/services/lyrics/lyrics_provider.dart';

SpotubeFullTrackObject _track(String id) {
  return SpotubeFullTrackObject(
    id: id,
    name: 'Track $id',
    externalUri: 'http://example.test/$id',
    artists: [
      SpotubeSimpleArtistObject(
        id: 'a$id',
        name: 'Artist $id',
        externalUri: 'http://example.test/a$id',
      ),
    ],
    album: SpotubeSimpleAlbumObject(
      id: 'al$id',
      name: 'Album $id',
      externalUri: 'http://example.test/al$id',
      artists: const [],
      albumType: SpotubeAlbumType.album,
    ),
    durationMs: 180000,
    isrc: 'ISRC$id',
    explicit: false,
  );
}

class _CountingLyrics implements LyricsProvider {
  final Map<String, int> callsById = {};

  @override
  String get id => 'counting';

  @override
  Future<SubtitleSimple> fetchLyrics(SpotubeFullTrackObject track) async {
    callsById[track.id] = (callsById[track.id] ?? 0) + 1;
    return SubtitleSimple(
      uri: Uri.parse('http://example.test/lyrics'),
      name: track.name,
      lyrics: [
        LyricSlice(text: 'hello', time: const Duration(seconds: 4)),
      ],
      rating: 100,
      provider: id,
    );
  }
}

class _StubPlayer extends AudioPlayerNotifier {
  _StubPlayer(this.tracks);

  final List<SpotubeTrackObject> tracks;

  @override
  AudioPlayerState build() => AudioPlayerState(
        playing: true,
        loopMode: PlaylistMode.none,
        shuffled: false,
        collections: const [],
        currentIndex: 0,
        tracks: tracks,
        hasStarted: true,
      );
}

void main() {
  AppLogger.initialize(false);

  final t1 = _track('t1');
  final t2 = _track('t2');
  final t3 = _track('t3');

  late AppDatabase database;
  late _CountingLyrics lyrics;

  setUp(() async {
    clearLyricsFetchState();
    lyrics = _CountingLyrics();
    database = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    clearLyricsFetchState();
    await database.close();
  });

  Future<({ProviderContainer container, BuildContext context})> pumpHarness(
    WidgetTester tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        lyricsProvidersProvider.overrideWithValue([lyrics]),
        audioPlayerProvider.overrideWith(() => _StubPlayer([t1, t2, t3])),
      ],
    );
    addTearDown(container.dispose);

    late BuildContext context;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return (container: container, context: context);
  }

  test('prefetchLyrics is a host-known verb', () {
    expect(ThemeUiAction.knownTypes, contains('prefetchLyrics'));
    expect(
      ThemeUiAction.tryParse({'type': 'prefetchLyrics'})?.type,
      'prefetchLyrics',
    );
  });

  testWidgets('an item argument warms exactly that track', (tester) async {
    final h = await pumpHarness(tester);

    await dispatchThemeUiAction(
      h.context,
      h.container,
      ThemeUiAction('prefetchLyrics', {'item': t2}),
    );

    expect(lyrics.callsById, {'t2': 1});
    final rows = await database.select(database.lyricsTable).get();
    expect(rows.single.trackId, 't2');
  });

  testWidgets('scope next warms only the upcoming track', (tester) async {
    final h = await pumpHarness(tester);

    await dispatchThemeUiAction(
      h.context,
      h.container,
      const ThemeUiAction('prefetchLyrics', {'scope': 'next'}),
    );

    expect(lyrics.callsById, {'t2': 1});
  });

  testWidgets('no scope warms current and next', (tester) async {
    final h = await pumpHarness(tester);

    await dispatchThemeUiAction(
      h.context,
      h.container,
      const ThemeUiAction('prefetchLyrics'),
    );

    expect(lyrics.callsById, {'t1': 1, 't2': 1});
  });

  testWidgets('scope upcoming is clamped to the queue that exists',
      (tester) async {
    final h = await pumpHarness(tester);

    await dispatchThemeUiAction(
      h.context,
      h.container,
      const ThemeUiAction('prefetchLyrics', {'scope': 'upcoming', 'count': 99}),
    );

    expect(lyrics.callsById, {'t2': 1, 't3': 1});
  });
}
