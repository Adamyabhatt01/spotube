import 'dart:async' show Timer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageByteFormat, ImageFilter;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/assets.gen.dart';
import 'package:spotube/components/image/universal_image.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_ui.dart';
import 'package:spotube/provider/history/wrapped.dart';
import 'package:spotube/services/theme_ui/artwork_palette.dart';
import 'package:spotube/services/theme_ui/artwork_palette_provider.dart';

/// Spotify-Wrapped-style story for the music recap: one insight per
/// full-screen chapter ("Play your Wrapped story" on the recap page).
///
/// Chapters are built only from the same local-only providers the recap
/// uses; a chapter whose data is absent is simply skipped. Spotlight
/// chapters are art-directed from the artwork itself — colours sampled
/// from the cover (theme palette as fallback) and the cover blurred
/// behind the text — so each chapter's palette belongs to the music.
/// Autoplay (5s/chapter, longer where a chapter needs it) starts when
/// the story opens, pauses on the first navigation interaction, and
/// never runs for reduced-motion users (who still get every chapter by
/// tap/swipe/keys, and the countdown's final state immediately).
typedef _StoryChapter = ({
  Widget child,
  Color from,
  Color to,
  bool interactive,
  int seconds,
  String? backgroundImageUrl,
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
}) {
  return Text(
    text,
    style: TextStyle(
      fontFamily: 'Ubuntu Mono',
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      color: color,
    ),
  );
}

/// Handwritten voice: the bundled Cookie script, used sparingly for
/// marginalia — the bits a person would scribble on the poster.
Widget _script(String text, Color color, {double size = 32}) {
  return Text(
    text,
    style: TextStyle(
      fontFamily: 'Cookie',
      fontSize: size,
      fontWeight: FontWeight.w500,
      color: color,
    ),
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

    // Cover-sampled colours for the spotlight chapters. Extraction is
    // cached and downscaled (see artwork_palette.dart); until a palette
    // lands, the theme chart palette carries the chapter.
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
        chapterIndex.value = 0;
        playing.value = true;
      },
    );
    final safeIndex = chapters.isEmpty
        ? 0
        : math.min(chapterIndex.value, chapters.length - 1);
    final current = chapters[safeIndex];
    final ink = wrappedInkOn(Color.lerp(current.from, current.to, 0.5)!);
    final screenSize = MediaQuery.of(context).size;

    void next() {
      playing.value = false;
      if (safeIndex < chapters.length - 1) {
        chapterIndex.value = safeIndex + 1;
      }
    }

    void prev() {
      playing.value = false;
      if (safeIndex > 0) chapterIndex.value = safeIndex - 1;
    }

    void togglePlay() {
      if (!playing.value && safeIndex >= chapters.length - 1) {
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
        child: Stack(
          children: [
            // Chapter scene: gradient, with the chapter's artwork
            // blurred behind it where there is artwork.
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 350),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale:
                        Tween<double>(begin: 0.985, end: 1).animate(animation),
                    child: child,
                  ),
                ),
                child: Stack(
                  key: ValueKey(safeIndex),
                  children: [
                    if (current.backgroundImageUrl != null)
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: ClipRect(
                            child: Transform.scale(
                              scale: 1.3,
                              child: ImageFiltered(
                                imageFilter: ImageFilter.blur(
                                  sigmaX: 26,
                                  sigmaY: 26,
                                ),
                                child: UniversalImage(
                                  path: current.backgroundImageUrl!,
                                  width: screenSize.width,
                                  height: screenSize.height,
                                  fit: BoxFit.cover,
                                  placeholder:
                                      Assets.images.albumPlaceholder.path,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: current.backgroundImageUrl != null
                                ? [
                                    current.from.withValues(alpha: 0.80),
                                    current.to.withValues(alpha: 0.90),
                                  ]
                                : [current.from, current.to],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Paper grain over the scene. Static paint, painted once.
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(painter: _GrainPainter(ink)),
                ),
              ),
            ),
            // Tap zones for chapters without controls of their own.
            if (!current.interactive) ...[
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: screenSize.width * 0.22,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: prev,
                ),
              ),
              Positioned(
                left: screenSize.width * 0.22,
                right: screenSize.width * 0.22,
                top: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: togglePlay,
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: screenSize.width * 0.22,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: next,
                ),
              ),
            ],
            // Chapter content, vertically centered in the viewport
            // (scrolls instead when text is enlarged or the screen
            // is short).
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 76, 24, 104),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: math.max(
                          0,
                          constraints.maxHeight - 180,
                        ),
                      ),
                      child: Align(
                        alignment: Alignment.center,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 860),
                          child: AnimatedSwitcher(
                            duration: disableAnimations
                                ? Duration.zero
                                : const Duration(milliseconds: 350),
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                              opacity: animation,
                              child: ScaleTransition(
                                scale: Tween<double>(begin: 0.985, end: 1)
                                    .animate(animation),
                                child: child,
                              ),
                            ),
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
            // Progress segments + close.
            Positioned(
              top: 0,
              left: 12,
              right: 12,
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          for (var i = 0; i < chapters.length; i++)
                            Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: Stack(
                                    children: [
                                      Container(
                                        height: 4,
                                        color: ink.withValues(alpha: 0.28),
                                      ),
                                      if (i < safeIndex)
                                        Container(
                                          height: 4,
                                          color: ink.withValues(alpha: 0.95),
                                        )
                                      else if (i == safeIndex)
                                        TweenAnimationBuilder<double>(
                                          key: ValueKey(
                                            'seg-$safeIndex-${playing.value}',
                                          ),
                                          tween: Tween(begin: 0, end: 1),
                                          duration: playing.value &&
                                                  !disableAnimations
                                              ? Duration(
                                                  seconds: current.seconds,
                                                )
                                              : Duration.zero,
                                          curve: Curves.linear,
                                          builder: (context, t, _) =>
                                              FractionallySizedBox(
                                            alignment: Alignment.centerLeft,
                                            widthFactor: t.clamp(0, 1),
                                            child: Container(
                                              height: 4,
                                              color:
                                                  ink.withValues(alpha: 0.95),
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
                    ),
                    const Gap(8),
                    Semantics(
                      label: 'Close story',
                      button: true,
                      child: IconButton.ghost(
                        icon: Icon(Icons.close, size: 22, color: ink),
                        onPressed: onClose,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Prev / pause / next.
            Positioned(
              bottom: 12,
              left: 0,
              right: 0,
              child: SafeArea(
                top: false,
                child: Row(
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
                        onPressed: prev,
                      ),
                    ),
                    Semantics(
                      label: playing.value ? 'Pause story' : 'Play story',
                      button: true,
                      child: IconButton.ghost(
                        icon: Icon(
                          playing.value ? Icons.pause : Icons.play_arrow,
                          size: 26,
                          color: ink,
                        ),
                        onPressed: togglePlay,
                      ),
                    ),
                    Semantics(
                      label: 'Next chapter',
                      button: true,
                      enabled: safeIndex < chapters.length - 1,
                      child: IconButton.ghost(
                        enabled: safeIndex < chapters.length - 1,
                        icon: Icon(
                          Icons.chevron_right,
                          size: 28,
                          color: ink.withValues(
                            alpha: safeIndex < chapters.length - 1 ? 1 : 0.4,
                          ),
                        ),
                        onPressed: next,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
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

    Color inkFor(int a, int b) => wrappedInkOn(Color.lerp(c(a), c(b), 0.5)!);

    final s = summary;
    if (s == null || s.totalEvents == 0) {
      final pair = pairFor(null, 0, 2);
      return [
        (
          child: _EmptyChapter(
            year: year,
            ink: inkFor(0, 2),
            onPreviousYear: onPreviousYear,
          ),
          from: pair.from,
          to: pair.to,
          interactive: onPreviousYear != null,
          seconds: 5,
          backgroundImageUrl: null,
        ),
      ];
    }

    final minutes = (s.totalListenedMsEstimated / 60000).round();
    final chapters = <_StoryChapter>[];

    chapters.add((
      child: _IntroChapter(
        year: year,
        summary: s,
        minutes: minutes,
        estimated: s.totalListenedMsEstimated != s.totalListenedMs,
        ink: inkFor(0, 2),
      ),
      from: c(0),
      to: c(2),
      interactive: false,
      seconds: 6,
      backgroundImageUrl: null,
    ));

    chapters.add((
      child: _BreadthChapter(summary: s, ink: inkFor(1, 4)),
      from: c(1),
      to: c(4),
      interactive: false,
      seconds: 6,
      backgroundImageUrl: null,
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
          ink: wrappedInkOn(Color.lerp(pair.from, pair.to, 0.5)!),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: 6,
        backgroundImageUrl: url,
      ));
    }

    if (tracks.length >= 3) {
      final top = tracks.take(5).toList();
      final pair = pairFor(top.first.imageUrl, 0, 1);
      chapters.add((
        child: _CountdownChapter(
          tracks: top,
          totalMs: s.totalListenedMsEstimated,
          ink: wrappedInkOn(Color.lerp(pair.from, pair.to, 0.5)!),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: top.length + 3,
        backgroundImageUrl: top.first.imageUrl,
      ));
    } else if (tracks.isNotEmpty) {
      final t = tracks.first;
      final pair = pairFor(t.imageUrl, 0, 1);
      chapters.add((
        child: _SpotlightChapter(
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
          ink: wrappedInkOn(Color.lerp(pair.from, pair.to, 0.5)!),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: 5,
        backgroundImageUrl: t.imageUrl,
      ));
    }

    if (artists.isNotEmpty) {
      final a = artists.first;
      final pair = pairFor(topArtistImageUrl, 1, 2);
      chapters.add((
        child: _SpotlightChapter(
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
          ink: wrappedInkOn(Color.lerp(pair.from, pair.to, 0.5)!),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: 5,
        backgroundImageUrl: topArtistImageUrl,
      ));
    }

    if (albums.isNotEmpty) {
      final a = albums.first;
      final pair = pairFor(a.imageUrl, 2, 3);
      chapters.add((
        child: _SpotlightChapter(
          eyebrow: 'THE RECORD',
          title: a.albumName ?? 'Unknown',
          subtitle: null,
          detail:
              _shareDetail(a.plays, a.listenedMs, s.totalListenedMsEstimated),
          imageUrl: a.imageUrl,
          fallbackIcon: Icons.album,
          ink: wrappedInkOn(Color.lerp(pair.from, pair.to, 0.5)!),
        ),
        from: pair.from,
        to: pair.to,
        interactive: false,
        seconds: 5,
        backgroundImageUrl: a.imageUrl,
      ));
    }

    if (clock.any((b) => b.plays > 0)) {
      chapters.add((
        child: _ClockChapter(buckets: clock, ink: inkFor(4, 5)),
        from: c(4),
        to: c(5),
        interactive: true,
        seconds: 7,
        backgroundImageUrl: null,
      ));
    }

    final session = longestSession;
    if (session != null) {
      chapters.add((
        child: _LongestSessionChapter(session: session, ink: inkFor(3, 5)),
        from: c(3),
        to: c(5),
        interactive: false,
        seconds: 5,
        backgroundImageUrl: null,
      ));
    }

    if (bestMonth.isNotEmpty || s.completed + s.skippedEarly > 0) {
      chapters.add((
        child: _HabitsChapter(
          summary: s,
          bestMonth: bestMonth,
          streak: streak,
          ink: inkFor(3, 4),
        ),
        from: c(3),
        to: c(4),
        interactive: false,
        seconds: 6,
        backgroundImageUrl: null,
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
        ink: inkFor(0, 5),
        onShowRecap: onShowRecap,
        onOpenRadio: onOpenRadio,
        onReplay: onReplay,
      ),
      from: c(0),
      to: c(5),
      interactive: true,
      seconds: 5,
      backgroundImageUrl: null,
    ));

    return chapters;
  }
}

/// Static paper grain: ~1,400 seeded specks at very low alpha. Painted
/// once per chapter (shouldRepaint only on ink change) under a
/// RepaintBoundary, so it costs nothing during chapter transitions.
class _GrainPainter extends CustomPainter {
  final Color ink;

  const _GrainPainter(this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(7);
    final paint = Paint();
    for (var i = 0; i < 1400; i++) {
      final alpha = 0.02 + random.nextDouble() * 0.05;
      paint.color = (random.nextBool() ? ink : const Color(0xFF000000))
          .withValues(alpha: alpha);
      canvas.drawCircle(
        Offset(random.nextDouble() * size.width,
            random.nextDouble() * size.height),
        0.6 + random.nextDouble() * 0.9,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_GrainPainter old) => old.ink != ink;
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
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(circular ? size / 2 : 20),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF000000).withValues(alpha: 0.22),
                blurRadius: 24,
                offset: const Offset(0, 12),
              ),
            ],
          ),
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
              : Center(
                  child: imageLabel != null
                      ? Text(imageLabel!).x5Large().bold.call(color: ink)
                      : Icon(fallbackIcon, size: size * 0.38, color: ink),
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: ink.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: ink),
          const Gap(6),
          AnimatedWrappedCount(
            value: countValue,
            format: wrappedCount,
            builder: (text) => Text(text).small().semiBold.call(color: ink),
          ),
          const Gap(4),
          Text(label).xSmall.call(color: ink.withValues(alpha: 0.85)),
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
        _script('nothing here… yet', ink, size: 40),
        const Gap(20),
        Icon(Icons.music_off, size: 56, color: ink.withValues(alpha: 0.85)),
        const Gap(20),
        _mono('SPOTUBE WRAPPED', ink.withValues(alpha: 0.85)),
        const Gap(12),
        Text('No listening recorded in $year — yet.')
            .xLarge()
            .bold
            .call(color: ink, height: 1.15)
            .textCenter,
        const Gap(12),
        const Text(
          "Play something you love. We'll keep count, quietly, on this device.",
        ).small.call(color: ink.withValues(alpha: 0.85)).textCenter,
        if (onPreviousYear != null) ...[
          const Gap(24),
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

  const _IntroChapter({
    required this.year,
    required this.summary,
    required this.minutes,
    required this.estimated,
    required this.ink,
  });

  @override
  Widget build(BuildContext context) {
    final days = minutes ~/ 1440;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _script('your year, on repeat', ink, size: 38),
        const Gap(14),
        _mono('SPOTUBE WRAPPED • $year', ink.withValues(alpha: 0.85)),
        const Gap(10),
        AnimatedWrappedCount(
          value: minutes,
          format: wrappedCount,
          duration: const Duration(milliseconds: 1300),
          builder: (text) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(estimated ? '~$text' : text)
                .x5Large()
                .bold
                .call(color: ink, height: 1.05),
          ),
        ),
        Text(estimated ? 'minutes played · some estimated' : 'minutes played')
            .large
            .call(color: ink.withValues(alpha: 0.85)),
        if (days >= 1) ...[
          const Gap(12),
          Text(
            "That's roughly $days ${days == 1 ? 'day' : 'days'} of your life spent listening.",
          ).small.call(color: ink.withValues(alpha: 0.9)),
        ],
        const Gap(20),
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
    Widget row(IconData icon, int value, String label, int delay) {
      return WrappedReveal(
        delayMs: delay,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ink.withValues(alpha: 0.18)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 22, color: ink),
              const Gap(14),
              AnimatedWrappedCount(
                value: value,
                format: wrappedCount,
                builder: (text) => Text(text).xLarge().bold.call(color: ink),
              ),
              const Gap(10),
              Expanded(
                child:
                    Text(label).small.call(color: ink.withValues(alpha: 0.9)),
              ),
            ],
          ),
        ),
      );
    }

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _mono('OUT AND ABOUT', ink.withValues(alpha: 0.85)),
        const Gap(10),
        const Text('You went looking.\nAnd you found a lot.')
            .xLarge()
            .bold
            .call(color: ink, height: 1.15),
        const Gap(24),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            children: [
              row(Icons.person, summary.distinctArtists, 'different artists',
                  100),
              const Gap(10),
              row(Icons.music_note, summary.distinctTracks, 'different songs',
                  200),
              const Gap(10),
              row(Icons.album, summary.distinctAlbums, 'different albums', 300),
              const Gap(10),
              row(Icons.calendar_month, summary.activeDays,
                  'days with music in them', 400),
            ],
          ),
        ),
        if (insight != null) ...[
          const Gap(20),
          Text(insight).small.call(
              color: ink.withValues(alpha: 0.9),
              fontStyle: FontStyle.italic,
              height: 1.35),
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
    Widget entry(String label, WrappedMoment moment, IconData icon) {
      final artist = wrappedArtistNames(moment.artistNames);
      final detail = [
        if (artist.isNotEmpty) artist,
        wrappedMonthYear(moment.atMs),
      ].join(' · ');
      return Row(
        children: [
          _StoryCover(
            imageUrl: moment.imageUrl,
            fallbackIcon: icon,
            size: 64,
            ink: ink,
            tilt: -0.02,
          ),
          const Gap(14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _mono(label, ink.withValues(alpha: 0.75), size: 10),
                const Gap(3),
                Text(moment.trackName ?? 'Unknown')
                    .large()
                    .bold
                    .call(color: ink, height: 1.15)
                    .ellipsis,
                const Gap(2),
                Text(detail)
                    .xSmall
                    .call(color: ink.withValues(alpha: 0.85))
                    .ellipsis,
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _mono('THE BOOKENDS', ink.withValues(alpha: 0.85)),
        const Gap(10),
        const Text('Your year had a first song.\nAnd a last one.')
            .xLarge()
            .bold
            .call(color: ink, height: 1.15),
        const Gap(24),
        if (first != null) entry('FIRST', first!, Icons.play_circle_outline),
        if (first != null && last != null) const Gap(20),
        if (last != null) entry('LAST', last!, Icons.stop_circle_outlined),
      ],
    );
  }
}

class _LongestSessionChapter extends StatelessWidget {
  final WrappedLongestSession session;
  final Color ink;

  const _LongestSessionChapter({required this.session, required this.ink});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _mono('ONE LONG STRETCH', ink.withValues(alpha: 0.85)),
        const Gap(10),
        const Text('You really settled in.')
            .xLarge()
            .bold
            .call(color: ink, height: 1.15),
        const Gap(24),
        Row(
          children: [
            Icon(Icons.nightlight_round, size: 36, color: ink),
            const Gap(16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(wrappedDuration(session.listenedMs))
                        .x5Large()
                        .bold
                        .call(color: ink, height: 1.05),
                  ),
                  const Gap(4),
                  Text('${session.plays} plays in one session')
                      .small
                      .call(color: ink.withValues(alpha: 0.9)),
                  const Gap(4),
                  _mono(
                    wrappedMonthYear(session.startedAtMs).toUpperCase(),
                    ink.withValues(alpha: 0.8),
                    size: 10,
                  ),
                ],
              ),
            ),
          ],
        ),
        const Gap(18),
        const Text(
          'Measured listening time, grouped by app session. Pauses and skips are not counted.',
        ).xSmall.call(color: ink.withValues(alpha: 0.8)),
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
        const Gap(6),
        _mono(
          'YOUR FIVE MOST-PLAYED SONGS',
          ink.withValues(alpha: 0.8),
          size: 10,
        ),
        const Gap(28),
        Stack(
          alignment: Alignment.center,
          children: [
            Text(
              '#$rank',
              style: TextStyle(
                fontSize: isFinal ? 190 : 150,
                fontWeight: FontWeight.w800,
                height: 1,
                color: ink.withValues(alpha: 0.16),
              ),
            ),
            TweenAnimationBuilder<double>(
              key: ValueKey(track.trackId ?? track.trackName ?? rank),
              tween: Tween(begin: disabled ? 1 : 0.92, end: 1),
              duration:
                  disabled ? Duration.zero : const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Transform.scale(
                scale: t,
                child: child,
              ),
              child: _StoryCover(
                imageUrl: track.imageUrl,
                fallbackIcon: Icons.music_note,
                size: isFinal ? 210 : 160,
                ink: ink,
                tilt: isFinal ? -0.02 : 0.015,
              ),
            ),
          ],
        ),
        const Gap(20),
        Text(track.trackName ?? 'Unknown')
            .xLarge()
            .bold
            .call(color: ink, height: 1.15)
            .textCenter,
        const Gap(6),
        Text(wrappedArtistNames(track.artistNames))
            .large
            .call(color: ink.withValues(alpha: 0.85))
            .textCenter,
        const Gap(10),
        _mono(
          _shareDetail(track.plays, track.listenedMs, totalMs).toUpperCase(),
          ink.withValues(alpha: 0.95),
          size: 12,
          letterSpacing: 1.2,
        ),
        const Gap(18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < order.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Container(
                  width: i == step.value ? 18 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: ink.withValues(
                      alpha: i <= step.value ? 0.95 : 0.3,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SpotlightChapter extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 700;
        final cover = _StoryCover(
          imageUrl: imageUrl,
          imageLabel: imageLabel,
          fallbackIcon: fallbackIcon,
          circular: circular,
          size: wide ? 240 : 200,
          ink: ink,
          tilt: -0.02,
        );
        final text = Column(
          crossAxisAlignment:
              wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            _mono(eyebrow, ink.withValues(alpha: 0.85)),
            const Gap(12),
            Text(title).xLarge().bold.call(color: ink, height: 1.15).textCenter,
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const Gap(8),
              Text(subtitle!)
                  .large
                  .call(color: ink.withValues(alpha: 0.85))
                  .textCenter,
            ],
            const Gap(14),
            Text(detail)
                .small()
                .semiBold
                .call(color: ink.withValues(alpha: 0.95))
                .textCenter,
            if (alsoOnRepeat != null) ...[
              const Gap(16),
              Text('also on repeat: $alsoOnRepeat')
                  .small
                  .call(
                    color: ink.withValues(alpha: 0.8),
                    fontStyle: FontStyle.italic,
                  )
                  .textCenter,
            ],
          ],
        );
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              cover,
              const Gap(28),
              Expanded(child: text),
            ],
          );
        }
        return Column(
          children: [cover, const Gap(24), text],
        );
      },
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

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outer = math.min(size.width, size.height) / 2 - 8;
    final inner = outer * 0.6;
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
      MediaQuery.of(context).size.width - 48,
      300.0,
    );

    return Column(
      children: [
        _mono('WHEN YOU LISTEN', ink.withValues(alpha: 0.85)),
        const Gap(12),
        const Text('Your days have a soundtrack.')
            .xLarge()
            .bold
            .call(color: ink, height: 1.15)
            .textCenter,
        const Gap(10),
        Text(daypartLine)
            .small
            .call(
              color: ink.withValues(alpha: 0.9),
              fontStyle: FontStyle.italic,
              height: 1.35,
            )
            .textCenter,
        const Gap(24),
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
                      _mono(
                        WrappedListeningClock.hourLabel(selected.value),
                        ink,
                        size: 30,
                        letterSpacing: 0,
                      ),
                      const Gap(4),
                      Text(
                        '${plays[selected.value]} plays'
                        '${selMs > 0 ? ' · ${wrappedMinutes(selMs)}m' : ''}',
                      ).xSmall.call(color: ink.withValues(alpha: 0.85)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const Gap(14),
        _mono(
          selected.value == peak
              ? 'YOUR PEAK HOUR'
              : 'TAP THE CLOCK TO LOOK AROUND',
          ink.withValues(alpha: 0.8),
          size: 10,
        ),
      ],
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
        _mono('THE SHAPE OF IT', ink.withValues(alpha: 0.85)),
        const Gap(16),
        if (bestMonth.isNotEmpty) ...[
          _script('your biggest month', ink, size: 34),
          const Gap(8),
          Text(wrappedMonthLabel(bestMonth.first.month))
              .xLarge()
              .bold
              .call(color: ink, height: 1.1),
          const Gap(6),
          Text(
            '${wrappedMinutes(bestMonth.first.listenedMs)} minutes · '
            '${bestMonth.first.plays} plays. ${months.length} months with music in them.',
          ).small.call(color: ink.withValues(alpha: 0.9)),
          const Gap(20),
          if (months.length >= 3)
            SizedBox(
              height: 92,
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
                                  height: 4 + 56 * fraction * t,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: months[i].listenedMs == peakMs &&
                                            peakMs > 0
                                        ? ink
                                        : ink.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                );
                              },
                            ),
                            const Gap(5),
                            Text(
                              months[i].month.length >= 7
                                  ? months[i].month.substring(5, 7)
                                  : months[i].month,
                            ).xSmall.call(
                                  color: ink.withValues(alpha: 0.8),
                                ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const Gap(28),
        ],
        if (total > 0) ...[
          const Text('And you tend to finish things').small.call(
                color: ink.withValues(alpha: 0.9),
                fontStyle: FontStyle.italic,
              ),
          const Gap(6),
          AnimatedWrappedCount(
            value: (share * 100).round(),
            format: (v) => '$v%',
            builder: (text) =>
                Text(text).xLarge().bold.call(color: ink, height: 1.1),
          ),
          const Gap(6),
          Text(
            '${summary.completed} finished · ${summary.skippedEarly} skipped early',
          ).small.call(color: ink.withValues(alpha: 0.9)),
          const Gap(14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Stack(
              children: [
                Container(
                  height: 10,
                  color: ink.withValues(alpha: 0.25),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: share),
                  duration: disabled
                      ? Duration.zero
                      : const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: value.clamp(0, 1),
                    child: Container(height: 10, color: ink),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (streak > 1) ...[
          const Gap(22),
          Text(
            'And you kept coming back: $streak days in a row at your longest.',
          ).small.call(
                color: ink.withValues(alpha: 0.9),
                fontStyle: FontStyle.italic,
                height: 1.35,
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

    Future<void> savePoster() async {
      if (saving.value) return;
      saving.value = true;
      saved.value = false;
      saveFailed.value = false;
      try {
        final boundary = posterKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
        if (boundary == null) throw StateError('no poster to capture');
        final image = await boundary.toImage(pixelRatio: 3);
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
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            _StoryCover(
              imageUrl: imageUrl,
              imageLabel: imageLabel,
              fallbackIcon: fallbackIcon,
              circular: circular,
              size: 44,
              ink: posterInk,
              tilt: -0.03,
            ),
            const Gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _mono(
                    label,
                    posterInk.withValues(alpha: 0.7),
                    size: 10,
                  ),
                  const Gap(2),
                  Text(title).small().semiBold.call(color: posterInk).ellipsis,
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
        const Gap(16),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: RepaintBoundary(
            key: posterKey,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              decoration: BoxDecoration(
                color: posterBg,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF000000).withValues(alpha: 0.25),
                    blurRadius: 30,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Transform.rotate(
                      angle: -0.04,
                      child: Container(
                        width: 120,
                        height: 20,
                        color: posterInk.withValues(alpha: 0.16),
                      ),
                    ),
                  ),
                  const Gap(14),
                  _mono(
                    'SPOTUBE WRAPPED • $year',
                    posterInk.withValues(alpha: 0.75),
                    size: 10,
                  ),
                  const Gap(10),
                  _script('your year in sound', posterInk, size: 36),
                  const Gap(6),
                  AnimatedWrappedCount(
                    value: minutes,
                    format: wrappedCount,
                    duration: const Duration(milliseconds: 1100),
                    builder: (text) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(estimated ? '~$text' : text)
                          .x5Large()
                          .bold
                          .call(color: posterInk, height: 1.05),
                    ),
                  ),
                  _mono(
                    estimated ? 'MINUTES PLAYED (SOME EST.)' : 'MINUTES PLAYED',
                    posterInk.withValues(alpha: 0.8),
                    size: 10,
                  ),
                  const Gap(12),
                  Divider(color: posterInk.withValues(alpha: 0.25)),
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
                  const Gap(10),
                  _mono(
                    '${wrappedCount(summary.activeDays)} ACTIVE DAYS · MADE LOCALLY',
                    posterInk.withValues(alpha: 0.75),
                    size: 10,
                  ),
                ],
              ),
            ),
          ),
        ),
        const Gap(24),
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
          const Text('Saved. Go show someone.').small.call(
              color: ink.withValues(alpha: 0.9), fontStyle: FontStyle.italic),
        ],
        if (saveFailed.value) ...[
          const Gap(12),
          const Text("Couldn't save a copy here — a screenshot works too.")
              .small
              .call(
                  color: ink.withValues(alpha: 0.9),
                  fontStyle: FontStyle.italic),
        ],
        const Gap(16),
        const Text(
          'Built from listens recorded on this device. Nothing was sent anywhere to make this.',
        ).xSmall.call(color: ink.withValues(alpha: 0.75)).textCenter,
      ],
    );
  }
}
