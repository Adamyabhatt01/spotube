import 'package:auto_route/auto_route.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/components/titlebar/titlebar.dart';
import 'package:spotube/extensions/constrains.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_ui.dart';
import 'package:spotube/provider/history/wrapped.dart';
import 'package:spotube/provider/radio/favorites.dart';
import 'package:spotube/provider/radio/history.dart';
import 'package:spotube/utils/theme_converter.dart';

/// Radio recap. **Local-only**: reads `listen_event_table` (`kind='radio'`,
/// appended per play), plus `history_table` `type='radio'` recents and
/// `radio_favorites_table`. No network, no directory/provider fetch.
///
/// Honest scope: radio is a live stream — no track duration/ISRC/album/genre,
/// no scrobble. "Minutes" are measured app-side only when recorded. Per-play
/// stats require the appended `listen_event` rows; pre-existing
/// superseded `history_table` radio rows are shown as recents only.
@RoutePage()
class StatsRadioWrappedPage extends HookConsumerWidget {
  static const name = 'stats_radio_wrapped';

  const StatsRadioWrappedPage({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final now = DateTime.now();
    final year = useState<int>(now.year);
    final window = WrappedWindow.calendarYear(year.value);

    final summary = ref.watch(radioWrappedSummaryProvider(window));
    final top = ref.watch(radioWrappedTopStationsProvider(window));
    final recent = ref.watch(radioHistoryProvider);
    final favorites = ref.watch(radioFavoritesProvider);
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

    final s = summary.asData?.value;
    final stations = top.asData?.value ?? const [];
    final recentStations = recent.asData?.value ?? const [];
    final favoriteStations = favorites.asData?.value ?? const [];
    final earliest = earliestYear.asData?.value ?? now.year;

    return SafeArea(
      bottom: false,
      child: Scaffold(
        headers: const [TitleBar(title: Text('Radio Wrapped'))],
        child: CustomScrollView(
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
                        child: Text('${year.value}').xLarge().semiBold(),
                      ),
                    ),
                    SecondaryButton(
                      onPressed: year.value < now.year
                          ? () => year.value = year.value + 1
                          : null,
                      child: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
            ),
            const SliverGap(12),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: WrappedHero(
                  eyebrow: 'RADIO WRAPPED',
                  year: '${year.value}',
                  headline: s == null
                      ? '–'
                      : wrappedCount((s.totalListenedMs / 60000).round()),
                  headlineUnit: 'minutes of radio',
                  icon: Icons.radio,
                  headlineCount:
                      s == null ? null : (s.totalListenedMs / 60000).round(),
                  coverFallbackIcon: Icons.radio,
                  chips: s == null
                      ? const []
                      : [
                          WrappedHeroChip(
                            icon: Icons.play_arrow,
                            value: wrappedCount(s.stationPlays),
                            label: 'plays',
                            countValue: s.stationPlays,
                          ),
                          WrappedHeroChip(
                            icon: Icons.podcasts,
                            value: wrappedCount(s.distinctStations),
                            label: 'stations',
                            countValue: s.distinctStations,
                          ),
                          WrappedHeroChip(
                            icon: Icons.calendar_month,
                            value: wrappedCount(s.activeDays),
                            label: 'active days',
                            countValue: s.activeDays,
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
                    final crossAxisCount = constraints.isXs
                        ? 2
                        : constraints.smAndDown
                            ? 3
                            : 4;
                    final tiles = <(IconData, String, String, int)>[
                      (
                        Icons.play_arrow,
                        wrappedCount(s.stationPlays),
                        'Station plays',
                        s.stationPlays,
                      ),
                      (
                        Icons.podcasts,
                        wrappedCount(s.distinctStations),
                        'Different stations',
                        s.distinctStations,
                      ),
                      (
                        Icons.timer,
                        mins(s.totalListenedMs),
                        'Minutes',
                        (s.totalListenedMs / 60000).round(),
                      ),
                      (
                        Icons.calendar_month,
                        wrappedCount(s.activeDays),
                        'Active days',
                        s.activeDays,
                      ),
                    ];
                    return SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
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
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: WrappedRankedSection(
                  title: 'Top stations',
                  emptyLabel: 'No recorded radio plays yet.',
                  accent: palette[0],
                  items: [
                    for (final station in stations)
                      WrappedRankItem(
                        title: station.name ??
                            (station.stationKey == 'unknown'
                                ? 'Unknown station'
                                : station.stationKey),
                        subtitle: station.provider,
                        metric: '${station.plays} plays',
                        secondaryMetric: '${mins(station.listenedMs)}m',
                        fallbackIcon: Icons.radio,
                        progress: wrappedRatio(
                          station.plays,
                          wrappedMax(stations.map((e) => e.plays)),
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
                child: _StationList(
                  title: 'Recently played',
                  trailing: 'local',
                  emptyLabel: 'No recent stations.',
                  accent: palette[1],
                  stations: [
                    for (final station in recentStations)
                      (
                        name: station.name,
                        subtitle: station.subtitle ?? station.provider,
                      ),
                  ],
                ),
              ),
            ),
            const SliverGap(20),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: _StationList(
                  title: 'Favorites',
                  trailing: 'local',
                  emptyLabel: 'No favorites.',
                  accent: palette[2],
                  stations: [
                    for (final station in favoriteStations)
                      (
                        name: station.name,
                        subtitle: station.subtitle ?? station.provider,
                      ),
                  ],
                ),
              ),
            ),
            const SliverGap(20),
            const SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: WrappedLocalOnlyNote(
                  text: 'Local only. No network. Radio has no track metadata '
                      'or scrobbling; minutes are measured app-side only when '
                      'recorded. Per-play stats require appended local events.',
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
    );
  }
}

class _StationList extends StatelessWidget {
  final String title;
  final String? trailing;
  final String emptyLabel;
  final Color accent;
  final List<({String name, String? subtitle})> stations;

  const _StationList({
    required this.title,
    required this.emptyLabel,
    required this.accent,
    required this.stations,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WrappedSectionHeader(
          title: title,
          trailing: trailing,
          accent: accent,
        ),
        const Gap(8),
        Card(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          borderRadius: Theme.of(context).borderRadiusLg,
          child: stations.isEmpty
              ? WrappedEmptyState(message: emptyLabel)
              : Column(
                  children: [
                    for (var i = 0; i < stations.length; i++) ...[
                      if (i > 0) const Gap(10),
                      Row(
                        children: [
                          Icon(Icons.radio, size: 16, color: accent),
                          const Gap(10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(stations[i].name)
                                    .small()
                                    .semiBold
                                    .ellipsis,
                                if (stations[i].subtitle != null &&
                                    stations[i].subtitle!.isNotEmpty)
                                  Text(stations[i].subtitle!)
                                      .xSmall()
                                      .muted()
                                      .ellipsis,
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}
