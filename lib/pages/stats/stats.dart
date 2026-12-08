import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/components/titlebar/titlebar.dart';
import 'package:spotube/modules/stats/summary/summary.dart';
import 'package:spotube/modules/stats/top/top.dart';
import 'package:spotube/modules/theme_ui/theme_ui_host.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_art.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_ui.dart';
import 'package:spotube/provider/history/summary.dart';
import 'package:spotube/provider/history/wrapped.dart';
import 'package:spotube/utils/theme_converter.dart';
import 'package:spotube/provider/history/top.dart';
import 'package:spotube/provider/history/top/albums.dart';
import 'package:spotube/provider/history/top/playlists.dart';
import 'package:spotube/provider/history/top/tracks.dart';
import 'package:spotube/utils/platform.dart';
import 'package:auto_route/auto_route.dart';

@RoutePage()
class StatsPage extends HookConsumerWidget {
  static const name = "stats";

  const StatsPage({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final hasContent = themeUiSlotExists(ref, 'stats.content');
    final period = ref.watch(playbackHistoryTopDurationProvider);
    final summary = hasContent
        ? ref.watch(playbackHistorySummaryProvider).asData?.value
        : null;
    final topTracks = hasContent
        ? (ref.watch(historyTopTracksProvider(period)).asData?.value.items ??
                const [])
            .map((entry) => entry.track)
            .toList()
        : const [];
    final topAlbums = hasContent
        ? (ref.watch(historyTopAlbumsProvider(period)).asData?.value.items ??
                const [])
            .map((entry) => entry.album)
            .toList()
        : const [];
    final topPlaylists = hasContent
        ? (ref.watch(historyTopPlaylistsProvider(period)).asData?.value.items ??
                const [])
            .map((entry) => entry.playlist)
            .toList()
        : const [];
    final wrappedYear = DateTime.now().year;
    final wrappedSummary = hasContent
        ? null
        : ref
            .watch(
              wrappedSummaryProvider(
                WrappedWindow.calendarYear(wrappedYear),
              ),
            )
            .asData
            ?.value;
    final wrappedMinutes = wrappedSummary == null
        ? null
        : (wrappedSummary.totalListenedMsEstimated / 60000).round();

    return PopScope(
      canPop: false,
      // `didPop == true` means the router deleted this page out of its stack,
      // not that the user asked to leave; see library.dart's handler.
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        context.navigateTo(const HomeRoute());
      },
      child: SafeArea(
        bottom: false,
        child: Scaffold(
          headers: [
            if (kTitlebarVisible)
              const TitleBar(automaticallyImplyLeading: false),
          ],
          child: ThemePageContent(
            slot: 'stats.content',
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            bindings: {
              'stats.period': period.name,
              'stats.minutes': summary?.duration.inMinutes ?? 0,
              'stats.tracks': summary?.tracks ?? 0,
              'stats.artists': summary?.artists ?? 0,
              'stats.albums': summary?.albums ?? 0,
              'stats.playlists': summary?.playlists ?? 0,
              'stats.fees': summary?.fees ?? 0,
              'stats.topTracks': topTracks,
              'stats.topAlbums': topAlbums,
              'stats.topPlaylists': topPlaylists,
            },
            fallback: CustomScrollView(
              slivers: [
                if (kIsMacOS) const SliverGap(20),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                    child: _WrappedTeaser(
                      year: wrappedYear,
                      minutes: wrappedMinutes,
                      onTap: () =>
                          context.navigateTo(const StatsWrappedRoute()),
                    ),
                  ),
                ),
                const StatsPageSummarySection(),
                const StatsPageTopSection(),
                const SliverToBoxAdapter(
                  child: SafeArea(
                    child: SizedBox(),
                  ),
                )
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Printed mini-poster entry card to the Wrapped recap/story. Colours come
/// from the same theme-derived chart palette as the Wrapped pages and the
/// art direction matches the story stage.
class _WrappedTeaser extends StatelessWidget {
  final int year;
  final int? minutes;
  final VoidCallback onTap;

  const _WrappedTeaser({
    required this.year,
    required this.minutes,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = ThemeConverter.chartPalette(
      primary: scheme.primary,
      secondary: scheme.secondary,
      accent: scheme.accent,
      destructive: scheme.destructive,
      brightness: scheme.brightness,
    );
    final ink = wrappedInkOnPair(palette[0], palette[2]);

    return Semantics(
      label: 'Open your $year Wrapped',
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 104,
            child: Stack(
              fit: StackFit.expand,
              children: [
                WrappedScene(
                  kind: WrappedSceneKind.bloom,
                  from: palette[0],
                  to: palette[2],
                  ink: ink,
                  seed: 9,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'SPOTUBE WRAPPED',
                              style: wrappedMono(
                                size: 8,
                                color: ink.withValues(alpha: 0.72),
                                letterSpacing: 1.4,
                              ),
                            ),
                            const Gap(1),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '$year',
                                  style: wrappedDisplay(
                                    size: 38,
                                    color: ink,
                                    height: 0.9,
                                    letterSpacing: -1.8,
                                  ),
                                ),
                                const Gap(8),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Text(
                                    'on repeat',
                                    style: wrappedScript(
                                      size: 22,
                                      color: ink.withValues(alpha: 0.88),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Gap(2),
                            Text(
                              minutes == null
                                  ? 'Replay your year in music'
                                  : '${wrappedCount(minutes!)} minutes listened',
                              style: wrappedMono(
                                size: 9,
                                color: ink.withValues(alpha: 0.8),
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Gap(8),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: ink.withValues(alpha: 0.7),
                                width: 1.2,
                              ),
                            ),
                            child: Icon(Icons.play_arrow, size: 22, color: ink),
                          ),
                          const Gap(6),
                          Text(
                            'THE STORY',
                            style: wrappedMono(
                              size: 7,
                              color: ink.withValues(alpha: 0.66),
                              letterSpacing: 1.1,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
