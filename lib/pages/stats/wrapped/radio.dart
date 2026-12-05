import 'package:auto_route/auto_route.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter/material.dart' show ListTile;
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/components/titlebar/titlebar.dart';
import 'package:spotube/provider/history/wrapped.dart';
import 'package:spotube/provider/radio/favorites.dart';
import 'package:spotube/provider/radio/history.dart';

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
    final window = WrappedWindow.calendarYear(now.year);

    final summary = ref.watch(radioWrappedSummaryProvider(window));
    final top = ref.watch(radioWrappedTopStationsProvider(window));
    final recent = ref.watch(radioHistoryProvider);
    final favorites = ref.watch(radioFavoritesProvider);

    String mins(int ms) => (ms / 60000).toStringAsFixed(0);

    return SafeArea(
      bottom: false,
      child: Scaffold(
        headers: const [TitleBar(title: Text('Radio Wrapped'))],
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Text('${now.year} Radio').large().semiBold(),
            ),
            const SliverGap(8),
            const SliverToBoxAdapter(
              child: Text(
                'Local only. No network. Radio has no track metadata or '
                'scrobbling; minutes are measured app-side only when recorded. '
                'Per-play stats require appended local events.',
              ),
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
                    _RadioCard('Station plays', '${s.stationPlays}'),
                    _RadioCard('Different stations', '${s.distinctStations}'),
                    _RadioCard('Minutes', mins(s.totalListenedMs)),
                    _RadioCard('Active days', '${s.activeDays}'),
                  ],
                ),
              ),
            ),
            const SliverGap(16),
            SliverToBoxAdapter(
                child: const Text('Top stations').large().semiBold()),
            const SliverGap(8),
            top.when(
              loading: () => const SliverToBoxAdapter(
                  child: Center(child: CircularProgressIndicator())),
              error: (e, _) => SliverToBoxAdapter(child: Text('Error: $e')),
              data: (items) => SliverList.list(children: [
                if (items.isEmpty) const Text('No recorded radio plays yet.'),
                for (var i = 0; i < items.length && i < 20; i++)
                  ListTile(
                    leading: Text('#${i + 1}'),
                    title: Text(items[i].name ?? items[i].stationKey),
                    subtitle: Text(items[i].provider ?? ''),
                    trailing: Text('${items[i].plays}'),
                  ),
              ]),
            ),
            const SliverGap(16),
            SliverToBoxAdapter(
              child: const Text('Recently played (local)').large().semiBold(),
            ),
            const SliverGap(8),
            recent.when(
              loading: () => const SliverToBoxAdapter(
                  child: Center(child: CircularProgressIndicator())),
              error: (e, _) => SliverToBoxAdapter(child: Text('Error: $e')),
              data: (stations) => SliverList.list(children: [
                if (stations.isEmpty) const Text('No recent stations.'),
                for (final s in stations)
                  ListTile(
                    title: Text(s.name),
                    subtitle: Text(s.subtitle ?? s.provider),
                  ),
              ]),
            ),
            const SliverGap(16),
            SliverToBoxAdapter(
              child: const Text('Favorites (local)').large().semiBold(),
            ),
            const SliverGap(8),
            favorites.when(
              loading: () => const SliverToBoxAdapter(
                  child: Center(child: CircularProgressIndicator())),
              error: (e, _) => SliverToBoxAdapter(child: Text('Error: $e')),
              data: (stations) => SliverList.list(children: [
                if (stations.isEmpty) const Text('No favorites.'),
                for (final s in stations)
                  ListTile(
                    title: Text(s.name),
                    subtitle: Text(s.subtitle ?? s.provider),
                  ),
              ]),
            ),
            const SliverSafeArea(sliver: SliverToBoxAdapter(child: SizedBox())),
          ],
        ),
      ),
    );
  }
}

class _RadioCard extends StatelessWidget {
  final String label;
  final String value;
  const _RadioCard(this.label, this.value);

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
