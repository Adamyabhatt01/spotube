// The lyric highlight: the active line follows the raw position stream and
// the user's offset is applied with the documented sign (positive = lyrics
// later, i.e. the timeline is sampled behind the playback clock).

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/lyrics.dart';
import 'package:spotube/modules/lyrics/use_synced_lyrics.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/lyrics/synced.dart';
import 'package:spotube/services/audio_player/audio_player_port.dart' as port;

class _FakePort implements port.AudioPlayerPort {
  _FakePort({this.currentPosition = Duration.zero});

  Duration currentPosition;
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

class _HighlightProbe extends HookConsumerWidget {
  const _HighlightProbe(this.lyrics, this.offsetMs);

  final List<LyricSlice> lyrics;
  final int offsetMs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = useSyncedLyrics(ref, lyrics, offsetMs);
    return Text('$index', textDirection: TextDirection.ltr);
  }
}

void main() {
  final lyrics = [
    LyricSlice(time: const Duration(seconds: 5), text: 'one'),
    LyricSlice(time: const Duration(seconds: 10), text: 'two'),
    LyricSlice(time: const Duration(seconds: 20), text: 'three'),
  ];

  Future<void> emit(
    WidgetTester tester,
    _FakePort player,
    Duration position,
  ) async {
    player.emit(position);
    // One pump delivers the stream event (and the setState it triggers), the
    // next rebuilds the probe.
    await tester.pump();
    await tester.pump();
  }

  Future<_FakePort> pumpProbe(
    WidgetTester tester,
    int offsetMs, {
    Duration start = Duration.zero,
  }) async {
    final player = _FakePort(currentPosition: start);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [audioPlayerPortProvider.overrideWithValue(player)],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: _HighlightProbe(lyrics, offsetMs),
        ),
      ),
    );
    return player;
  }

  testWidgets('the active line follows the position stream', (tester) async {
    final player = await pumpProbe(tester, 0);
    expect(find.text('-1'), findsOneWidget);

    await emit(tester, player, const Duration(seconds: 6));
    expect(find.text('0'), findsOneWidget);

    await emit(tester, player, const Duration(seconds: 12));
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('the current position is evaluated on mount', (tester) async {
    await pumpProbe(tester, 0, start: const Duration(seconds: 11));
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('a positive offset delays the lyrics', (tester) async {
    final player = await pumpProbe(tester, 2000);
    // 6 s of audio is 4 s on the lyric timeline: before the first line.
    await emit(tester, player, const Duration(seconds: 6));
    expect(find.text('-1'), findsOneWidget);
    // The first line becomes active at 7 s.
    await emit(tester, player, const Duration(seconds: 7));
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('a negative offset advances the lyrics', (tester) async {
    final player = await pumpProbe(tester, -2000);
    // 8 s of audio is 10 s on the lyric timeline: the second line.
    await emit(tester, player, const Duration(seconds: 8));
    expect(find.text('1'), findsOneWidget);
  });

  test('saved track offsets are keyed by track and zero clears', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(lyricsOffsetsProvider), isEmpty);
    container.read(lyricsOffsetsProvider.notifier).set('track-a', 250);
    container.read(lyricsOffsetsProvider.notifier).set('track-b', -100);
    expect(
      container.read(lyricsOffsetsProvider),
      {'track-a': 250, 'track-b': -100},
    );

    container.read(lyricsOffsetsProvider.notifier).set('track-a', 0);
    expect(container.read(lyricsOffsetsProvider), {'track-b': -100});
  });
}
