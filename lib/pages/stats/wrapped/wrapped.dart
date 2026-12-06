import 'package:auto_route/auto_route.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/components/titlebar/titlebar.dart';
import 'package:spotube/extensions/constrains.dart';
import 'package:spotube/modules/theme_ui/theme_ui_host.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_story.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_ui.dart';
import 'package:spotube/provider/history/wrapped.dart';
import 'package:spotube/provider/metadata_plugin/artist/artist.dart';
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
    final storyMode = useState<bool>(false);
    final showAllNumbers = useState<bool>(false);
    final window = WrappedWindow.calendarYear(year.value);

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
    final clockBuckets = clock.asData?.value ?? const <WrappedClockBucket>[];
    final bestMonths = bestMonth.asData?.value ??
        const <({String month, int listenedMs, int plays})>[];
    final moments = firstLast.asData?.value;
    final firstListen = moments?.first;
    final lastListen = moments?.last;
    final longest = longestSession.asData?.value;
    final days = listeningDays.asData?.value ?? const <WrappedDay>[];
    final streak = wrappedLongestStreak(days.map((d) => d.date));
    final earliest = earliestYear.asData?.value ?? now.year;

    String momentDetail(WrappedMoment moment) {
      final artist = wrappedArtistNames(moment.artistNames);
      final when = wrappedMonthYear(moment.atMs);
      return artist.isEmpty ? when : '$artist · $when';
    }

    return SafeArea(
      top: !storyMode.value,
      bottom: false,
      child: Scaffold(
        headers: storyMode.value
            ? const []
            : const [TitleBar(title: Text('Wrapped'))],
        child: ThemePageContent(
          slot: 'stats.wrapped.content',
          bindings: const {},
          padding: EdgeInsets.all(storyMode.value ? 0 : 16),
          fallback: storyMode.value
              ? WrappedStory(
                  year: year.value,
                  summary: s,
                  tracks: tracks,
                  artists: artists,
                  topArtistImageUrl: topArtistImageUrl,
                  albums: albums,
                  clock: clockBuckets,
                  bestMonth: bestMonths,
                  firstListen: firstListen,
                  lastListen: lastListen,
                  longestSession: longest,
                  streak: streak,
                  palette: palette,
                  onClose: () => storyMode.value = false,
                  onShowRecap: () => storyMode.value = false,
                  onOpenRadio: () => context.navigateTo(
                    const StatsRadioWrappedRoute(),
                  ),
                  onPreviousYear: year.value > earliest
                      ? () => year.value = year.value - 1
                      : null,
                )
              : CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      sliver: SliverToBoxAdapter(
                        child: Row(
                          children: [
                            SecondaryButton(
                              onPressed: year.value > earliest
                                  ? () => year.value = year.value - 1
                                  : null,
                              child: const Icon(Icons.chevron_left),
                            ),
                            Expanded(
                              child: Center(
                                child:
                                    Text('${year.value}').xLarge().semiBold(),
                              ),
                            ),
                            SecondaryButton(
                              onPressed: year.value < now.year
                                  ? () => year.value = year.value + 1
                                  : null,
                              child: const Icon(Icons.chevron_right),
                            ),
                            const Gap(8),
                            SecondaryButton(
                              onPressed: () => context.navigateTo(
                                const StatsRadioWrappedRoute(),
                              ),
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
                        ),
                      ),
                    ),
                    const SliverGap(12),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: WrappedReveal(
                          child: PrimaryButton(
                            onPressed: s != null && s.totalEvents > 0
                                ? () => storyMode.value = true
                                : null,
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.play_arrow, size: 18),
                                Gap(8),
                                Text('Play your Wrapped story'),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SliverGap(12),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: WrappedHero(
                          eyebrow: 'SPOTUBE WRAPPED',
                          year: '${year.value}',
                          headline: s == null
                              ? '–'
                              : wrappedCount(
                                  (s.totalListenedMsEstimated / 60000).round(),
                                ),
                          headlineUnit: 'minutes played',
                          headlineCount: s == null
                              ? null
                              : (s.totalListenedMsEstimated / 60000).round(),
                          estimated: s != null &&
                              s.totalListenedMsEstimated != s.totalListenedMs,
                          coverImageUrl:
                              tracks.isNotEmpty ? tracks.first.imageUrl : null,
                          coverFallbackIcon:
                              tracks.isEmpty ? Icons.music_note : null,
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
                      ),
                    ),
                    const SliverGap(12),
                    summary.when(
                      loading: () => const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      ),
                      error: (e, _) => SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text('Error: $e').small().muted(),
                        ),
                      ),
                      data: (s) => SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverLayoutBuilder(
                          builder: (context, constraints) {
                            final crossAxisCount =
                                constraints.smAndDown ? 2 : 4;
                            // Primary KPIs only; the remaining numbers live in
                            // the collapsible "All your numbers" grid below so
                            // the recap reads as a story, not a dashboard.
                            final tiles = <(IconData, String, String, int)>[
                              (
                                Icons.timer,
                                mins(s.totalListenedMsEstimated),
                                'Minutes',
                                (s.totalListenedMsEstimated / 60000).round(),
                              ),
                              (
                                Icons.play_arrow,
                                wrappedCount(s.countedStreams),
                                'Streams',
                                s.countedStreams,
                              ),
                              (
                                Icons.person,
                                wrappedCount(s.distinctArtists),
                                'Artists',
                                s.distinctArtists,
                              ),
                              (
                                Icons.calendar_month,
                                wrappedCount(s.activeDays),
                                'Active days',
                                s.activeDays,
                              ),
                            ];
                            return SliverGrid(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: crossAxisCount,
                                mainAxisSpacing: 10,
                                crossAxisSpacing: 10,
                                childAspectRatio: constraints.isXs ? 1.45 : 1.7,
                              ),
                              delegate: SliverChildBuilderDelegate(
                                (context, i) => WrappedStatTile(
                                  icon: tiles[i].$1,
                                  value: tiles[i].$2,
                                  label: tiles[i].$3,
                                  accent: palette[i % palette.length],
                                  countValue: tiles[i].$4,
                                  revealDelayMs: i * 70,
                                ),
                                childCount: tiles.length,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const SliverGap(20),
                    if (tracks.isNotEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverToBoxAdapter(
                          child: WrappedReveal(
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
                        ),
                      ),
                    if (tracks.isNotEmpty) const SliverGap(20),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: WrappedRankedSection(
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
                        ),
                      ),
                    ),
                    const SliverGap(20),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: WrappedRankedSection(
                          title: 'Top artists',
                          emptyLabel: 'No listening recorded yet.',
                          accent: palette[1],
                          items: [
                            for (var i = 0; i < artists.length; i++)
                              WrappedRankItem(
                                title:
                                    artists[i].artistName ?? 'Unknown artist',
                                metric: '${artists[i].plays} plays',
                                secondaryMetric:
                                    '${mins(artists[i].listenedMs)}m',
                                imageUrl:
                                    i < 10 && artists[i].artistId != 'unknown'
                                        ? artistImage(artists[i].artistId)
                                        : null,
                                imageLabel: wrappedInitials(
                                  artists[i].artistName ?? '?',
                                ),
                                circularImage: true,
                                progress: wrappedRatio(
                                  artists[i].listenedMs,
                                  wrappedMax(artists.map((e) => e.listenedMs)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SliverGap(20),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: WrappedRankedSection(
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
                        ),
                      ),
                    ),
                    const SliverGap(20),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            WrappedSectionHeader(
                              title: 'Best month',
                              accent: palette[3],
                            ),
                            const Gap(8),
                            bestMonth.when(
                              loading: () => const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(16),
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                              error: (e, _) =>
                                  Text('Error: $e').small().muted(),
                              data: (items) => items.isEmpty
                                  ? const WrappedEmptyState(
                                      message: 'No listening recorded yet.',
                                    )
                                  : WrappedHighlightCard(
                                      icon: Icons.calendar_month,
                                      label: 'Most listened',
                                      value: wrappedMonthLabel(
                                        items.first.month,
                                      ),
                                      detail:
                                          '${mins(items.first.listenedMs)}m · '
                                          '${items.first.plays} plays',
                                      accent: palette[3],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (firstListen != null || lastListen != null) ...[
                      const SliverGap(20),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              WrappedSectionHeader(
                                title: 'First & last',
                                accent: palette[1],
                              ),
                              const Gap(8),
                              if (firstListen != null)
                                WrappedHighlightCard(
                                  icon: Icons.play_circle_outline,
                                  label: 'First listen',
                                  value: firstListen.trackName ?? 'Unknown',
                                  detail: momentDetail(firstListen),
                                  accent: palette[0],
                                ),
                              if (firstListen != null && lastListen != null)
                                const Gap(8),
                              if (lastListen != null)
                                WrappedHighlightCard(
                                  icon: Icons.stop_circle_outlined,
                                  label: 'Last listen',
                                  value: lastListen.trackName ?? 'Unknown',
                                  detail: momentDetail(lastListen),
                                  accent: palette[5],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (s != null) ...[
                      const SliverGap(12),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverToBoxAdapter(
                          child: WrappedReveal(
                            child: WrappedHabitCard(
                              completed: s.completed,
                              skippedEarly: s.skippedEarly,
                              accent: palette[5],
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SliverGap(20),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: Column(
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
                              error: (e, _) =>
                                  Text('Error: $e').small().muted(),
                              data: (buckets) => WrappedListeningClock(
                                playsByHour: [for (final b in buckets) b.plays],
                                listenedMsByHour: [
                                  for (final b in buckets) b.listenedMs,
                                ],
                                accent: palette[4],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (s != null) ...[
                      const SliverGap(20),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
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
                                    ? LayoutBuilder(
                                        builder: (context, constraints) {
                                          final extraTiles = <(
                                            IconData,
                                            String,
                                            String,
                                            int?
                                          )>[
                                            (
                                              Icons.music_note,
                                              wrappedCount(s.distinctTracks),
                                              'Tracks',
                                              s.distinctTracks,
                                            ),
                                            (
                                              Icons.album,
                                              wrappedCount(s.distinctAlbums),
                                              'Albums',
                                              s.distinctAlbums,
                                            ),
                                            if (s.longestSessionMs > 0)
                                              (
                                                Icons.timer_outlined,
                                                wrappedDuration(
                                                  s.longestSessionMs,
                                                ),
                                                'Longest session',
                                                null,
                                              ),
                                            if (streak > 0)
                                              (
                                                Icons.local_fire_department,
                                                wrappedCount(streak),
                                                'Day streak',
                                                streak,
                                              ),
                                            (
                                              Icons.done_all,
                                              wrappedCount(s.completed),
                                              'Completed',
                                              s.completed,
                                            ),
                                            (
                                              Icons.skip_next,
                                              wrappedCount(s.skippedEarly),
                                              'Skipped early',
                                              s.skippedEarly,
                                            ),
                                            (
                                              Icons.check_circle,
                                              wrappedCount(s.spotify30Streams),
                                              'Spotify-30s',
                                              s.spotify30Streams,
                                            ),
                                            (
                                              Icons.bolt,
                                              wrappedCount(s.totalEvents),
                                              'Events',
                                              s.totalEvents,
                                            ),
                                          ];
                                          final count = constraints.isXs
                                              ? 2
                                              : constraints.smAndDown
                                                  ? 3
                                                  : 5;
                                          return GridView.builder(
                                            shrinkWrap: true,
                                            physics:
                                                const NeverScrollableScrollPhysics(),
                                            gridDelegate:
                                                SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: count,
                                              mainAxisSpacing: 10,
                                              crossAxisSpacing: 10,
                                              childAspectRatio:
                                                  constraints.isXs ? 1.45 : 1.7,
                                            ),
                                            itemBuilder: (context, i) =>
                                                WrappedStatTile(
                                              icon: extraTiles[i].$1,
                                              value: extraTiles[i].$2,
                                              label: extraTiles[i].$3,
                                              accent:
                                                  palette[i % palette.length],
                                              countValue: extraTiles[i].$4,
                                              revealDelayMs: i * 60,
                                            ),
                                            itemCount: extraTiles.length,
                                          );
                                        },
                                      )
                                    : const SizedBox.shrink(),
                              ),
                              const Gap(4),
                              SecondaryButton(
                                onPressed: () => showAllNumbers.value =
                                    !showAllNumbers.value,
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
                          ),
                        ),
                      ),
                    ],
                    const SliverGap(20),
                    const SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: WrappedLocalOnlyNote(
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
                      ),
                    ),
                    const SliverGap(24),
                    const SliverSafeArea(
                      sliver: SliverToBoxAdapter(child: SizedBox()),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
