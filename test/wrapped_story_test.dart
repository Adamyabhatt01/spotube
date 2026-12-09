// Wrapped motion/story behaviour: counters finish at the formatted
// value, reduced motion renders final values immediately, the ranked
// list expands, the listening clock selection is readable as text, and
// the story navigates by controls and keyboard without overflowing a
// phone-sized surface.

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/l10n/generated/app_localizations.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_story.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_ui.dart';
import 'package:spotube/provider/history/wrapped.dart';

Widget _app(Widget child) {
  return ProviderScope(
    child: ShadcnApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      home: AppLayout(
        tokens: const ThemeTokens(),
        radii: const ThemeRadius(),
        layout: const ThemeLayout(),
        child: Scaffold(child: child),
      ),
    ),
  );
}

WrappedSummary _summary({int totalEvents = 500}) {
  return WrappedSummary(
    totalEvents: totalEvents,
    countedStreams: 400,
    spotify30Streams: 380,
    distinctTracks: 320,
    distinctArtists: 140,
    distinctAlbums: 90,
    totalListenedMs: 120000000,
    totalListenedMsEstimated: 120000000,
    skippedEarly: 10,
    completed: 90,
    activeDays: 120,
    longestSessionMs: 0,
    firstListenMs: null,
    lastListenMs: null,
  );
}

const _palette = [
  ui.Color(0xFF6366F1),
  ui.Color(0xFF2563EB),
  ui.Color(0xFFD97706),
  ui.Color(0xFFDC2626),
  ui.Color(0xFF0F766E),
  ui.Color(0xFF9333EA),
];

void main() {
  test('longest streak counts consecutive days', () {
    expect(
      wrappedLongestStreak(
        ['2026-01-01', '2026-01-02', '2026-01-04', '2026-01-05', '2026-01-06'],
      ),
      3,
    );
    expect(wrappedLongestStreak(const []), 0);
    expect(
      wrappedLongestStreak(['2026-01-02', '2026-01-02', '2026-01-03']),
      2,
    );
  });

  test('duration formats hours and minutes', () {
    expect(wrappedDuration(0), '0m');
    expect(wrappedDuration(47 * 60000), '47m');
    expect(wrappedDuration(3 * 3600000), '3h');
    expect(wrappedDuration(3 * 3600000 + 12 * 60000), '3h 12m');
  });

  testWidgets('animated count settles on the formatted value', (tester) async {
    await tester.pumpWidget(
      _app(
        AnimatedWrappedCount(
          value: 12480,
          format: wrappedCount,
          builder: (text) => Text(text),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(wrappedCount(12480)), findsOneWidget);
  });

  testWidgets('reduced motion renders the final count immediately',
      (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: AnimatedWrappedCount(
              value: 1500,
              format: wrappedCount,
              builder: (text) => Text(text),
            ),
          ),
        ),
      ),
    );
    // No settling pump: the first frame is already final.
    expect(find.text(wrappedCount(1500)), findsOneWidget);
  });

  testWidgets('ranked section expands from Show all', (tester) async {
    final items = [
      for (var i = 0; i < 7; i++)
        WrappedRankItem(
          title: 'Track $i',
          metric: '${70 - i * 10} plays',
          progress: (7 - i) / 7,
        ),
    ];
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: WrappedRankedSection(
            title: 'Top songs',
            emptyLabel: 'No listening recorded yet.',
            accent: _palette[0],
            items: items,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Collapsed shows ranks 1-5 (Track 0-4); Track 5 is hidden.
    expect(find.text('Track 5'), findsNothing);

    await tester.tap(find.text('Show all (7)'));
    await tester.pumpAndSettle();
    expect(find.text('Track 6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('listening clock selection is readable and steppable',
      (tester) async {
    await tester.pumpWidget(
      _app(
        WrappedListeningClock(
          playsByHour: [for (var h = 0; h < 24; h++) h == 14 ? 10 : 1],
          listenedMsByHour: [for (var h = 0; h < 24; h++) 300000],
          accent: _palette[4],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('14:00'), findsWidgets);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pump();
    expect(find.textContaining('15:00'), findsWidgets);
  });

  testWidgets('story navigates chapters and finishes on the poster',
      (tester) async {
    tester.view.physicalSize = const ui.Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var closed = false;
    await tester.pumpWidget(
      _app(
        WrappedStory(
          year: 2026,
          summary: _summary(),
          tracks: const [
            (
              trackId: 't1',
              trackName: 'Top Song',
              artistNames: '["Top Artist"]',
              imageUrl: null,
              plays: 42,
              listenedMs: 6000000,
            ),
          ],
          artists: const [
            (
              artistId: 'a1',
              artistName: 'Top Artist',
              plays: 30,
              listenedMs: 9000000,
            ),
          ],
          albums: const [
            (
              albumId: 'al1',
              albumName: 'Top Album',
              imageUrl: null,
              plays: 25,
              listenedMs: 8000000,
            ),
          ],
          clock: [
            for (var h = 0; h < 24; h++)
              (hour: h, plays: h == 14 ? 9 : 1, listenedMs: 60000),
          ],
          bestMonth: const [
            (month: '2026-03', listenedMs: 3000000, plays: 20),
          ],
          palette: _palette,
          onClose: () => closed = true,
          onShowRecap: () {},
          onOpenRadio: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('SPOTUBE WRAPPED • 2026'), findsOneWidget);
    expect(find.text('your year, on repeat'), findsOneWidget);
    expect(tester.takeException(), isNull);

    Future<void> next() async {
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await next();
    expect(find.textContaining('You went looking.'), findsOneWidget);

    // Breadth -> Song -> Artist -> Album -> Clock -> Habits -> Finale.
    for (var i = 0; i < 6; i++) {
      await next();
    }
    expect(find.text("that's a wrap"), findsOneWidget);
    expect(find.text('See full recap'), findsOneWidget);
    expect(find.text('Save this poster'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Replay returns to the intro; keyboard then advances again.
    // (Finale content taller than a phone viewport scrolls first.)
    await tester.scrollUntilVisible(find.text('Replay story'), 100);
    await tester.tap(find.text('Replay story'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('SPOTUBE WRAPPED • 2026'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('You went looking.'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(closed, isTrue);
  });

  testWidgets('countdown steps down to number one', (tester) async {
    tester.view.physicalSize = const ui.Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        WrappedStory(
          year: 2026,
          summary: _summary(),
          tracks: const [
            (
              trackId: 't1',
              trackName: 'Song One',
              artistNames: '["A"]',
              imageUrl: null,
              plays: 50,
              listenedMs: 6000000,
            ),
            (
              trackId: 't2',
              trackName: 'Song Two',
              artistNames: '["A"]',
              imageUrl: null,
              plays: 40,
              listenedMs: 5000000,
            ),
            (
              trackId: 't3',
              trackName: 'Song Three',
              artistNames: '["A"]',
              imageUrl: null,
              plays: 30,
              listenedMs: 4000000,
            ),
            (
              trackId: 't4',
              trackName: 'Song Four',
              artistNames: '["A"]',
              imageUrl: null,
              plays: 20,
              listenedMs: 3000000,
            ),
            (
              trackId: 't5',
              trackName: 'Song Five',
              artistNames: '["A"]',
              imageUrl: null,
              plays: 10,
              listenedMs: 2000000,
            ),
          ],
          artists: const [],
          albums: const [],
          clock: const [],
          bestMonth: const [],
          palette: _palette,
          onClose: () {},
          onShowRecap: () {},
          onOpenRadio: () {},
        ),
      ),
    );
    await tester.pump();

    // Intro -> Breadth -> Countdown.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('#5'), findsOneWidget);
    expect(find.text('Song Five'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.text('#4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty story offers the previous year', (tester) async {
    var wentPrevious = false;
    await tester.pumpWidget(
      _app(
        WrappedStory(
          year: 2026,
          summary: _summary(totalEvents: 0),
          tracks: const [],
          artists: const [],
          albums: const [],
          clock: const [],
          bestMonth: const [],
          palette: _palette,
          onClose: () {},
          onShowRecap: () {},
          onOpenRadio: () {},
          onPreviousYear: () => wentPrevious = true,
        ),
      ),
    );
    await tester.pump();
    expect(
        find.textContaining('No listening recorded in 2026'), findsOneWidget);

    await tester.tap(find.text('Try 2025 instead'));
    await tester.pump();
    expect(wentPrevious, isTrue);
  });

  testWidgets('desktop window stages the story as a 9:16 card', (tester) async {
    tester.view.physicalSize = const ui.Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        WrappedStory(
          year: 2026,
          summary: _summary(),
          tracks: const [],
          artists: const [],
          albums: const [],
          clock: const [],
          bestMonth: const [],
          palette: _palette,
          onClose: () {},
          onShowRecap: () {},
          onOpenRadio: () {},
        ),
      ),
    );
    await tester.pump();

    final frame = find.byKey(const ValueKey('wrapped-story-frame'));
    expect(frame, findsOneWidget);
    final size = tester.getSize(frame);
    expect(size.width / size.height, closeTo(9 / 16, 0.001));
    // Centered on the dark stage.
    final center = tester.getCenter(frame);
    expect(center.dx, closeTo(640, 1));
    expect(center.dy, closeTo(400, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion keeps the story from autoplaying',
      (tester) async {
    tester.view.physicalSize = const ui.Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: WrappedStory(
              year: 2026,
              summary: _summary(),
              tracks: const [],
              artists: const [],
              albums: const [],
              clock: const [],
              bestMonth: const [],
              palette: _palette,
              onClose: () {},
              onShowRecap: () {},
              onOpenRadio: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('your year, on repeat'), findsOneWidget);

    // Long past every chapter's autoplay duration: still on the first page.
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('your year, on repeat'), findsOneWidget);
  });

  testWidgets('bookends, longest session and streak chapters render',
      (tester) async {
    tester.view.physicalSize = const ui.Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        WrappedStory(
          year: 2026,
          summary: _summary(),
          tracks: const [
            (
              trackId: 't1',
              trackName: 'Top Song',
              artistNames: '["Top Artist"]',
              imageUrl: null,
              plays: 42,
              listenedMs: 6000000,
            ),
          ],
          artists: const [
            (
              artistId: 'a1',
              artistName: 'Top Artist',
              plays: 30,
              listenedMs: 9000000,
            ),
          ],
          albums: const [
            (
              albumId: 'al1',
              albumName: 'Top Album',
              imageUrl: null,
              plays: 25,
              listenedMs: 8000000,
            ),
          ],
          clock: const [],
          bestMonth: const [
            (month: '2026-03', listenedMs: 3000000, plays: 20),
          ],
          firstListen: (
            trackName: 'First Song',
            artistNames: '["A"]',
            imageUrl: null,
            atMs: DateTime(2026, 1, 4).millisecondsSinceEpoch,
          ),
          lastListen: (
            trackName: 'Last Song',
            artistNames: '["B"]',
            imageUrl: null,
            atMs: DateTime(2026, 12, 30).millisecondsSinceEpoch,
          ),
          longestSession: (
            listenedMs: 3 * 3600000 + 12 * 60000,
            plays: 42,
            startedAtMs: DateTime(2026, 7, 9).millisecondsSinceEpoch,
          ),
          streak: 12,
          palette: _palette,
          onClose: () {},
          onShowRecap: () {},
          onOpenRadio: () {},
        ),
      ),
    );
    await tester.pump();

    Future<void> next() async {
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    // Intro -> Breadth -> Bookends.
    await next();
    await next();
    expect(find.text('THE BOOKENDS'), findsOneWidget);
    expect(find.text('First Song'), findsOneWidget);
    expect(find.text('Last Song'), findsOneWidget);
    expect(find.textContaining('January 2026'), findsOneWidget);

    // Bookends -> Song -> Artist -> Album -> Longest session.
    for (var i = 0; i < 4; i++) {
      await next();
    }
    expect(find.text('ONE LONG STRETCH'), findsOneWidget);
    expect(find.text('3h 12m'), findsOneWidget);

    // Longest session -> Habits (streak).
    await next();
    expect(find.textContaining('12 days in a row'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
