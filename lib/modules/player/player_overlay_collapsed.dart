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
              child: Consumer(
                builder: (context, ref, child) {
                  // Keep the frost through scrolls and play/pause. But while
                  // the sheet is in flight this card is moving with it and
                  // fading out, and a live BackdropFilter in that layer
                  // re-samples the sliding content every frame (Impeller
                  // ghosts it). Drop the filter for the drag and restore it at
                  // rest; the tint stays either way.
                  //
                  // Watching here, inside the switcher's outgoing child,
                  // matters: the fading card is not rebuilt by the parent, so
                  // a blur decided in `build` would stay live until the fade
                  // ends.
                  final sheetInFlight = ref.watch(playerSheetInFlight);
                  return SurfaceCard(
                    surfaceBlur: sheetInFlight ? 0 : theme.surfaceBlur,
                    surfaceOpacity: theme.surfaceOpacity,
                    padding: EdgeInsets.zero,
                    borderRadius: theme.borderRadiusLg,
                    child: child ?? const SizedBox.shrink(),
                  );
                },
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
