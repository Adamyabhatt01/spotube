import 'package:auto_route/auto_route.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter/material.dart' show ListTile;
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/components/titlebar/titlebar.dart';
import 'package:spotube/modules/theme_ui/theme_ui_host.dart';
import 'package:spotube/provider/history/wrapped.dart';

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
    final window = WrappedWindow.calendarYear(year.value);

    final summary = ref.watch(wrappedSummaryProvider(window));
    final topTracks = ref.watch(wrappedTopTracksProvider(window));
    final topArtists = ref.watch(wrappedTopArtistsProvider(window));
    final topAlbums = ref.watch(wrappedTopAlbumsProvider(window));
    final clock = ref.watch(wrappedListeningClockProvider(window));
    final bestMonth = ref.watch(wrappedBestMonthProvider(window));

    String mins(int ms) => (ms / 60000).toStringAsFixed(0);

    return SafeArea(
      bottom: false,
      child: Scaffold(
        headers: const [TitleBar(title: Text('Wrapped'))],
        child: ThemePageContent(
          slot: 'stats.wrapped.content',
          bindings: const {},
          padding: const EdgeInsets.all(16),
          fallback: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Your ${year.value} Wrapped').large().semiBold(),
                    SecondaryButton(
                      onPressed: () => year.value = year.value - 1,
                      child: const Icon(Icons.chevron_left),
                    ),
                    SecondaryButton(
                      onPressed: () => year.value = year.value + 1,
                      child: const Icon(Icons.chevron_right),
                    ),
                    SecondaryButton(
                      onPressed: () => context.navigateTo(
                        const StatsRadioWrappedRoute(),
                      ),
                      child: const Text('Radio'),
                    ),
                  ],
                ),
              ),
              const SliverGap(12),
              SliverToBoxAdapter(
                child: const Text(
                  'Local only. Built from listens Spotube recorded on this '
                  'device. "Counted streams" use Spotube\'s current rule '
                  '(half the track, or 4 minutes); a Spotify-30s count is '
                  'also tracked. Spotify-style numbers; provider-dependent '
                  'data shown only when available; nothing invented.',
                ).small().muted(),
              ),
              const SliverGap(16),
              summary.when(
                loading: () => const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator())),
                error: (e, _) => SliverToBoxAdapter(child: Text('Error: $e')),
                data: (s) => SliverToBoxAdapter(
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _Card(
                          'Minutes listened', mins(s.totalListenedMsEstimated)),
                      _Card('Counted streams', '${s.countedStreams}'),
                      _Card('Spotify-30s streams', '${s.spotify30Streams}'),
                      _Card('Different tracks', '${s.distinctTracks}'),
                      _Card('Different artists', '${s.distinctArtists}'),
                      _Card('Different albums', '${s.distinctAlbums}'),
                      _Card('Completed', '${s.completed}'),
                      _Card('Skipped early', '${s.skippedEarly}'),
                      _Card('Active days', '${s.activeDays}'),
                      _Card('Events', '${s.totalEvents}'),
                    ],
                  ),
                ),
              ),
              const SliverGap(24),
              _Section(
                title: 'Top songs',
                child: topTracks.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Text('Error: $e'),
                  data: (items) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (items.isEmpty)
                        const Text('No listening recorded yet.').muted(),
                      for (var i = 0; i < items.length && i < 10; i++)
                        ListTile(
                          leading: Text('#${i + 1}'),
                          title: Text(items[i].trackName ?? 'Unknown'),
                          subtitle: Text(_names(items[i].artistNames)),
                          trailing: Text(
                              '${items[i].plays} · ${mins(items[i].listenedMs)}m'),
                        ),
                    ],
                  ),
                ),
              ),
              _Section(
                title: 'Top artists',
                child: topArtists.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Text('Error: $e'),
                  data: (items) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (items.isEmpty)
                        const Text('No listening recorded yet.').muted(),
                      for (var i = 0; i < items.length && i < 10; i++)
                        ListTile(
                          leading: Text('#${i + 1}'),
                          title: Text(items[i].artistName ?? items[i].artistId),
                          trailing: Text(
                              '${items[i].plays} · ${mins(items[i].listenedMs)}m'),
                        ),
                    ],
                  ),
                ),
              ),
              _Section(
                title: 'Top albums',
                child: topAlbums.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Text('Error: $e'),
                  data: (items) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (items.isEmpty)
                        const Text('No listening recorded yet.').muted(),
                      for (var i = 0; i < items.length && i < 10; i++)
                        ListTile(
                          leading: Text('#${i + 1}'),
                          title: Text(items[i].albumName ?? 'Unknown'),
                          trailing: Text(
                              '${items[i].plays} · ${mins(items[i].listenedMs)}m'),
                        ),
                    ],
                  ),
                ),
              ),
              _Section(
                title: 'Best month',
                child: bestMonth.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Text('Error: $e'),
                  data: (items) => items.isEmpty
                      ? const Text('No listening recorded yet.').muted()
                      : Text(
                          '${items.first.month} · ${mins(items.first.listenedMs)}m · ${items.first.plays} plays',
                        ),
                ),
              ),
              _Section(
                title: 'Listening clock (local time)',
                child: clock.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Text('Error: $e'),
                  data: (buckets) {
                    final maxPlays = buckets.fold<int>(
                        0, (m, b) => b.plays > m ? b.plays : m);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final b in buckets)
                          Row(
                            children: [
                              SizedBox(width: 36, child: Text('${b.hour}h')),
                              Expanded(
                                child: LinearProgressIndicator(
                                  value: maxPlays == 0 ? 0 : b.plays / maxPlays,
                                ),
                              ),
                              const Gap(8),
                              Text('${b.plays}'),
                            ],
                          ),
                      ],
                    );
                  },
                ),
              ),
              const SliverGap(24),
              const SliverSafeArea(
                  sliver: SliverToBoxAdapter(child: SizedBox())),
            ],
          ),
        ),
      ),
    );
  }

  static String _names(String? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return '';
    // stored as JSON array; show raw-ish without depending on convert here
    final inner =
        rawJson.replaceAll('[', '').replaceAll(']', '').replaceAll('"', '');
    return inner;
  }
}

class _Card extends StatelessWidget {
  final String label;
  final String value;
  const _Card(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Card(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(value).large().semiBold(), Text(label).small().muted()],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final Widget child;
  const _Section({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(title).large().semiBold(), const Gap(8), child],
        ),
      ),
    );
  }
}
