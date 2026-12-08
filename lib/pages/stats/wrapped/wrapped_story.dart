import 'dart:async' show Timer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/assets.gen.dart';
import 'package:spotube/components/image/universal_image.dart';
import 'package:spotube/modules/theme_ui/theme_ui_host.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_art.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_ui.dart';
import 'package:spotube/provider/history/wrapped.dart';
import 'package:spotube/provider/metadata_plugin/artist/artist.dart';
import 'package:spotube/services/theme_ui/artwork_palette.dart';
import 'package:spotube/services/theme_ui/artwork_palette_provider.dart';
import 'package:spotube/utils/theme_converter.dart';

/// The result of a story run: the year the reader ended on, plus whether
/// they asked to jump to Radio Wrapped from the finale.
typedef WrappedStoryResult = ({int year, bool openRadio});

/// Opens the story as a full-window stage above the app shell.
///
/// The route sits on the root navigator, so the sidebar, titlebar and bottom
/// navigation disappear without the story pretending to be another tab. The
/// reader's year is returned on close so the recap follows them.
Future<WrappedStoryResult?> showWrappedStory(
  BuildContext context, {
  required int year,
}) {
  return Navigator.of(context, rootNavigator: true).push<WrappedStoryResult>(
    PageRouteBuilder(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => WrappedStoryPage(initialYear: year),
      transitionsBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.985, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

/// Data host for [showWrappedStory]. It owns the year switch so the empty
/// chapter's "Try 2025 instead" works inside the story, and it watches the
/// same local-only providers as the recap.
class WrappedStoryPage extends HookConsumerWidget {
  final int initialYear;

  const WrappedStoryPage({super.key, required this.initialYear});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final year = useState<int>(initialYear);
    final window = WrappedWindow.calendarYear(year.value);
    final scheme = Theme.of(context).colorScheme;

    final summary = ref.watch(wrappedSummaryProvider(window));
    final topTracks = ref.watch(wrappedTopTracksProvider(window));
    final topArtists = ref.watch(wrappedTopArtistsProvider(window));
    final topAlbums = ref.watch(wrappedTopAlbumsProvider(window));
    final clock = ref.watch(wrappedListeningClockProvider(window));
    final bestMonth = ref.watch(wrappedBestMonthProvider(window));
    final firstLast = ref.watch(wrappedFirstLastProvider(window));
    final longestSession = ref.watch(wrappedLongestSessionProvider(window));
    final listeningDays = ref.watch(wrappedListeningDaysProvider(window));
    final earliestYear = ref.watch(wrappedEarliestYearProvider);

    final palette = ThemeConverter.chartPalette(
      primary: scheme.primary,
      secondary: scheme.secondary,
      accent: scheme.accent,
      destructive: scheme.destructive,
      brightness: scheme.brightness,
    );

    final artists = topArtists.asData?.value ?? const <WrappedTopArtist>[];
    String? artistImage(String artistId) {
      if (artistId == 'unknown') return null;
      final artist =
          ref.watch(metadataPluginArtistProvider(artistId)).asData?.value;
      final images = artist?.images;
      if (images == null || images.isEmpty) return null;
      final sorted = [...images]
        ..sort((a, b) => (a.width ?? 0).compareTo(b.width ?? 0));
      return sorted.last.url;
    }

    final tracks = topTracks.asData?.value ?? const <WrappedTopTrack>[];
    final albums = topAlbums.asData?.value ?? const <WrappedTopAlbum>[];
    final moments = firstLast.asData?.value;
    final days = listeningDays.asData?.value ?? const <WrappedDay>[];
    final earliest = earliestYear.asData?.value ?? year.value;

    void close({bool radio = false}) => Navigator.of(context)
        .pop<WrappedStoryResult>((year: year.value, openRadio: radio));

    final s = summary.asData?.value;
    if (summary.isLoading && s == null) {
      return ThemePageContent(
        slot: 'stats.wrapped.content',
        scroll: false,
        bindings: const {},
        fallback: _StoryLoading(
          year: year.value,
          onClose: close,
        ),
      );
    }

    final story = WrappedStory(
      year: year.value,
      summary: s,
      tracks: tracks,
      artists: artists,
      topArtistImageUrl: artists.isNotEmpty
          ? artistImage(artists.first.artistId)
          : null,
      albums: albums,
      clock: clock.asData?.value ?? const <WrappedClockBucket>[],
      bestMonth: bestMonth.asData?.value ??
          const <({String month, int listenedMs, int plays})>[],
      firstListen: moments?.first,
      lastListen: moments?.last,
      longestSession: longestSession.asData?.value,
      streak: wrappedLongestStreak(days.map((d) => d.date)),
      palette: palette,
      onClose: close,
      onShowRecap: close,
      onOpenRadio: () => close(radio: true),
      onPreviousYear:
          year.value > earliest ? () => year.value = year.value - 1 : null,
    );

    return ThemePageContent(
      slot: 'stats.wrapped.content',
      scroll: false,
      bindings: const {},
      fallback: story,
    );
  }
}

class _StoryLoading extends StatelessWidget {
  final int year;
  final VoidCallback onClose;

  const _StoryLoading({required this.year, required this.onClose});

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFFF4F1E8);
    return ColoredBox(
      color: const Color(0xFF111111),
      child: Stack(
        children: [
          const Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: WrappedGrainPainter(ink: ink, seed: 31, specks: 700),
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'turning the pages…',
                  style: wrappedScript(size: 38, color: ink),
                ),
                const Gap(10),
                Text(
                  'SPOTUBE WRAPPED • $year',
                  style: wrappedMono(
                    size: 10,
                    color: ink.withValues(alpha: 0.7),
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              child: Semantics(
                label: 'Close story',
                button: true,
                child: IconButton.ghost(
                  icon: const Icon(Icons.close, size: 22, color: ink),
                  onPressed: onClose,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One story chapter plus the art direction it asks for.
typedef _StoryChapter = ({
  Widget child,
  Color from,
  Color to,
  bool interactive,
  int seconds,
  String? backgroundImageUrl,
  WrappedSceneKind scene,
  bool circularImage,
  String label,
});

String _shareDetail(int plays, int listenedMs, int totalMs) {
  final share = totalMs > 0 ? (listenedMs / totalMs * 100).round() : 0;
  final shareText = share >= 1 ? ' · $share% of your listening' : '';
  return '$plays plays · ${wrappedMinutes(listenedMs)}m$shareText';
}

/// Printed-label voice: bundled mono, used for eyebrows/facts so the
/// story reads like a well-set poster, not an app dashboard.
Widget _mono(
  String text,
  Color color, {
  double size = 11,
  FontWeight weight = FontWeight.w600,
  double letterSpacing = 1.6,
  double height = 1.2,
  TextAlign? textAlign,
}) {
  return Text(
    text,
    textAlign: textAlign,
    style: wrappedMono(
      size: size,
      color: color,
      weight: weight,
      letterSpacing: letterSpacing,
      height: height,
    ),
  );
}

/// Handwritten voice: the bundled Cookie script, used sparingly for
/// marginalia — the bits a person would scribble on the poster.
Widget _script(
  String text,
  Color color, {
  double size = 32,
  TextAlign? textAlign,
}) {
  return Text(
    text,
    textAlign: textAlign,
    style: wrappedScript(size: size, color: color),
  );
}

class WrappedStory extends HookConsumerWidget {
  final int year;
  final WrappedSummary? summary;
  final List<WrappedTopTrack> tracks;
  final List<WrappedTopArtist> artists;
  final String? topArtistImageUrl;
  final List<WrappedTopAlbum> albums;
  final List<WrappedClockBucket> clock;
  final List<({String month, int listenedMs, int plays})> bestMonth;
  final WrappedMoment? firstListen;
  final WrappedMoment? lastListen;
  final WrappedLongestSession? longestSession;
  final int streak;
  final List<Color> palette;
  final VoidCallback onClose;
  final VoidCallback onShowRecap;
  final VoidCallback onOpenRadio;
  final VoidCallback? onPreviousYear;

  const WrappedStory({
    super.key,
    required this.year,
    required this.summary,
    required this.tracks,
    required this.artists,
    this.topArtistImageUrl,
    required this.albums,
    required this.clock,
    required this.bestMonth,
    this.firstListen,
    this.lastListen,
    this.longestSession,
    this.streak = 0,
    required this.palette,
    required this.onClose,
    required this.onShowRecap,
    required this.onOpenRadio,
    this.onPreviousYear,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final chapterIndex = useState<int>(0);
    final playing = useState<bool>(!disableAnimations);
    final direction = useState<int>(1);

    // Cover-sampled colours for the cover chapters. Extraction is cached
    // and downscaled (see artwork_palette.dart); until a palette lands,
    // the theme chart palette carries the chapter.
    final paletteCache = ref.watch(themeUiPaletteCacheProvider);
    final coverPalettes = useState<Map<String, ArtworkPalette>>({});
    final coverUrls = <String>{
      if (tracks.isNotEmpty && tracks.first.imageUrl != null)
        tracks.first.imageUrl!,
      if (topArtistImageUrl != null) topArtistImageUrl!,
      if (albums.isNotEmpty && albums.first.imageUrl != null)
        albums.first.imageUrl!,
      if (firstListen?.imageUrl != null) firstListen!.imageUrl!,
      if (lastListen?.imageUrl != null) lastListen!.imageUrl!,
    }.toList();
    final coverKey = coverUrls.join('\n');
    useEffect(() {
      var cancelled = false;
      for (final url in coverUrls) {
        paletteCache.load(url).then((palette) {
          if (cancelled || palette == null) return;
          coverPalettes.value = {...coverPalettes.value, url: palette};
        });
      }
      return () => cancelled = true;
    }, [coverKey]);

    final chapters = _buildChapters(
      palettes: coverPalettes.value,
      onReplay: () {
        direction.value = -1;
        chapterIndex.value = 0;
        playing.value = true;
      },
    );
    final safeIndex = chapters.isEmpty
        ? 0
        : math.min(chapterIndex.value, chapters.length - 1);
    final current = chapters[safeIndex];
    final ink = wrappedInkOnPair(current.from, current.to);

    void next() {
      playing.value = false;
      direction.value = 1;
      if (safeIndex < chapters.length - 1) {
        chapterIndex.value = safeIndex + 1;
      }
    }

    void prev() {
      playing.value = false;
      direction.value = -1;
      if (safeIndex > 0) chapterIndex.value = safeIndex - 1;
    }

    void togglePlay() {
      if (!playing.value && safeIndex >= chapters.length - 1) {
        direction.value = -1;
        chapterIndex.value = 0;
        playing.value = true;
      } else {
        playing.value = !playing.value;
      }
    }

    // Autoplay: one timer per chapter, cancelled by any interaction
    // (interactions flip `playing` off, which re-runs this effect).
    useEffect(() {
      if (!playing.value || disableAnimations || chapters.isEmpty) {
        return null;
      }
      final timer = Timer(Duration(seconds: current.seconds), () {
        if (safeIndex < chapters.length - 1) {
          direction.value = 1;
          chapterIndex.value = safeIndex + 1;
        } else {
          playing.value = false;
        }
      });
      return timer.cancel;
    }, [
      safeIndex,
      playing.value,
      chapters.length,
      current.seconds,
      disableAnimations,
    ]);

    Widget frame(double width, double height) {
      return _StoryFrame(
        key: const ValueKey('wrapped-story-frame'),
        width: width,
        height: height,
        chapter: current,
        chapterIndex: safeIndex,
        chapterCount: chapters.length,
        chapters: chapters,
        ink: ink,
        playing: playing.value,
        disableAnimations: disableAnimations,
        direction: direction.value,
        onNext: next,
        onPrev: prev,
        onTogglePlay: togglePlay,
        onClose: onClose,
      );
    }

    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          next();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          prev();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          onClose();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onHorizontalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity < -300) {
            next();
          } else if (velocity > 300) {
            prev();
          }
        },
        child: LayoutBuilder(
          builder: (context, viewport) {
            // On a desktop-sized window the story becomes a printed card
            // on a dark stage, like a record sleeve on a table. Phones and
            // short windows stay edge-to-edge.
            final staged = viewport.maxWidth >= 960 &&
                viewport.maxHeight >= 620 &&
                viewport.maxWidth > viewport.maxHeight * 0.85;
            if (!staged) {
              return frame(viewport.maxWidth, viewport.maxHeight);
            }
            final cardHeight = math.min(viewport.maxHeight - 28, 900.0);
            final cardWidth = cardHeight * 9 / 16;
            return ColoredBox(
              color: const Color(0xFF0C0B0D),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: 0.55,
                        child: WrappedScene(
                          kind: current.scene,
                          from: current.from,
                          to: current.to,
                          ink: ink,
                          imageUrl: current.backgroundImageUrl,
                          circularImage: current.circularImage,
                          seed: safeIndex + 3,
                          showScrim: false,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: 1.1,
                          colors: [
                            const Color(0xFF000000).withValues(alpha: 0.08),
                            const Color(0xFF000000).withValues(alpha: 0.68),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: SizedBox(
                      width: cardWidth,
                      height: cardHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF000000)
                                  .withValues(alpha: 0.55),
                              blurRadius: 48,
                              offset: const Offset(0, 22),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: frame(cardWidth, cardHeight),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  List<_StoryChapter> _buildChapters({
    required Map<String, ArtworkPalette> palettes,
    required VoidCallback onReplay,
  }) {
    Color c(int i) => palette[i % palette.length];

    ({Color from, Color to}) pairFor(String? url, int a, int b) {
      final sampled = url == null ? null : palettes[url];
      if (sampled == null) return (from: c(a), to: c(b));
      return (from: sampled.darkMuted, to: sampled.dominant);
    }

    final s = summary;
    if (s == null || s.totalEvents == 0) {
      final pair = pairFor(null, 0, 2);
      return [
        (
          child: _EmptyChapter(
            year: year,
            ink: wrappedInkOnPair(pair.from, pair.to),
            onPreviousYear: onPreviousYear,
          ),
          from: pair.from,
          to: pair.to,
          interactive: onPreviousYear != null,
          seconds: 5,
          backgroundImageUrl: null,
          scene: WrappedSceneKind.bloom,
          circularImage: false,
          label: 'THE YEAR',
        ),
      ];
    }

    final minutes = (s.totalListenedMsEstimated / 60000).round();
    final chapters = <_StoryChapter>[];
    final yearCovers = <String?>[
      if (tracks.isNotEmpty) tracks.first.imageUrl,
      if (topArtistImageUrl != null) topArtistImageUrl,
      if (albums.isNotEmpty) albums.first.imageUrl,
      for (final t in tracks.skip(1).take(2)) t.imageUrl,
    ];

    chapters.add((
      child: _IntroChapter(
        year: year,
        summary: s,
        minutes: minutes,
        estimated: s.totalListenedMsEstimated != s.totalListenedMs,
        ink: wrappedInkOnPair(c(0), c(2)),
        coverUrls: yearCovers,
      ),
      from: c(0),
      to: c(2),
      interactive: false,
      seconds: 6,
      backgroundImageUrl: null,
      scene: WrappedSceneKind.bloom,
      circularImage: false,
      label: 'THE YEAR',
    ));

    chapters.add((
      child: _BreadthChapter(
        summary: s,
        ink: wrappedInkOnPair(c(1), c(4)),
      ),
      from: c(1),
      to: c(4),
      interactive: false,
      seconds: 6,
      backgroundImageUrl: null,
      scene: WrappedSceneKind.stamp,
      circularImage: false,
      label: 'BREADTH',
    ));

    // Bookends: the first and last song of the year. Identical rows (a
    // single listen all year) collapse to one.
    final bookendFirst = firstListen;
    final bookendLast = firstListen != null &&
            lastListen != null &&
            firstListen!.atMs == lastListen!.atMs
        ? null
        : lastListen;
    if (bookendFirst != null || bookendLast != null) {
      final url = bookendFirst?.imageUrl ?? bookendLast?.imageUrl;
      final pair = pairFor(url, 0, 4);
      chapters.add((
        child: _BookendsChapter(
          first: bookendFirst,
          last: bookendLast,
          ink: wrappedInkOnPair(pair.from, pair.to),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: 6,
        backgroundImageUrl: url,
        scene: WrappedSceneKind.ticket,
        circularImage: false,
        label: 'BOOKENDS',
      ));
    }

    if (tracks.length >= 3) {
      final top = tracks.take(5).toList();
      final pair = pairFor(top.first.imageUrl, 0, 1);
      chapters.add((
        child: _CountdownChapter(
          tracks: top,
          totalMs: s.totalListenedMsEstimated,
          ink: wrappedInkOnPair(pair.from, pair.to),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: top.length + 3,
        backgroundImageUrl: top.first.imageUrl,
        scene: WrappedSceneKind.contact,
        circularImage: false,
        label: 'TOP SONGS',
      ));
    } else if (tracks.isNotEmpty) {
      final t = tracks.first;
      final pair = pairFor(t.imageUrl, 0, 1);
      chapters.add((
        child: _SpotlightChapter(
          kind: _SpotlightKind.song,
          eyebrow: 'ON REPEAT',
          title: t.trackName ?? 'Unknown',
          subtitle: wrappedArtistNames(t.artistNames),
          detail:
              _shareDetail(t.plays, t.listenedMs, s.totalListenedMsEstimated),
          alsoOnRepeat: tracks.length > 1
              ? tracks
                  .skip(1)
                  .take(2)
                  .map((e) => e.trackName ?? 'Unknown')
                  .join(' · ')
              : null,
          imageUrl: t.imageUrl,
          fallbackIcon: Icons.music_note,
          ink: wrappedInkOnPair(pair.from, pair.to),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: 5,
        backgroundImageUrl: t.imageUrl,
        scene: WrappedSceneKind.duotone,
        circularImage: false,
        label: 'ON REPEAT',
      ));
    }

    if (artists.isNotEmpty) {
      final a = artists.first;
      final pair = pairFor(topArtistImageUrl, 1, 2);
      chapters.add((
        child: _SpotlightChapter(
          kind: _SpotlightKind.artist,
          eyebrow: 'YOUR PERSON',
          title: a.artistName ?? 'Unknown artist',
          subtitle: null,
          detail: _shareDetail(
            a.plays,
            a.listenedMs,
            s.totalListenedMsEstimated,
          ),
          imageUrl: topArtistImageUrl,
          imageLabel: wrappedInitials(a.artistName ?? '?'),
          circular: true,
          ink: wrappedInkOnPair(pair.from, pair.to),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: 5,
        backgroundImageUrl: topArtistImageUrl,
        scene: WrappedSceneKind.duotone,
        circularImage: true,
        label: 'YOUR PERSON',
      ));
    }

    if (albums.isNotEmpty) {
      final a = albums.first;
      final pair = pairFor(a.imageUrl, 2, 3);
      chapters.add((
        child: _SpotlightChapter(
          kind: _SpotlightKind.album,
          eyebrow: 'THE RECORD',
          title: a.albumName ?? 'Unknown',
          subtitle: null,
          detail:
              _shareDetail(a.plays, a.listenedMs, s.totalListenedMsEstimated),
          imageUrl: a.imageUrl,
          fallbackIcon: Icons.album,
          ink: wrappedInkOnPair(pair.from, pair.to),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: 5,
        backgroundImageUrl: a.imageUrl,
        scene: WrappedSceneKind.duotone,
        circularImage: false,
        label: 'THE RECORD',
      ));
    }

    if (clock.any((b) => b.plays > 0)) {
      chapters.add((
        child: _ClockChapter(
          buckets: clock,
          ink: wrappedInkOnPair(c(4), c(5)),
        ),
        from: c(4),
        to: c(5),
        interactive: true,
        seconds: 7,
        backgroundImageUrl: null,
        scene: WrappedSceneKind.dial,
        circularImage: false,
        label: 'THE HOURS',
      ));
    }

    final session = longestSession;
    if (session != null) {
      chapters.add((
        child: _LongestSessionChapter(
          session: session,
          ink: wrappedInkOnPair(c(3), c(5)),
        ),
        from: c(3),
        to: c(5),
        interactive: false,
        seconds: 5,
        backgroundImageUrl: null,
        scene: WrappedSceneKind.ledger,
        circularImage: false,
        label: 'ONE SESSION',
      ));
    }

    if (bestMonth.isNotEmpty || s.completed + s.skippedEarly > 0) {
      chapters.add((
        child: _HabitsChapter(
          summary: s,
          bestMonth: bestMonth,
          streak: streak,
          ink: wrappedInkOnPair(c(3), c(4)),
        ),
        from: c(3),
        to: c(4),
        interactive: false,
        seconds: 6,
        backgroundImageUrl: null,
        scene: WrappedSceneKind.wave,
        circularImage: false,
        label: 'HABITS',
      ));
    }

    chapters.add((
      child: _FinaleChapter(
        year: year,
        summary: s,
        minutes: minutes,
        estimated: s.totalListenedMsEstimated != s.totalListenedMs,
        tracks: tracks,
        artists: artists,
        albums: albums,
        topArtistImageUrl: topArtistImageUrl,
        ink: wrappedInkOnPair(c(0), c(5)),
        onShowRecap: onShowRecap,
        onOpenRadio: onOpenRadio,
        onReplay: onReplay,
      ),
      from: c(0),
      to: c(5),
      interactive: true,
      seconds: 5,
      backgroundImageUrl: null,
      scene: WrappedSceneKind.poster,
      circularImage: false,
      label: 'THE POSTER',
    ));

    return chapters;
  }
}

/// The card itself: scene, chapter, chrome. On phones it fills the window;
/// on desktop it is the 9:16 print inside the dark stage.
class _StoryFrame extends StatelessWidget {
  final double width;
  final double height;
  final _StoryChapter chapter;
  final int chapterIndex;
  final int chapterCount;
  final List<_StoryChapter> chapters;
  final Color ink;
  final bool playing;
  final bool disableAnimations;
  final int direction;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final VoidCallback onTogglePlay;
  final VoidCallback onClose;

  const _StoryFrame({
    super.key,
    required this.width,
    required this.height,
    required this.chapter,
    required this.chapterIndex,
    required this.chapterCount,
    required this.chapters,
    required this.ink,
    required this.playing,
    required this.disableAnimations,
    required this.direction,
    required this.onNext,
    required this.onPrev,
    required this.onTogglePlay,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final safeIndex = chapterIndex;
    final current = chapter;
    final nextLabel = safeIndex < chapters.length - 1
        ? chapters[safeIndex + 1].label
        : null;
    final transitionDuration =
        disableAnimations ? Duration.zero : const Duration(milliseconds: 380);

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Scene: one art-directed backdrop per chapter.
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 420),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.99, end: 1).animate(animation),
                  child: child,
                ),
              ),
              child: KeyedSubtree(
                key: ValueKey('scene-$safeIndex-${current.scene.name}'),
                child: WrappedScene(
                  kind: current.scene,
                  from: current.from,
                  to: current.to,
                  ink: ink,
                  imageUrl: current.backgroundImageUrl,
                  circularImage: current.circularImage,
                  seed: safeIndex + 3,
                ),
              ),
            ),
          ),
          // Tap zones for chapters without controls of their own.
          if (!current.interactive) ...[
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: width * 0.22,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onPrev,
              ),
            ),
            Positioned(
              left: width * 0.22,
              right: width * 0.22,
              top: 0,
              bottom: 0,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: onTogglePlay,
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: width * 0.22,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onNext,
              ),
            ),
          ],
          // Chapter content, vertically centered in the viewport
          // (scrolls instead when text is enlarged or the screen is short).
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 80, 22, 112),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(0, constraints.maxHeight - 192),
                    ),
                    child: Align(
                      alignment: Alignment.center,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: AnimatedSwitcher(
                          duration: transitionDuration,
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) {
                            final slide = Tween<Offset>(
                              begin: Offset(0.055 * direction, 0),
                              end: Offset.zero,
                            ).animate(animation);
                            return FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: slide,
                                child: child,
                              ),
                            );
                          },
                          child: KeyedSubtree(
                            key: ValueKey('chapter-$safeIndex'),
                            child: current.child,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          // Chapter index, progress segments and close.
          Positioned(
            top: 0,
            left: 12,
            right: 12,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  const Gap(4),
                  Row(
                    children: [
                      Text(
                        '${(safeIndex + 1).toString().padLeft(2, '0')}'
                        ' / ${chapterCount.toString().padLeft(2, '0')}',
                        style: wrappedMono(
                          size: 8,
                          color: ink.withValues(alpha: 0.7),
                          letterSpacing: 1,
                        ),
                      ),
                      const Gap(8),
                      Expanded(
                        child: Text(
                          current.label,
                          style: wrappedMono(
                            size: 8,
                            color: ink.withValues(alpha: 0.9),
                            letterSpacing: 1.4,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Semantics(
                        label: 'Close story',
                        button: true,
                        child: IconButton.ghost(
                          icon: Icon(Icons.close, size: 20, color: ink),
                          onPressed: onClose,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < chapterCount; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(1),
                              child: Stack(
                                children: [
                                  Container(
                                    height: 3,
                                    color: ink.withValues(alpha: 0.28),
                                  ),
                                  if (i < safeIndex)
                                    Container(
                                      height: 3,
                                      color: ink.withValues(alpha: 0.95),
                                    )
                                  else if (i == safeIndex)
                                    TweenAnimationBuilder<double>(
                                      key: ValueKey(
                                        'seg-$safeIndex-$playing',
                                      ),
                                      tween: Tween(begin: 0, end: 1),
                                      duration: playing && !disableAnimations
                                          ? Duration(seconds: current.seconds)
                                          : Duration.zero,
                                      curve: Curves.linear,
                                      builder: (context, t, _) =>
                                          FractionallySizedBox(
                                        alignment: Alignment.centerLeft,
                                        widthFactor: t.clamp(0, 1),
                                        child: Container(
                                          height: 3,
                                          color: ink.withValues(alpha: 0.95),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Prev / pause / next.
          Positioned(
            bottom: 8,
            left: 0,
            right: 0,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (nextLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        'NEXT · ${nextLabel.toUpperCase()}',
                        style: wrappedMono(
                          size: 7,
                          color: ink.withValues(alpha: 0.5),
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Semantics(
                        label: 'Previous chapter',
                        button: true,
                        enabled: safeIndex > 0,
                        child: IconButton.ghost(
                          enabled: safeIndex > 0,
                          icon: Icon(
                            Icons.chevron_left,
                            size: 28,
                            color: ink.withValues(
                              alpha: safeIndex > 0 ? 1 : 0.4,
                            ),
                          ),
                          onPressed: onPrev,
                        ),
                      ),
                      Semantics(
                        label: playing ? 'Pause story' : 'Play story',
                        button: true,
                        child: IconButton.ghost(
                          icon: Icon(
                            playing ? Icons.pause : Icons.play_arrow,
                            size: 26,
                            color: ink,
                          ),
                          onPressed: onTogglePlay,
                        ),
                      ),
                      Semantics(
                        label: 'Next chapter',
                        button: true,
                        enabled: safeIndex < chapterCount - 1,
                        child: IconButton.ghost(
                          enabled: safeIndex < chapterCount - 1,
                          icon: Icon(
                            Icons.chevron_right,
                            size: 28,
                            color: ink.withValues(
                              alpha: safeIndex < chapterCount - 1 ? 1 : 0.4,
                            ),
                          ),
                          onPressed: onNext,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StoryCover extends StatelessWidget {
  final String? imageUrl;
  final String? imageLabel;
  final IconData fallbackIcon;
  final bool circular;
  final double size;
  final Color ink;
  final double tilt;

  const _StoryCover({
    this.imageUrl,
    this.imageLabel,
    this.fallbackIcon = Icons.music_note,
    this.circular = false,
    required this.size,
    required this.ink,
    this.tilt = 0,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Transform.rotate(
        angle: tilt,
        child: Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size > 70 ? 5 : 3),
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(circular ? size : 2),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF000000).withValues(alpha: 0.22),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(circular ? size : 1),
            child: imageUrl != null
                ? UniversalImage(
                    path: imageUrl!,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    placeholder: circular
                        ? Assets.images.userPlaceholder.path
                        : Assets.images.albumPlaceholder.path,
                  )
                : ColoredBox(
                    color: ink.withValues(alpha: 0.12),
                    child: Center(
                      child: imageLabel != null
                          ? Text(
                              imageLabel!,
                              style: wrappedDisplay(
                                size: size * 0.28,
                                color: ink,
                                height: 1,
                              ),
                            )
                          : Icon(fallbackIcon, size: size * 0.36, color: ink),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _StoryChip extends StatelessWidget {
  final IconData icon;
  final int countValue;
  final String label;
  final Color ink;

  const _StoryChip({
    required this.icon,
    required this.countValue,
    required this.label,
    required this.ink,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(2),
        border: Border.all(color: ink.withValues(alpha: 0.38)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: ink),
          const Gap(5),
          AnimatedWrappedCount(
            value: countValue,
            format: wrappedCount,
            builder: (text) => Text(
              text,
              style: wrappedMono(size: 12, color: ink, letterSpacing: 0.3),
            ),
          ),
          const Gap(4),
          Text(
            label.toUpperCase(),
            style: wrappedMono(
              size: 8,
              color: ink.withValues(alpha: 0.72),
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyChapter extends StatelessWidget {
  final int year;
  final Color ink;
  final VoidCallback? onPreviousYear;

  const _EmptyChapter({
    required this.year,
    required this.ink,
    this.onPreviousYear,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _script('nothing here… yet', ink, size: 42),
        const Gap(12),
        WrappedStamp(text: 'SPOTUBE WRAPPED', ink: ink, fontSize: 9),
        const Gap(18),
        Text(
          'No listening recorded in $year — yet.',
          textAlign: TextAlign.center,
          style: wrappedDisplay(
            size: 30,
            color: ink,
            height: 1.06,
            letterSpacing: -1,
          ),
        ),
        const Gap(12),
        Text(
          "Play something you love. We'll keep count, quietly, on this device.",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: ink.withValues(alpha: 0.82),
          ),
        ),
        if (onPreviousYear != null) ...[
          const Gap(22),
          SecondaryButton(
            onPressed: onPreviousYear,
            child: Text('Try ${year - 1} instead'),
          ),
        ],
      ],
    );
  }
}

class _IntroChapter extends StatelessWidget {
  final int year;
  final WrappedSummary summary;
  final int minutes;
  final bool estimated;
  final Color ink;
  final List<String?> coverUrls;

  const _IntroChapter({
    required this.year,
    required this.summary,
    required this.minutes,
    required this.estimated,
    required this.ink,
    required this.coverUrls,
  });

  @override
  Widget build(BuildContext context) {
    final days = minutes ~/ 1440;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _mono(
                'SPOTUBE WRAPPED • $year',
                ink.withValues(alpha: 0.88),
                size: 9,
                letterSpacing: 1.4,
              ),
            ),
            WrappedStamp(
              text: 'LOCAL ONLY',
              ink: ink,
              fontSize: 7,
            ),
          ],
        ),
        const Gap(14),
        _script('your year, on repeat', ink, size: 42),
        const Gap(4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '$year',
              style: wrappedDisplay(
                size: 26,
                color: ink.withValues(alpha: 0.55),
                height: 1,
                letterSpacing: -0.8,
              ),
            ),
            const Gap(8),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                'A LISTENING POSTER',
                style: wrappedMono(
                  size: 8,
                  color: ink.withValues(alpha: 0.6),
                  letterSpacing: 1.4,
                ),
              ),
            ),
          ],
        ),
        const Gap(4),
        AnimatedWrappedCount(
          value: minutes,
          format: wrappedCount,
          duration: const Duration(milliseconds: 1300),
          builder: (text) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              estimated ? '~$text' : text,
              style: wrappedDisplay(
                size: 84,
                color: ink,
                height: 0.88,
                letterSpacing: -4,
              ),
            ),
          ),
        ),
        const Gap(2),
        _mono(
          estimated ? 'MINUTES PLAYED · SOME ESTIMATED' : 'MINUTES PLAYED',
          ink.withValues(alpha: 0.86),
          size: 9,
          letterSpacing: 1.5,
        ),
        if (days >= 1) ...[
          const Gap(8),
          _script(
            "that's roughly $days ${days == 1 ? 'day' : 'days'} of your life",
            ink.withValues(alpha: 0.82),
            size: 28,
          ),
        ],
        const Gap(18),
        if (coverUrls.whereType<String>().isNotEmpty) ...[
          WrappedContactSheet(
            urls: coverUrls,
            ink: ink,
            size: 44,
            maxItems: 5,
          ),
          const Gap(18),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            WrappedReveal(
              delayMs: 150,
              offset: 8,
              child: _StoryChip(
                icon: Icons.play_arrow,
                countValue: summary.countedStreams,
                label: 'streams',
                ink: ink,
              ),
            ),
            WrappedReveal(
              delayMs: 240,
              offset: 8,
              child: _StoryChip(
                icon: Icons.person,
                countValue: summary.distinctArtists,
                label: 'artists',
                ink: ink,
              ),
            ),
            WrappedReveal(
              delayMs: 330,
              offset: 8,
              child: _StoryChip(
                icon: Icons.music_note,
                countValue: summary.distinctTracks,
                label: 'tracks',
                ink: ink,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _BreadthChapter extends StatelessWidget {
  final WrappedSummary summary;
  final Color ink;

  const _BreadthChapter({required this.summary, required this.ink});

  @override
  Widget build(BuildContext context) {
    final exploredRatio = summary.countedStreams > 0
        ? summary.distinctArtists / summary.countedStreams
        : 0.0;
    final insight = summary.countedStreams == 0
        ? null
        : exploredRatio >= 0.55
            ? 'You rarely settle on one artist — your year wandered, happily.'
            : exploredRatio >= 0.35
                ? 'A bit of everything, every week.'
                : 'You found your people, and you stayed with them.';

    Widget stamp(String value, int count, String label, int delay) {
      return WrappedReveal(
        delayMs: delay,
        offset: 10,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 0.07),
            border: Border(
              top: BorderSide(
                color: ink.withValues(alpha: 0.55),
                width: 1.4,
              ),
              left: BorderSide(color: ink.withValues(alpha: 0.18)),
              right: BorderSide(color: ink.withValues(alpha: 0.18)),
              bottom: BorderSide(color: ink.withValues(alpha: 0.18)),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedWrappedCount(
                value: count,
                format: wrappedCount,
                builder: (text) => Text(
                  text,
                  style: wrappedDisplay(
                    size: 34,
                    color: ink,
                    height: 0.95,
                    letterSpacing: -1.4,
                  ),
                ),
              ),
              const Gap(5),
              Text(
                label.toUpperCase(),
                style: wrappedMono(
                  size: 8,
                  color: ink.withValues(alpha: 0.76),
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _mono(
          'OUT AND ABOUT',
          ink.withValues(alpha: 0.82),
          size: 9,
          letterSpacing: 1.5,
        ),
        const Gap(8),
        Text(
          'You went looking.\nAnd you found a lot.',
          style: wrappedDisplay(
            size: 32,
            color: ink,
            height: 1.02,
            letterSpacing: -1.3,
          ),
        ),
        const Gap(20),
        LayoutBuilder(
          builder: (context, constraints) {
            final cell = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: cell,
                  child: stamp(
                    wrappedCount(summary.distinctArtists),
                    summary.distinctArtists,
                    'different artists',
                    100,
                  ),
                ),
                SizedBox(
                  width: cell,
                  child: stamp(
                    wrappedCount(summary.distinctTracks),
                    summary.distinctTracks,
                    'different songs',
                    180,
                  ),
                ),
                SizedBox(
                  width: cell,
                  child: stamp(
                    wrappedCount(summary.distinctAlbums),
                    summary.distinctAlbums,
                    'different albums',
                    260,
                  ),
                ),
                SizedBox(
                  width: cell,
                  child: stamp(
                    wrappedCount(summary.activeDays),
                    summary.activeDays,
                    'days with music',
                    340,
                  ),
                ),
              ],
            );
          },
        ),
        if (insight != null) ...[
          const Gap(18),
          Text(
            insight,
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              fontStyle: FontStyle.italic,
              color: ink.withValues(alpha: 0.82),
            ),
          ),
        ],
      ],
    );
  }
}

class _BookendsChapter extends StatelessWidget {
  final WrappedMoment? first;
  final WrappedMoment? last;
  final Color ink;

  const _BookendsChapter({this.first, this.last, required this.ink});

  @override
  Widget build(BuildContext context) {
    Widget entry(
      String label,
      String number,
      WrappedMoment moment,
      IconData icon,
    ) {
      final artist = wrappedArtistNames(moment.artistNames);
      final detail = [
        if (artist.isNotEmpty) artist,
        wrappedMonthYear(moment.atMs),
      ].join(' · ');
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          color: ink.withValues(alpha: 0.075),
          borderRadius: BorderRadius.circular(2),
          border: Border.all(color: ink.withValues(alpha: 0.34)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _StoryCover(
                  imageUrl: moment.imageUrl,
                  fallbackIcon: icon,
                  size: 54,
                  ink: ink,
                  tilt: -0.025,
                ),
                const Gap(11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _mono(label, ink.withValues(alpha: 0.7), size: 8),
                          const Spacer(),
                          _mono(number, ink.withValues(alpha: 0.35), size: 14),
                        ],
                      ),
                      const Gap(3),
                      Text(
                        moment.trackName ?? 'Unknown',
                        style: wrappedDisplay(
                          size: 18,
                          color: ink,
                          height: 1.1,
                          letterSpacing: -0.4,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const Gap(2),
                      Text(
                        detail,
                        style: wrappedMono(
                          size: 9,
                          color: ink.withValues(alpha: 0.78),
                          letterSpacing: 0.2,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Gap(8),
            WrappedDashedRule(color: ink.withValues(alpha: 0.24)),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _mono(
          'THE BOOKENDS',
          ink.withValues(alpha: 0.82),
          size: 9,
          letterSpacing: 1.5,
        ),
        const Gap(8),
        Text(
          'Your year had a first song.\nAnd a last one.',
          style: wrappedDisplay(
            size: 31,
            color: ink,
            height: 1.02,
            letterSpacing: -1.2,
          ),
        ),
        const Gap(20),
        if (first != null) entry('FIRST', '01', first!, Icons.play_circle_outline),
        if (first != null && last != null) const Gap(12),
        if (last != null) entry('LAST', '02', last!, Icons.stop_circle_outlined),
      ],
    );
  }
}

class _BarcodePainter extends CustomPainter {
  final Color ink;
  final int seed;

  const _BarcodePainter({required this.ink, this.seed = 5});

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    final paint = Paint()..color = ink.withValues(alpha: 0.65);
    var x = 0.0;
    while (x < size.width) {
      final width = 1 + random.nextInt(3).toDouble();
      final gap = 1 + random.nextInt(3).toDouble();
      if (random.nextBool()) {
        canvas.drawRect(
          Rect.fromLTWH(x, 0, width, size.height),
          paint,
        );
      }
      x += width + gap;
    }
  }

  @override
  bool shouldRepaint(_BarcodePainter old) => old.ink != ink || old.seed != seed;
}

class _LongestSessionChapter extends StatelessWidget {
  final WrappedLongestSession session;
  final Color ink;

  const _LongestSessionChapter({required this.session, required this.ink});

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            _mono(label, ink.withValues(alpha: 0.62), size: 8),
            const Spacer(),
            _mono(value, ink, size: 10, letterSpacing: 0.6),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _mono(
          'ONE LONG STRETCH',
          ink.withValues(alpha: 0.82),
          size: 9,
          letterSpacing: 1.5,
        ),
        const Gap(8),
        Text(
          'You really settled in.',
          style: wrappedDisplay(
            size: 32,
            color: ink,
            height: 1.02,
            letterSpacing: -1.3,
          ),
        ),
        const Gap(20),
        Container(
          padding: const EdgeInsets.fromLTRB(15, 12, 15, 14),
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 0.06),
            border: Border.all(color: ink.withValues(alpha: 0.36)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _mono('SESSION RECEIPT', ink.withValues(alpha: 0.68), size: 8),
                  const Spacer(),
                  _mono(
                    wrappedMonthYear(session.startedAtMs).toUpperCase(),
                    ink.withValues(alpha: 0.5),
                    size: 8,
                  ),
                ],
              ),
              const Gap(8),
              WrappedDashedRule(color: ink.withValues(alpha: 0.28)),
              const Gap(10),
              Text(
                wrappedDuration(session.listenedMs),
                style: wrappedDisplay(
                  size: 58,
                  color: ink,
                  height: 0.9,
                  letterSpacing: -2.8,
                ),
              ),
              _mono(
                'MEASURED LISTENING TIME',
                ink.withValues(alpha: 0.7),
                size: 8,
                letterSpacing: 1.3,
              ),
              const Gap(12),
              WrappedDashedRule(color: ink.withValues(alpha: 0.28)),
              const Gap(6),
              row('PLAYS', '${session.plays}'),
              row('STARTED', wrappedMonthYear(session.startedAtMs)),
              row('METHOD', 'APP SESSION · NO PAUSES'),
              const Gap(10),
              WrappedDashedRule(color: ink.withValues(alpha: 0.28)),
              const Gap(8),
              SizedBox(
                height: 18,
                width: 130,
                child: CustomPaint(
                  painter: _BarcodePainter(ink: ink, seed: session.plays),
                ),
              ),
              const Gap(6),
              Text(
                'Pauses and skips are not counted.',
                style: wrappedMono(
                  size: 8,
                  color: ink.withValues(alpha: 0.62),
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// #5 → #1 countdown over the most-played songs. Each step settles the
/// cover in (scale 0.92→1) and the final #1 holds. Reduced-motion users
/// land directly on #1.
class _CountdownChapter extends HookWidget {
  final List<WrappedTopTrack> tracks;
  final int totalMs;
  final Color ink;

  const _CountdownChapter({
    required this.tracks,
    required this.totalMs,
    required this.ink,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = MediaQuery.of(context).disableAnimations;
    // Ranks descending: index 0 is the lowest shown (#5), last is #1.
    final order = [for (var r = tracks.length; r >= 1; r--) r - 1];
    final step = useState<int>(disabled ? order.length - 1 : 0);

    useEffect(() {
      if (disabled || order.length < 2) return null;
      Timer? timer;
      timer = Timer.periodic(const Duration(milliseconds: 950), (_) {
        if (step.value < order.length - 1) {
          step.value++;
        } else {
          timer?.cancel();
        }
      });
      return () => timer?.cancel();
    }, [order.length, disabled]);

    final rankIndex = order[step.value.clamp(0, order.length - 1)];
    final track = tracks[rankIndex];
    final rank = rankIndex + 1;
    final isFinal = step.value == order.length - 1;

    return Column(
      children: [
        _script('the countdown', ink, size: 36),
        const Gap(2),
        _mono(
          'YOUR FIVE MOST-PLAYED SONGS',
          ink.withValues(alpha: 0.78),
          size: 8,
          letterSpacing: 1.4,
        ),
        const Gap(16),
        SizedBox(
          height: 240,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // The rest of the chart waits behind the current card, like
              // postcards fanned on a table.
              for (var i = 0; i < order.length; i++)
                if (i != step.value)
                  Transform.translate(
                    offset: Offset(
                      (i - step.value) * 9.0,
                      (i - step.value).abs() * 3.0 - (i < step.value ? 5 : 0),
                    ),
                    child: Transform.rotate(
                      angle: (i - step.value) * 0.035,
                      child: Opacity(
                        opacity: 0.34,
                        child: _StoryCover(
                          imageUrl: tracks[order[i]].imageUrl,
                          fallbackIcon: Icons.music_note,
                          size: 150,
                          ink: ink,
                        ),
                      ),
                    ),
                  ),
              Text(
                '#$rank',
                style: wrappedDisplay(
                  size: isFinal ? 190 : 148,
                  color: ink.withValues(alpha: 0.15),
                  height: 1,
                  letterSpacing: -6,
                ),
              ),
              TweenAnimationBuilder<double>(
                key: ValueKey(track.trackId ?? track.trackName ?? rank),
                tween: Tween(begin: disabled ? 1 : 0.9, end: 1),
                duration: disabled
                    ? Duration.zero
                    : const Duration(milliseconds: 440),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => Transform.scale(
                  scale: t,
                  child: child,
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    _StoryCover(
                      imageUrl: track.imageUrl,
                      fallbackIcon: Icons.music_note,
                      size: isFinal ? 196 : 164,
                      ink: ink,
                      tilt: isFinal ? -0.018 : 0.015,
                    ),
                    Positioned(
                      top: -6,
                      left: 34,
                      child: WrappedTape(
                        ink: ink,
                        width: 54,
                        height: 13,
                        angle: -0.13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Gap(14),
        Text(
          track.trackName ?? 'Unknown',
          textAlign: TextAlign.center,
          style: wrappedDisplay(
            size: 24,
            color: ink,
            height: 1.04,
            letterSpacing: -0.8,
          ),
        ),
        const Gap(4),
        Text(
          wrappedArtistNames(track.artistNames),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: ink.withValues(alpha: 0.82),
          ),
        ),
        const Gap(8),
        _mono(
          _shareDetail(track.plays, track.listenedMs, totalMs).toUpperCase(),
          ink.withValues(alpha: 0.94),
          size: 9,
          letterSpacing: 1.1,
          textAlign: TextAlign.center,
        ),
        const Gap(12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < order.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.5),
                child: Container(
                  width: i == step.value ? 20 : 7,
                  height: 5,
                  decoration: BoxDecoration(
                    color: ink.withValues(
                      alpha: i <= step.value ? 0.95 : 0.3,
                    ),
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

enum _SpotlightKind { song, artist, album }

class _VinylPainter extends CustomPainter {
  final Color ink;

  const _VinylPainter({required this.ink});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    for (var i = 6; i >= 1; i--) {
      canvas.drawCircle(
        center,
        radius * (i / 6),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == 6 ? 1.6 : 0.8
          ..color = ink.withValues(alpha: i == 6 ? 0.45 : 0.12),
      );
    }
    canvas.drawCircle(
      center,
      radius * 0.2,
      Paint()..color = ink.withValues(alpha: 0.18),
    );
    canvas.drawCircle(
      center,
      radius * 0.045,
      Paint()..color = ink.withValues(alpha: 0.5),
    );
  }

  @override
  bool shouldRepaint(_VinylPainter old) => old.ink != ink;
}

class _SpotlightChapter extends StatelessWidget {
  final _SpotlightKind kind;
  final String eyebrow;
  final String title;
  final String? subtitle;
  final String detail;
  final String? alsoOnRepeat;
  final String? imageUrl;
  final String? imageLabel;
  final IconData fallbackIcon;
  final bool circular;
  final Color ink;

  const _SpotlightChapter({
    required this.kind,
    required this.eyebrow,
    required this.title,
    this.subtitle,
    required this.detail,
    this.alsoOnRepeat,
    this.imageUrl,
    this.imageLabel,
    this.fallbackIcon = Icons.music_note,
    this.circular = false,
    required this.ink,
  });

  Widget _plate() {
    switch (kind) {
      case _SpotlightKind.artist:
        return SizedBox(
          width: 224,
          height: 224,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _VinylPainter(ink: ink)),
              ),
              _StoryCover(
                imageUrl: imageUrl,
                imageLabel: imageLabel,
                fallbackIcon: Icons.person,
                circular: true,
                size: 152,
                ink: ink,
                tilt: -0.02,
              ),
              Positioned(
                top: 14,
                right: 6,
                child: Transform.rotate(
                  angle: 0.08,
                  child: WrappedStamp(
                    text: 'SIDE A',
                    ink: ink,
                    fontSize: 8,
                    filled: true,
                  ),
                ),
              ),
            ],
          ),
        );
      case _SpotlightKind.album:
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 206,
              height: 206,
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(
                color: ink.withValues(alpha: 0.14),
                border: Border.all(color: ink.withValues(alpha: 0.32)),
              ),
              child: _StoryCover(
                imageUrl: imageUrl,
                imageLabel: imageLabel,
                fallbackIcon: Icons.album,
                size: 186,
                ink: ink,
                tilt: 0,
              ),
            ),
            Positioned(
              top: -8,
              right: 10,
              child: WrappedStamp(
                text: '33⅓ RPM',
                ink: ink,
                fontSize: 7,
              ),
            ),
          ],
        );
      case _SpotlightKind.song:
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            _StoryCover(
              imageUrl: imageUrl,
              imageLabel: imageLabel,
              fallbackIcon: fallbackIcon,
              circular: circular,
              size: 204,
              ink: ink,
              tilt: -0.02,
            ),
            Positioned(
              top: -10,
              left: 30,
              child: WrappedTape(
                ink: ink,
                width: 72,
                height: 16,
                angle: -0.09,
              ),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _mono(eyebrow, ink.withValues(alpha: 0.85), size: 9),
            const Spacer(),
            WrappedStamp(
              text: kind == _SpotlightKind.artist
                  ? 'PORTRAIT'
                  : kind == _SpotlightKind.album
                      ? 'SLEEVE'
                      : 'PLATE',
              ink: ink,
              fontSize: 7,
            ),
          ],
        ),
        const Gap(8),
        Text(
          title,
          style: wrappedDisplay(
            size: 34,
            color: ink,
            height: 0.98,
            letterSpacing: -1.5,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const Gap(6),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: ink.withValues(alpha: 0.84),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        const Gap(12),
        WrappedDashedRule(color: ink.withValues(alpha: 0.3)),
        const Gap(8),
        _mono(
          detail.toUpperCase(),
          ink.withValues(alpha: 0.92),
          size: 9,
          letterSpacing: 1.1,
        ),
        if (alsoOnRepeat != null) ...[
          const Gap(10),
          _script(
            'also on repeat: $alsoOnRepeat',
            ink.withValues(alpha: 0.72),
            size: 23,
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(child: _plate()),
        const Gap(18),
        text,
      ],
    );
  }
}

class _RadialClockPainter extends CustomPainter {
  final List<int> plays;
  final int selected;
  final double progress;
  final Color ink;
  final String playsKey;

  const _RadialClockPainter({
    required this.plays,
    required this.selected,
    required this.progress,
    required this.ink,
    required this.playsKey,
  });

  static const _dayparts = <(int, int, String)>[
    (22, 4, 'AFTER DARK'),
    (5, 11, 'MORNING'),
    (12, 17, 'AFTERNOON'),
    (18, 21, 'EVENING'),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outer = math.min(size.width, size.height) / 2 - 8;
    final inner = outer * 0.64;
    final maxPlays = plays.fold<int>(0, (m, v) => math.max(m, v));

    canvas.drawCircle(
      center,
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = ink.withValues(alpha: 0.3),
    );
    canvas.drawCircle(
      center,
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ink.withValues(alpha: 0.18),
    );

    // Daypart arcs just inside the rim.
    for (var d = 0; d < _dayparts.length; d++) {
      final (startHour, endHour, _) = _dayparts[d];
      final startAngle = -math.pi / 2 + (startHour / 24) * math.pi * 2;
      final sweep = (((endHour - startHour + 24) % 24) + 1) / 24 * math.pi * 2;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outer - 10),
        startAngle,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = ink.withValues(alpha: 0.09 + d * 0.018),
      );
    }

    final tick = Paint()
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var h = 0; h < 24; h++) {
      final angle = -math.pi / 2 + (h / 24) * 2 * math.pi;
      final fraction = maxPlays == 0 ? 0.0 : plays[h] / maxPlays;
      final startRadius = inner - 2;
      final endRadius =
          inner + (outer - inner) * (0.12 + 0.88 * fraction) * progress;
      tick
        ..strokeWidth = h == selected ? 6 : 4
        ..color =
            h == selected ? ink : ink.withValues(alpha: 0.22 + 0.6 * fraction);
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        center + direction * startRadius,
        center + direction * endRadius,
        tick,
      );
    }
  }

  @override
  bool shouldRepaint(_RadialClockPainter old) =>
      old.selected != selected ||
      old.progress != progress ||
      old.ink != ink ||
      old.playsKey != playsKey;
}

class _ClockChapter extends HookWidget {
  final List<WrappedClockBucket> buckets;
  final Color ink;

  const _ClockChapter({required this.buckets, required this.ink});

  @override
  Widget build(BuildContext context) {
    final plays = List<int>.generate(
      24,
      (h) => h < buckets.length ? buckets[h].plays : 0,
    );
    final listened = List<int>.generate(
      24,
      (h) => h < buckets.length ? buckets[h].listenedMs : 0,
    );
    final maxPlays = plays.fold<int>(0, (m, v) => math.max(m, v));
    final peak = maxPlays == 0 ? 0 : plays.indexOf(maxPlays);
    final selected = useState<int>(peak);
    final disabled = MediaQuery.of(context).disableAnimations;

    int groupSum(List<int> hours) =>
        hours.fold<int>(0, (sum, h) => sum + plays[h]);
    final groups = <String, int>{
      'after dark': groupSum(const [22, 23, 0, 1, 2, 3, 4]),
      'in the morning': groupSum(const [5, 6, 7, 8, 9, 10, 11]),
      'in the afternoon': groupSum(const [12, 13, 14, 15, 16, 17]),
      'in the evening': groupSum(const [18, 19, 20, 21]),
    };
    final topGroup =
        groups.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final totalPlays = plays.fold<int>(0, (a, b) => a + b);
    final daypartLine = totalPlays > 0 && topGroup.value / totalPlays >= 0.3
        ? 'Most of your listening happens ${topGroup.key}.'
        : 'Your listening is spread pretty evenly across the day.';

    final selMs = listened[selected.value];
    final clockSize = math.min(
      MediaQuery.of(context).size.width - 72,
      286.0,
    );

    return Column(
      children: [
        _mono(
          'WHEN YOU LISTEN',
          ink.withValues(alpha: 0.82),
          size: 9,
          letterSpacing: 1.5,
        ),
        const Gap(6),
        Text(
          'Your days have a soundtrack.',
          textAlign: TextAlign.center,
          style: wrappedDisplay(
            size: 27,
            color: ink,
            height: 1.04,
            letterSpacing: -1,
          ),
        ),
        const Gap(8),
        Text(
          daypartLine,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            fontStyle: FontStyle.italic,
            color: ink.withValues(alpha: 0.82),
          ),
        ),
        const Gap(12),
        GestureDetector(
          onTapDown: (details) {
            final box = context.findRenderObject() as RenderBox?;
            // Local position relative to the detector's own box is in
            // details.localPosition (detector is the clock itself).
            final local = details.localPosition;
            final size = box?.size ?? Size(clockSize, clockSize);
            final dx = local.dx - size.width / 2;
            final dy = local.dy - size.height / 2;
            var angle = math.atan2(dy, dx) + math.pi / 2;
            angle = angle % (2 * math.pi);
            if (angle < 0) angle += 2 * math.pi;
            selected.value = ((angle / (2 * math.pi)) * 24).round() % 24;
          },
          child: Semantics(
            label: '${WrappedListeningClock.hourLabel(selected.value)}, '
                '${plays[selected.value]} plays',
            selected: true,
            child: SizedBox(
              width: clockSize,
              height: clockSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: disabled
                        ? Duration.zero
                        : const Duration(milliseconds: 1000),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) => CustomPaint(
                      size: Size(clockSize, clockSize),
                      painter: _RadialClockPainter(
                        plays: plays,
                        selected: selected.value,
                        progress: t,
                        ink: ink,
                        playsKey: plays.join(','),
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        WrappedListeningClock.hourLabel(selected.value),
                        style: wrappedDisplay(
                          size: 34,
                          color: ink,
                          height: 1,
                          letterSpacing: -1.4,
                        ),
                      ),
                      const Gap(4),
                      _mono(
                        '${plays[selected.value]} PLAYS'
                        '${selMs > 0 ? ' · ${wrappedMinutes(selMs)}M' : ''}',
                        ink.withValues(alpha: 0.8),
                        size: 8,
                        letterSpacing: 1,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const Gap(10),
        if (selected.value == peak)
          WrappedStamp(
            text: 'PEAK HOUR · ${WrappedListeningClock.hourLabel(peak)}',
            ink: ink,
            fontSize: 8,
            filled: true,
          )
        else
          _mono(
            'TAP THE CLOCK TO LOOK AROUND',
            ink.withValues(alpha: 0.7),
            size: 8,
            letterSpacing: 1.3,
          ),
      ],
    );
  }
}

class _ShareStamp extends StatelessWidget {
  final int percent;
  final Color ink;

  const _ShareStamp({required this.percent, required this.ink});

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -0.08,
      child: Container(
        width: 92,
        height: 92,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ink.withValues(alpha: 0.7), width: 2),
        ),
        child: Container(
          width: 79,
          height: 79,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: ink.withValues(alpha: 0.3)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedWrappedCount(
                value: percent,
                format: (v) => '$v%',
                builder: (text) => Text(
                  text,
                  style: wrappedDisplay(
                    size: 25,
                    color: ink,
                    height: 1,
                    letterSpacing: -1,
                  ),
                ),
              ),
              _mono('FINISHED', ink.withValues(alpha: 0.7), size: 6.5),
            ],
          ),
        ),
      ),
    );
  }
}

class _HabitsChapter extends StatelessWidget {
  final WrappedSummary summary;
  final List<({String month, int listenedMs, int plays})> bestMonth;
  final int streak;
  final Color ink;

  const _HabitsChapter({
    required this.summary,
    required this.bestMonth,
    required this.streak,
    required this.ink,
  });

  @override
  Widget build(BuildContext context) {
    final total = summary.completed + summary.skippedEarly;
    final share = total <= 0 ? 0.0 : summary.completed / total;
    final disabled = MediaQuery.of(context).disableAnimations;
    final months = [...bestMonth]..sort((a, b) => a.month.compareTo(b.month));
    final peakMs =
        months.isEmpty ? 0 : months.map((m) => m.listenedMs).reduce(math.max);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _mono(
          'THE SHAPE OF IT',
          ink.withValues(alpha: 0.82),
          size: 9,
          letterSpacing: 1.5,
        ),
        const Gap(8),
        if (bestMonth.isNotEmpty) ...[
          _script('your biggest month', ink, size: 34),
          const Gap(2),
          Text(
            wrappedMonthLabel(bestMonth.first.month),
            style: wrappedDisplay(
              size: 31,
              color: ink,
              height: 1.02,
              letterSpacing: -1.2,
            ),
          ),
          const Gap(4),
          _mono(
            '${wrappedMinutes(bestMonth.first.listenedMs)} MINUTES · '
            '${bestMonth.first.plays} PLAYS',
            ink.withValues(alpha: 0.78),
            size: 8,
            letterSpacing: 1.1,
          ),
          const Gap(16),
          if (months.length >= 3)
            SizedBox(
              height: 82,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < months.length; i++)
                    Expanded(
                      child: Semantics(
                        label:
                            '${wrappedMonthLabel(months[i].month)}, ${months[i].plays} plays',
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: disabled
                                  ? Duration.zero
                                  : Duration(milliseconds: 600 + i * 70),
                              curve: Curves.easeOutCubic,
                              builder: (context, t, _) {
                                final fraction = peakMs == 0
                                    ? 0.0
                                    : months[i].listenedMs / peakMs;
                                return Container(
                                  height: 3 + 50 * fraction * t,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 2),
                                  decoration: BoxDecoration(
                                    color: months[i].listenedMs == peakMs &&
                                            peakMs > 0
                                        ? ink
                                        : ink.withValues(alpha: 0.32),
                                    borderRadius: BorderRadius.circular(1),
                                  ),
                                );
                              },
                            ),
                            const Gap(5),
                            Text(
                              months[i].month.length >= 7
                                  ? months[i].month.substring(5, 7)
                                  : months[i].month,
                              style: wrappedMono(
                                size: 7,
                                color: ink.withValues(alpha: 0.7),
                                letterSpacing: 0.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const Gap(18),
          WrappedDashedRule(color: ink.withValues(alpha: 0.26)),
          const Gap(16),
        ],
        if (total > 0)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _ShareStamp(percent: (share * 100).round(), ink: ink),
              const Gap(16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _script(
                      'and you tend to finish things',
                      ink.withValues(alpha: 0.82),
                      size: 27,
                    ),
                    const Gap(2),
                    _mono(
                      '${summary.completed} FINISHED · '
                      '${summary.skippedEarly} SKIPPED EARLY',
                      ink.withValues(alpha: 0.8),
                      size: 8,
                      letterSpacing: 1,
                    ),
                    const Gap(8),
                    Container(
                      height: 6,
                      color: ink.withValues(alpha: 0.18),
                      alignment: Alignment.centerLeft,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: share),
                        duration: disabled
                            ? Duration.zero
                            : const Duration(milliseconds: 900),
                        curve: Curves.easeOutCubic,
                        builder: (context, value, _) => FractionallySizedBox(
                          widthFactor: value.clamp(0, 1),
                          heightFactor: 1,
                          child: ColoredBox(color: ink),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        if (streak > 1) ...[
          const Gap(18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              border: Border.all(color: ink.withValues(alpha: 0.28)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.local_fire_department,
                  size: 16,
                  color: ink.withValues(alpha: 0.85),
                ),
                const Gap(8),
                Expanded(
                  child: Text(
                    'And you kept coming back: $streak days in a row at your longest.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      fontStyle: FontStyle.italic,
                      color: ink.withValues(alpha: 0.86),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _FinaleChapter extends HookWidget {
  final int year;
  final WrappedSummary summary;
  final int minutes;
  final bool estimated;
  final List<WrappedTopTrack> tracks;
  final List<WrappedTopArtist> artists;
  final List<WrappedTopAlbum> albums;
  final String? topArtistImageUrl;
  final Color ink;
  final VoidCallback onShowRecap;
  final VoidCallback onOpenRadio;
  final VoidCallback onReplay;

  const _FinaleChapter({
    required this.year,
    required this.summary,
    required this.minutes,
    required this.estimated,
    required this.tracks,
    required this.artists,
    required this.albums,
    this.topArtistImageUrl,
    required this.ink,
    required this.onShowRecap,
    required this.onOpenRadio,
    required this.onReplay,
  });

  @override
  Widget build(BuildContext context) {
    final posterKey = useMemoized(() => GlobalKey());
    final saving = useState<bool>(false);
    final saved = useState<bool>(false);
    final saveFailed = useState<bool>(false);

    // Poster is a solid print card: the chapter ink becomes the paper,
    // its opposite the print. Captured by the RepaintBoundary below.
    final posterBg = ink;
    final posterInk = wrappedInkOn(ink);
    final posterCovers = <String?>[
      if (tracks.isNotEmpty) tracks.first.imageUrl,
      if (topArtistImageUrl != null) topArtistImageUrl,
      if (albums.isNotEmpty) albums.first.imageUrl,
      for (final t in tracks.skip(1).take(2)) t.imageUrl,
    ];

    Future<void> savePoster() async {
      if (saving.value) return;
      saving.value = true;
      saved.value = false;
      saveFailed.value = false;
      try {
        final boundary = posterKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
        if (boundary == null) throw StateError('no poster to capture');
        // 1080 wide by 9:16 = 1920 tall, independent of the card size.
        final ratio = (1080 / boundary.size.width).clamp(1.0, 4.0);
        final image = await boundary.toImage(pixelRatio: ratio);
        final bytes = await image.toByteData(format: ImageByteFormat.png);
        if (bytes == null) throw StateError('capture failed');
        Directory? dir;
        try {
          dir = await getDownloadsDirectory();
        } catch (_) {
          dir = null;
        }
        dir ??= await getExternalStorageDirectory() ??
            await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/spotube-wrapped-$year.png');
        await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
        saved.value = true;
      } catch (_) {
        saveFailed.value = true;
      }
      saving.value = false;
    }

    Widget posterRow(
      String label,
      String title,
      String? imageUrl,
      String? imageLabel,
      IconData fallbackIcon,
      bool circular,
    ) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            _StoryCover(
              imageUrl: imageUrl,
              imageLabel: imageLabel,
              fallbackIcon: fallbackIcon,
              circular: circular,
              size: 40,
              ink: posterInk,
              tilt: -0.02,
            ),
            const Gap(10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _mono(
                    label,
                    posterInk.withValues(alpha: 0.66),
                    size: 7,
                    letterSpacing: 1.2,
                  ),
                  const Gap(1),
                  Text(
                    title,
                    style: wrappedDisplay(
                      size: 12,
                      color: posterInk,
                      height: 1.15,
                      letterSpacing: -0.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        _script("that's a wrap", ink, size: 42),
        const Gap(12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: RepaintBoundary(
            key: posterKey,
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: posterBg),
                    WrappedScene(
                      kind: WrappedSceneKind.poster,
                      from: posterBg,
                      to: posterBg,
                      ink: posterInk,
                      seed: 17,
                      showScrim: false,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: WrappedTape(
                              ink: posterInk,
                              width: 104,
                              height: 17,
                              angle: -0.035,
                            ),
                          ),
                          const Gap(12),
                          Row(
                            children: [
                              _mono(
                                'SPOTUBE WRAPPED',
                                posterInk.withValues(alpha: 0.72),
                                size: 8,
                                letterSpacing: 1.3,
                              ),
                              const Spacer(),
                              _mono(
                                '$year',
                                posterInk,
                                size: 11,
                                letterSpacing: 0.6,
                              ),
                            ],
                          ),
                          const Gap(6),
                          _script('your year in sound', posterInk, size: 34),
                          AnimatedWrappedCount(
                            value: minutes,
                            format: wrappedCount,
                            duration: const Duration(milliseconds: 1100),
                            builder: (text) => FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                estimated ? '~$text' : text,
                                style: wrappedDisplay(
                                  size: 62,
                                  color: posterInk,
                                  height: 0.9,
                                  letterSpacing: -2.8,
                                ),
                              ),
                            ),
                          ),
                          _mono(
                            estimated
                                ? 'MINUTES PLAYED (SOME EST.)'
                                : 'MINUTES PLAYED',
                            posterInk.withValues(alpha: 0.74),
                            size: 8,
                            letterSpacing: 1.2,
                          ),
                          const Gap(10),
                          WrappedContactSheet(
                            urls: posterCovers,
                            ink: posterInk,
                            size: 38,
                            maxItems: 5,
                          ),
                          const Gap(10),
                          WrappedDashedRule(
                            color: posterInk.withValues(alpha: 0.3),
                          ),
                          const Gap(4),
                          if (tracks.isNotEmpty)
                            posterRow(
                              'TOP SONG',
                              tracks.first.trackName ?? 'Unknown',
                              tracks.first.imageUrl,
                              null,
                              Icons.music_note,
                              false,
                            ),
                          if (artists.isNotEmpty)
                            posterRow(
                              'TOP ARTIST',
                              artists.first.artistName ?? 'Unknown artist',
                              topArtistImageUrl,
                              wrappedInitials(artists.first.artistName ?? '?'),
                              Icons.person,
                              true,
                            ),
                          if (albums.isNotEmpty)
                            posterRow(
                              'TOP ALBUM',
                              albums.first.albumName ?? 'Unknown',
                              albums.first.imageUrl,
                              null,
                              Icons.album,
                              false,
                            ),
                          const Spacer(),
                          WrappedDashedRule(
                            color: posterInk.withValues(alpha: 0.3),
                          ),
                          const Gap(6),
                          Row(
                            children: [
                              Expanded(
                                child: _mono(
                                  '${wrappedCount(summary.activeDays)} ACTIVE DAYS',
                                  posterInk.withValues(alpha: 0.7),
                                  size: 7,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              _mono(
                                'MADE LOCALLY',
                                posterInk.withValues(alpha: 0.7),
                                size: 7,
                                letterSpacing: 0.8,
                              ),
                            ],
                          ),
                          const Gap(7),
                          SizedBox(
                            height: 16,
                            width: 118,
                            child: CustomPaint(
                              painter: _BarcodePainter(
                                ink: posterInk,
                                seed: year,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const Gap(20),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            PrimaryButton(
              onPressed: onShowRecap,
              child: const Text('See full recap'),
            ),
            SecondaryButton(
              onPressed: saving.value ? null : savePoster,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    saving.value ? Icons.hourglass_empty : Icons.download,
                    size: 16,
                  ),
                  const Gap(6),
                  Text(saving.value ? 'Saving…' : 'Save this poster'),
                ],
              ),
            ),
            SecondaryButton(
              onPressed: onReplay,
              child: const Text('Replay story'),
            ),
            SecondaryButton(
              onPressed: onOpenRadio,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [Icon(Icons.radio, size: 16), Gap(6), Text('Radio')],
              ),
            ),
          ],
        ),
        if (saved.value) ...[
          const Gap(12),
          Text(
            'Saved. Go show someone.',
            style: TextStyle(
              fontSize: 12,
              fontStyle: FontStyle.italic,
              color: ink.withValues(alpha: 0.9),
            ),
          ),
        ],
        if (saveFailed.value) ...[
          const Gap(12),
          Text(
            "Couldn't save a copy here — a screenshot works too.",
            style: TextStyle(
              fontSize: 12,
              fontStyle: FontStyle.italic,
              color: ink.withValues(alpha: 0.9),
            ),
          ),
        ],
        const Gap(14),
        Text(
          'Built from listens recorded on this device. Nothing was sent anywhere to make this.',
          textAlign: TextAlign.center,
          style: wrappedMono(
            size: 8,
            color: ink.withValues(alpha: 0.7),
            letterSpacing: 0.4,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}
