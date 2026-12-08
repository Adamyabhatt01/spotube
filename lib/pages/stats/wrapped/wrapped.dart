import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/components/titlebar/titlebar.dart';
import 'package:spotube/modules/theme_ui/theme_ui_host.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_art.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_story.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_ui.dart';
import 'package:spotube/provider/history/wrapped.dart';
import 'package:spotube/provider/metadata_plugin/artist/artist.dart';
import 'package:spotube/services/theme_ui/artwork_palette_provider.dart';
import 'package:spotube/utils/theme_converter.dart';

/// Spotify-Wrapped-style recap, **local-only**, computed from append-only
/// `listen_event_table` rows Spotube recorded. Spotify-style metrics, but
/// provider-dependent fields (genre, isrc, release date, …) are shown only
/// when the active metadata provider supplied them; unknowns are never
/// invented. Counts reflect listening recorded by Spotube since the version
/// that introduced `listen_event_table`; legacy rows are flagged/estimated.
@RoutePage()
class StatsWrappedPage extends HookConsumerWidget {
  static const name = 'stats_wrapped';

  const StatsWrappedPage({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final now = DateTime.now();
    final year = useState<int>(now.year);
    final showAllNumbers = useState<bool>(false);
    final window = WrappedWindow.calendarYear(year.value);

    final summary = ref.watch(wrappedSummaryProvider(window));
    final topTracks = ref.watch(wrappedTopTracksProvider(window));
    final topArtists = ref.watch(wrappedTopArtistsProvider(window));
    final topAlbums = ref.watch(wrappedTopAlbumsProvider(window));
    final clock = ref.watch(wrappedListeningClockProvider(window));
    final bestMonth = ref.watch(wrappedBestMonthProvider(window));
    final firstLast = ref.watch(wrappedFirstLastProvider(window));
    final listeningDays = ref.watch(wrappedListeningDaysProvider(window));
    final earliestYear = ref.watch(wrappedEarliestYearProvider);

    final scheme = Theme.of(context).colorScheme;
    final palette = ThemeConverter.chartPalette(
      primary: scheme.primary,
      secondary: scheme.secondary,
      accent: scheme.accent,
      destructive: scheme.destructive,
      brightness: scheme.brightness,
    );

    String mins(int ms) => wrappedMinutes(ms);

    /// Largest available artist image from the metadata provider, or null
    /// when the plugin is unavailable / has no image. Stats stay local; only
    /// this artwork lookup touches the provider.
    String? artistImage(String artistId) {
      final artist =
          ref.watch(metadataPluginArtistProvider(artistId)).asData?.value;
      final images = artist?.images;
      if (images == null || images.isEmpty) return null;
      final sorted = [...images]
        ..sort((a, b) => (a.width ?? 0).compareTo(b.width ?? 0));
      return sorted.last.url;
    }

    final s = summary.asData?.value;
    final tracks = topTracks.asData?.value ?? const <WrappedTopTrack>[];
    final artists = topArtists.asData?.value ?? const <WrappedTopArtist>[];
    final albums = topAlbums.asData?.value ?? const <WrappedTopAlbum>[];
    final topArtistImageUrl =
        artists.isNotEmpty && artists.first.artistId != 'unknown'
            ? artistImage(artists.first.artistId)
            : null;
    final moments = firstLast.asData?.value;
    final firstListen = moments?.first;
    final lastListen = moments?.last;
    final days = listeningDays.asData?.value ?? const <WrappedDay>[];
    final streak = wrappedLongestStreak(days.map((d) => d.date));
    final earliest = earliestYear.asData?.value ?? now.year;
    final coverUrls = <String?>[
      for (final t in tracks.take(4)) t.imageUrl,
      if (albums.isNotEmpty) albums.first.imageUrl,
    ];

    // Warm the palette cache while the recap is on screen so the story opens
    // with the year's own colours instead of the theme fallback for a beat.
    final paletteCache = ref.watch(themeUiPaletteCacheProvider);
    final preloadUrls = <String>{
      if (tracks.isNotEmpty && tracks.first.imageUrl != null)
        tracks.first.imageUrl!,
      if (topArtistImageUrl != null) topArtistImageUrl,
      if (albums.isNotEmpty && albums.first.imageUrl != null)
        albums.first.imageUrl!,
      if (firstListen?.imageUrl != null) firstListen!.imageUrl!,
      if (lastListen?.imageUrl != null) lastListen!.imageUrl!,
    }.toList();
    final preloadKey = preloadUrls.join('\n');
    useEffect(() {
      for (final url in preloadUrls) {
        unawaited(paletteCache.load(url));
      }
      return null;
    }, [preloadKey]);

    String momentDetail(WrappedMoment moment) {
      final artist = wrappedArtistNames(moment.artistNames);
      final when = wrappedMonthYear(moment.atMs);
      return artist.isEmpty ? when : '$artist · $when';
    }

    final hasContent = s != null && s.totalEvents > 0;

    Future<void> openStory() async {
      final result = await showWrappedStory(context, year: year.value);
      if (!context.mounted || result == null) return;
      year.value = result.year;
      if (result.openRadio) {
        context.navigateTo(const StatsRadioWrappedRoute());
      }
    }

    final minutes = s == null
        ? null
        : (s.totalListenedMsEstimated / 60000).round();

    final kpiGrid = summary.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Text('Error: $e').small().muted(),
      data: (s) => _KpiGrid(
        palette: palette,
        minutes: mins(s.totalListenedMsEstimated),
        streams: s.countedStreams,
        artists: s.distinctArtists,
        activeDays: s.activeDays,
      ),
    );

    final songsSection = WrappedRankedSection(
      title: 'Top songs',
      emptyLabel: 'No listening recorded yet.',
      accent: palette[0],
      items: [
        for (final t in tracks)
          WrappedRankItem(
            title: t.trackName ?? 'Unknown',
            subtitle: wrappedArtistNames(t.artistNames),
            metric: '${t.plays} plays',
            secondaryMetric: '${mins(t.listenedMs)}m',
            imageUrl: t.imageUrl,
            progress: wrappedRatio(
              t.listenedMs,
              wrappedMax(tracks.map((e) => e.listenedMs)),
            ),
          ),
      ],
    );

    final artistsSection = WrappedRankedSection(
      title: 'Top artists',
      emptyLabel: 'No listening recorded yet.',
      accent: palette[1],
      items: [
        for (var i = 0; i < artists.length; i++)
          WrappedRankItem(
            title: artists[i].artistName ?? 'Unknown artist',
            metric: '${artists[i].plays} plays',
            secondaryMetric: '${mins(artists[i].listenedMs)}m',
            imageUrl: i < 10 && artists[i].artistId != 'unknown'
                ? artistImage(artists[i].artistId)
                : null,
            imageLabel: wrappedInitials(artists[i].artistName ?? '?'),
            circularImage: true,
            progress: wrappedRatio(
              artists[i].listenedMs,
              wrappedMax(artists.map((e) => e.listenedMs)),
            ),
          ),
      ],
    );

    final albumsSection = WrappedRankedSection(
      title: 'Top albums',
      emptyLabel: 'No listening recorded yet.',
      accent: palette[2],
      items: [
        for (final a in albums)
          WrappedRankItem(
            title: a.albumName ?? 'Unknown',
            metric: '${a.plays} plays',
            secondaryMetric: '${mins(a.listenedMs)}m',
            imageUrl: a.imageUrl,
            fallbackIcon: Icons.album,
            progress: wrappedRatio(
              a.listenedMs,
              wrappedMax(albums.map((e) => e.listenedMs)),
            ),
          ),
      ],
    );

    final bestMonthSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WrappedSectionHeader(title: 'Best month', accent: palette[3]),
        const Gap(8),
        bestMonth.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (e, _) => Text('Error: $e').small().muted(),
          data: (items) => items.isEmpty
              ? const WrappedEmptyState(message: 'No listening recorded yet.')
              : WrappedHighlightCard(
                  icon: Icons.calendar_month,
                  label: 'Most listened',
                  value: wrappedMonthLabel(items.first.month),
                  detail: '${mins(items.first.listenedMs)}m · '
                      '${items.first.plays} plays',
                  accent: palette[3],
                ),
        ),
      ],
    );

    final momentsSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WrappedSectionHeader(title: 'First & last', accent: palette[1]),
        const Gap(8),
        if (firstListen == null && lastListen == null)
          const WrappedEmptyState(message: 'No listening recorded yet.')
        else ...[
          if (firstListen != null)
            WrappedHighlightCard(
              icon: Icons.play_circle_outline,
              label: 'First listen',
              value: firstListen.trackName ?? 'Unknown',
              detail: momentDetail(firstListen),
              accent: palette[0],
            ),
          if (firstListen != null && lastListen != null) const Gap(8),
          if (lastListen != null)
            WrappedHighlightCard(
              icon: Icons.stop_circle_outlined,
              label: 'Last listen',
              value: lastListen.trackName ?? 'Unknown',
              detail: momentDetail(lastListen),
              accent: palette[5],
            ),
        ],
      ],
    );

    final habitSection = s == null
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WrappedSectionHeader(title: 'Habit', accent: palette[5]),
              const Gap(8),
              WrappedReveal(
                child: WrappedHabitCard(
                  completed: s.completed,
                  skippedEarly: s.skippedEarly,
                  accent: palette[5],
                ),
              ),
            ],
          );

    final clockSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WrappedSectionHeader(
          title: 'Listening clock',
          trailing: 'local time',
          accent: palette[4],
        ),
        const Gap(8),
        clock.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (e, _) => Text('Error: $e').small().muted(),
          data: (buckets) => WrappedListeningClock(
            playsByHour: [for (final b in buckets) b.plays],
            listenedMsByHour: [for (final b in buckets) b.listenedMs],
            accent: palette[4],
          ),
        ),
      ],
    );

    final editorial = LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              songsSection,
              const Gap(22),
              artistsSection,
              const Gap(22),
              albumsSection,
              const Gap(22),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: bestMonthSection),
                  const Gap(12),
                  Expanded(child: momentsSection),
                ],
              ),
              const Gap(22),
              habitSection,
              const Gap(22),
              clockSection,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: songsSection),
                const Gap(20),
                Expanded(flex: 2, child: artistsSection),
              ],
            ),
            const Gap(24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: albumsSection),
                const Gap(20),
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bestMonthSection,
                      const Gap(18),
                      momentsSection,
                    ],
                  ),
                ),
              ],
            ),
            const Gap(24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: habitSection),
                const Gap(20),
                Expanded(flex: 3, child: clockSection),
              ],
            ),
          ],
        );
      },
    );

    return SafeArea(
      top: true,
      bottom: false,
      child: Scaffold(
        headers: const [TitleBar(title: Text('Wrapped'))],
        child: ThemePageContent(
          slot: 'stats.wrapped.content',
          bindings: const {},
          padding: EdgeInsets.zero,
          fallback: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1160),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _YearBar(
                      year: year.value,
                      canPrevious: year.value > earliest,
                      canNext: year.value < now.year,
                      onPrevious: () => year.value = year.value - 1,
                      onNext: () => year.value = year.value + 1,
                      onRadio: () => context.navigateTo(
                        const StatsRadioWrappedRoute(),
                      ),
                    ),
                    const Gap(12),
                    _StoryTicket(
                      year: year.value,
                      enabled: hasContent,
                      onTap: openStory,
                      from: palette[0],
                      to: palette[2],
                    ),
                    const Gap(14),
                    WrappedHero(
                      eyebrow: 'SPOTUBE WRAPPED',
                      year: '${year.value}',
                      headline: minutes == null ? '–' : wrappedCount(minutes),
                      headlineUnit: 'minutes played',
                      headlineCount: minutes,
                      estimated: s != null &&
                          s.totalListenedMsEstimated != s.totalListenedMs,
                      coverImageUrl:
                          tracks.isNotEmpty ? tracks.first.imageUrl : null,
                      coverFallbackIcon:
                          tracks.isEmpty ? Icons.music_note : null,
                      coverUrls: coverUrls,
                      chips: s == null
                          ? const []
                          : [
                              WrappedHeroChip(
                                icon: Icons.play_arrow,
                                value: wrappedCount(s.countedStreams),
                                label: 'streams',
                                countValue: s.countedStreams,
                              ),
                              WrappedHeroChip(
                                icon: Icons.person,
                                value: wrappedCount(s.distinctArtists),
                                label: 'artists',
                                countValue: s.distinctArtists,
                              ),
                              WrappedHeroChip(
                                icon: Icons.music_note,
                                value: wrappedCount(s.distinctTracks),
                                label: 'tracks',
                                countValue: s.distinctTracks,
                              ),
                            ],
                    ),
                    const Gap(14),
                    kpiGrid,
                    if (tracks.isNotEmpty) ...[
                      const Gap(22),
                      WrappedReveal(
                        child: WrappedTopSpotlight(
                          eyebrow: 'the one you kept coming back to',
                          title: tracks.first.trackName ?? 'Unknown',
                          subtitle:
                              wrappedArtistNames(tracks.first.artistNames),
                          detail:
                              '${tracks.first.plays} plays · ${mins(tracks.first.listenedMs)}m',
                          imageUrl: tracks.first.imageUrl,
                          from: palette[0],
                          to: palette[1],
                        ),
                      ),
                    ],
                    const Gap(24),
                    editorial,
                    if (s != null) ...[
                      const Gap(24),
                      WrappedSectionHeader(
                        title: 'All your numbers',
                        accent: palette[2],
                      ),
                      const Gap(8),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: showAllNumbers.value
                            ? _NumbersReceipt(summary: s, streak: streak)
                            : const SizedBox.shrink(),
                      ),
                      const Gap(8),
                      SecondaryButton(
                        onPressed: () =>
                            showAllNumbers.value = !showAllNumbers.value,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              showAllNumbers.value
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 16,
                            ),
                            const Gap(6),
                            Text(
                              showAllNumbers.value
                                  ? 'Hide all numbers'
                                  : 'Show all numbers',
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Gap(24),
                    const WrappedLocalOnlyNote(
                      text:
                          'Stats are local only: built from listens Spotube '
                          'recorded on this device. "Counted streams" use '
                          'Spotube\'s current rule (half the track, or 4 '
                          'minutes); a Spotify-30s count is also tracked. '
                          'Spotify-style numbers; provider-dependent data shown '
                          'only when available; nothing invented. Minutes marked '
                          '~ include listens estimated from track length '
                          '(legacy or unmeasured rows). Covers: album art from '
                          'the stored listen snapshots; artist images come from '
                          'your metadata provider when available.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _YearBar extends StatelessWidget {
  final int year;
  final bool canPrevious;
  final bool canNext;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onRadio;

  const _YearBar({
    required this.year,
    required this.canPrevious,
    required this.canNext,
    required this.onPrevious,
    required this.onNext,
    required this.onRadio,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Text(
          'THE ARCHIVE',
          style: wrappedMono(
            size: 9,
            color: scheme.mutedForeground,
            letterSpacing: 1.4,
          ),
        ),
        const Spacer(),
        SecondaryButton(
          onPressed: canPrevious ? onPrevious : null,
          child: const Icon(Icons.chevron_left),
        ),
        const Gap(6),
        Text(
          '$year',
          style: wrappedDisplay(
            size: 24,
            color: scheme.foreground,
            height: 1,
            letterSpacing: -0.8,
          ),
        ),
        const Gap(6),
        SecondaryButton(
          onPressed: canNext ? onNext : null,
          child: const Icon(Icons.chevron_right),
        ),
        const Gap(8),
        SecondaryButton(
          onPressed: onRadio,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.radio, size: 16),
              Gap(6),
              Text('Radio'),
            ],
          ),
        ),
      ],
    );
  }
}

class _StoryTicket extends StatelessWidget {
  final int year;
  final bool enabled;
  final VoidCallback onTap;
  final Color from;
  final Color to;

  const _StoryTicket({
    required this.year,
    required this.enabled,
    required this.onTap,
    required this.from,
    required this.to,
  });

  @override
  Widget build(BuildContext context) {
    final ink = wrappedInkOnPair(from, to);
    return Semantics(
      label: 'Play your $year Wrapped story',
      button: true,
      enabled: enabled,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 94,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  WrappedScene(
                    kind: WrappedSceneKind.bloom,
                    from: from,
                    to: to,
                    ink: ink,
                    seed: 5,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: ink,
                          ),
                          child: Icon(
                            Icons.play_arrow,
                            size: 24,
                            color: wrappedInkOn(ink),
                          ),
                        ),
                        const Gap(14),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'one year, ten chapters',
                                style: wrappedScript(
                                  size: 27,
                                  color: ink.withValues(alpha: 0.95),
                                ),
                              ),
                              const Gap(1),
                              Text(
                                'PLAY YOUR $year STORY',
                                style: wrappedMono(
                                  size: 9,
                                  color: ink.withValues(alpha: 0.82),
                                  letterSpacing: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 24,
                          color: ink.withValues(alpha: 0.85),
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
    );
  }
}

class _KpiGrid extends StatelessWidget {
  final List<Color> palette;
  final String minutes;
  final int streams;
  final int artists;
  final int activeDays;

  const _KpiGrid({
    required this.palette,
    required this.minutes,
    required this.streams,
    required this.artists,
    required this.activeDays,
  });

  @override
  Widget build(BuildContext context) {
    final tiles = <(IconData, String, String, int)>[
      (Icons.timer, minutes, 'Minutes', int.tryParse(minutes) ?? 0),
      (Icons.play_arrow, wrappedCount(streams), 'Streams', streams),
      (Icons.person, wrappedCount(artists), 'Artists', artists),
      (Icons.calendar_month, wrappedCount(activeDays), 'Active days',
          activeDays),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        return GridView.count(
          crossAxisCount: wide ? 4 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: wide ? 2.15 : 1.5,
          children: [
            for (var i = 0; i < tiles.length; i++)
              WrappedStatTile(
                icon: tiles[i].$1,
                value: tiles[i].$2,
                label: tiles[i].$3,
                accent: palette[i % palette.length],
                countValue: tiles[i].$4,
                revealDelayMs: i * 70,
              ),
          ],
        );
      },
    );
  }
}

class _NumbersReceipt extends StatelessWidget {
  final WrappedSummary summary;
  final int streak;

  const _NumbersReceipt({required this.summary, required this.streak});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = <(String, String)>[
      ('Different tracks', wrappedCount(summary.distinctTracks)),
      ('Different albums', wrappedCount(summary.distinctAlbums)),
      if (summary.longestSessionMs > 0)
        ('Longest session', wrappedDuration(summary.longestSessionMs)),
      if (streak > 0) ('Day streak', '${wrappedCount(streak)} days'),
      ('Completed', wrappedCount(summary.completed)),
      ('Skipped early', wrappedCount(summary.skippedEarly)),
      ('Spotify-30s', wrappedCount(summary.spotify30Streams)),
      ('Recorded events', wrappedCount(summary.totalEvents)),
    ];

    Widget row((String, String) item) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(
              child: Text(
                item.$1.toUpperCase(),
                style: wrappedMono(
                  size: 8,
                  color: scheme.mutedForeground,
                  letterSpacing: 1,
                ),
              ),
            ),
            Text(
              item.$2,
              style: wrappedMono(
                size: 11,
                color: scheme.foreground,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          scheme.foreground.withValues(alpha: 0.025),
          scheme.background,
        ),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: scheme.border.withValues(alpha: 0.85)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 700;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'THE RECEIPT',
                    style: wrappedMono(
                      size: 8,
                      color: scheme.mutedForeground,
                      letterSpacing: 1.3,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'LOCAL ONLY',
                    style: wrappedMono(
                      size: 8,
                      color: scheme.mutedForeground,
                      letterSpacing: 1.3,
                    ),
                  ),
                ],
              ),
              const Gap(6),
              WrappedDashedRule(
                color: scheme.border.withValues(alpha: 0.8),
              ),
              const Gap(2),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: rows
                        .take((rows.length / 2).ceil())
                        .map(row)
                        .toList())),
                    const Gap(24),
                    Expanded(child: Column(children: rows
                        .skip((rows.length / 2).ceil())
                        .map(row)
                        .toList())),
                  ],
                )
              else
                Column(children: rows.map(row).toList()),
              const Gap(2),
              WrappedDashedRule(
                color: scheme.border.withValues(alpha: 0.8),
              ),
              const Gap(7),
              Row(
                children: [
                  Text(
                    'MINUTES',
                    style: wrappedMono(
                      size: 8,
                      color: scheme.mutedForeground,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${wrappedMinutes(summary.totalListenedMsEstimated)}m'
                    '${summary.totalListenedMsEstimated != summary.totalListenedMs ? ' ~' : ''}',
                    style: wrappedDisplay(
                      size: 16,
                      color: scheme.foreground,
                      height: 1,
                      letterSpacing: -0.4,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
