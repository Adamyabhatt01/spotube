// The aside's lyrics panel is the same SyncedLyrics widget as the lyrics page,
// mounted without controls inside a narrow, short box. These tests pin the two
// things the panel must get right there: the highlighted line follows the raw
// position stream, and the saved per-track offset is applied with the
// documented sign.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart' show MediaKit, PlaylistMode;
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/l10n/generated/app_localizations.dart';
import 'package:spotube/models/lyrics.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/pages/lyrics/synced_lyrics.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/lyrics/synced.dart';
import 'package:spotube/services/audio_player/audio_player_port.dart' as port;

final _track = SpotubeFullTrackObject(
  id: 'aside-lyrics-track',
  name: 'Aside Track',
  externalUri: 'https://example.test/track/aside-lyrics-track',
  artists: [
    SpotubeSimpleArtistObject(
      id: 'aside-artist',
      name: 'Aside Artist',
      externalUri: 'https://example.test/artist/aside-artist',
    ),
  ],
  album: SpotubeSimpleAlbumObject(
    id: 'aside-album',
    name: 'Aside Album',
    externalUri: 'https://example.test/album/aside-album',
    artists: const [],
    albumType: SpotubeAlbumType.album,
    images: const [],
  ),
  durationMs: 180000,
  isrc: 'USFIXTURE000002',
  explicit: false,
);

final _lyrics = SubtitleSimple(
  uri: Uri.parse('https://example.test/aside.lrc'),
  name: 'Aside lyrics',
  rating: 100,
  provider: 'fixture',
  lyrics: [
    LyricSlice(time: const Duration(seconds: 5), text: 'one'),
    LyricSlice(time: const Duration(seconds: 10), text: 'two'),
    LyricSlice(time: const Duration(seconds: 20), text: 'three'),
  ],
);

class _StubPlayer extends AudioPlayerNotifier {
  @override
  AudioPlayerState build() => AudioPlayerState(
        playing: false,
        loopMode: PlaylistMode.none,
        shuffled: false,
        collections: const [],
        currentIndex: 0,
        tracks: [_track],
        hasStarted: true,
      );
}

class _AnsweredLyrics extends SyncedLyricsNotifier {
  @override
  Future<SubtitleSimple> build(SpotubeTrackObject? track) async => _lyrics;
}

class _SavedOffsets extends LyricsOffsets {
  @override
  Map<String, int> build() => const {_trackId: 2000};
}

const _trackId = 'aside-lyrics-track';

class _FakePort implements port.AudioPlayerPort {
  Duration currentPosition = Duration.zero;
  final _positions = StreamController<Duration>.broadcast();

  @override
  Duration get position => currentPosition;

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  void emit(Duration position) {
    currentPosition = position;
    _positions.add(position);
  }
}

String? _highlightedLine(WidgetTester tester) {
  final styles = find.descendant(
    of: find.byType(SyncedLyrics),
    matching: find.byType(AnimatedDefaultTextStyle),
  );
  for (final style in tester.widgetList<AnimatedDefaultTextStyle>(styles)) {
    if (style.style.fontWeight != FontWeight.w500) continue;
    final text = find.descendant(
      of: find.byWidget(style),
      matching: find.byType(Text),
    );
    return tester.widget<Text>(text).data;
  }
  return null;
}

Future<_FakePort> _pumpAside(
  WidgetTester tester, {
  Map<String, int> offsets = const {},
}) async {
  final player = _FakePort();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        audioPlayerProvider.overrideWith(_StubPlayer.new),
        audioPlayerPortProvider.overrideWithValue(player),
        syncedLyricsProvider.overrideWith(_AnsweredLyrics.new),
        if (offsets.isNotEmpty)
          lyricsOffsetsProvider.overrideWith(_SavedOffsets.new),
      ],
      child: const ShadcnApp(
        localizationsDelegates: [AppLocalizations.delegate],
        supportedLocales: [Locale('en')],
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 340,
            height: 400,
            child: SyncedLyrics(
              hasArtwork: false,
              isModal: true,
              controls: {},
              defaultTextZoom: 72,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return player;
}

Future<void> _emit(
  WidgetTester tester,
  _FakePort player,
  Duration position,
) async {
  player.emit(position);
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    MediaKit.ensureInitialized();
  });

  testWidgets('the highlighted line follows the position in a 340px panel',
      (tester) async {
    tester.view.physicalSize = const Size(340, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = await _pumpAside(tester);
    expect(_highlightedLine(tester), isNull);

    await _emit(tester, player, const Duration(seconds: 6));
    expect(_highlightedLine(tester), 'one');

    await _emit(tester, player, const Duration(seconds: 12));
    expect(_highlightedLine(tester), 'two');
  });

  testWidgets('a saved track offset delays the highlighted line',
      (tester) async {
    tester.view.physicalSize = const Size(340, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = await _pumpAside(tester, offsets: {_trackId: 2000});
    // 11 s of audio is 9 s on the lyric timeline: still the first line.
    await _emit(tester, player, const Duration(seconds: 11));
    expect(_highlightedLine(tester), 'one');

    // Without the offset this position would already be on 'two'.
    await _emit(tester, player, const Duration(seconds: 13));
    expect(_highlightedLine(tester), 'two');
  });
}
