import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:sliding_up_panel/sliding_up_panel.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/modules/player/player_play_pause_button.dart';
import 'package:spotube/modules/player/player_track_details.dart';
import 'package:spotube/modules/root/spotube_navigation_bar.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/querying_track_info.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';

class PlayerOverlayCollapsedSection extends HookConsumerWidget {
  final PanelController panelController;
  const PlayerOverlayCollapsedSection({
    super.key,
    required this.panelController,
  });

  @override
  Widget build(BuildContext context, ref) {
    final activeTrack =
        ref.watch(audioPlayerProvider.select((s) => s.activeTrack));
    final canShow = activeTrack != null;

    final theme = Theme.of(context);

    // The sheet writes the raw height every drag frame; this rebuilds only
    // when it crosses the open/closed threshold. See
    // [playerPanelCollapsed].
    final shouldShow = ref.watch(playerPanelCollapsed);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: canShow && shouldShow
          ? Padding(
              padding: const EdgeInsets.all(5),
              child: SurfaceCard(
                // Keep the frost through scrolls and play/pause. The old
                // freeze dropped the filter (and with a translucent theme,
                // the bar itself) exactly while the user was looking at it;
                // scrolling it was not a measured CPU win. Android runs on
                // Impeller again since the 3.38.10 bump, which carries the
                // engine fix for the nested-BackdropFilter pass.
                surfaceBlur: theme.surfaceBlur,
                surfaceOpacity: theme.surfaceOpacity,
                padding: EdgeInsets.zero,
                borderRadius: theme.borderRadiusLg,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                panelController.open();
                              },
                              child: Container(
                                width: double.infinity,
                                color: Colors.transparent,
                                child: PlayerTrackDetails(
                                  track: activeTrack,
                                  color: theme.colorScheme.foreground,
                                ),
                              ),
                            ),
                          ),
                          const _CollapsedTransportControls(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// The mini player's transport row.
///
/// It watches source-resolution and playback state here, not in
/// [PlayerOverlayCollapsedSection.build], so a spinner finishing or a
/// play/pause toggle cannot rebuild the frosted [SurfaceCard] around it.
class _CollapsedTransportControls extends ConsumerWidget {
  const _CollapsedTransportControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isResolving = ref.watch(isResolvingActiveTrackProvider);
    final player = ref.read(audioPlayerPortProvider);

    return Row(
      children: [
        IconButton.ghost(
          icon: const Icon(SpotubeIcons.skipBack),
          onPressed: isResolving ? null : player.skipToPrevious,
        ),
        const PlayerPlayPauseButton(showTooltip: false),
        IconButton.ghost(
          icon: const Icon(SpotubeIcons.skipForward),
          onPressed: isResolving ? null : player.skipToNext,
        ),
        const Gap(5),
      ],
    );
  }
}
