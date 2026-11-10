import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:spotube/collections/fake.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/components/dialogs/select_device_dialog.dart';
import 'package:spotube/components/play_pause_icon.dart';
import 'package:spotube/components/track_tile/track_tile.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/models/connect/connect.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/connect/connect.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/metadata_plugin/artist/top_tracks.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';

class ArtistPageTopTracks extends HookConsumerWidget {
  final String artistId;
  const ArtistPageTopTracks({super.key, required this.artistId});

  @override
  Widget build(BuildContext context, ref) {
    final theme = Theme.of(context);
    final isLoading = useState(false);

    // Perf: queue-membership + highlight only. Rebuilds on queue/active-
    // track changes, not on playing/loop/shuffle toggles.
    final queueTracks =
        ref.watch(audioPlayerProvider.select((s) => s.tracks));
    final activeTrackId =
        ref.watch(audioPlayerProvider.select((s) => s.activeTrack?.id));
    final playlistNotifier = ref.watch(audioPlayerProvider.notifier);
    final topTracksQuery =
        ref.watch(metadataPluginArtistTopTracksProvider(artistId));

    final isPlaylistPlaying = AudioPlayerState.listContainsTracks(
      queueTracks,
      topTracksQuery.asData?.value.items ?? <SpotubeTrackObject>[],
    );

    // Whether the audio is actually sounding. The queue membership above
    // survives a pause, so the play/pause icon has to follow the audio —
    // otherwise pausing from the sidebar left this button stuck on "pause".
    final isSounding = ref.watch(
      audioPlayerProvider.select((s) => s.playing),
    );
    // Only this collection's own audio should suppress its loading spinner;
    // unrelated playback keeps the preparation spinner honest.
    final isThisCollectionSounding = isPlaylistPlaying && isSounding;

    if (topTracksQuery.hasError) {
      return SliverToBoxAdapter(
        child: Center(
          child: Text(topTracksQuery.error.toString()),
        ),
      );
    }

    final topTracks = topTracksQuery.asData?.value.items ??
        List.generate(10, (index) => FakeData.track);

    Future<void> playPlaylist(
      List<SpotubeFullTrackObject> tracks, {
      SpotubeTrackObject? currentTrack,
    }) async {
      isLoading.value = true;

      final target = currentTrack ?? tracks.first;
      try {
        final isRemoteDevice = await showSelectDeviceDialog(context, ref.read);

        if (isRemoteDevice == null) return;

        if (isRemoteDevice) {
          final remotePlayback = ref.read(connectProvider.notifier);
          final remotePlaylist = ref.read(queueProvider);

          final isPlaylistPlaying = remotePlaylist.containsTracks(tracks);

          if (!isPlaylistPlaying) {
            await remotePlayback.load(
              WebSocketLoadEventData.playlist(
                tracks: tracks,
                collection: null,
                initialIndex: tracks.indexWhere((s) => s.id == target.id),
                startAtId: target.id,
              ),
            );
          } else if (isPlaylistPlaying &&
              target.id != remotePlaylist.activeTrack?.id) {
            final index =
                queueTracks.toList().indexWhere((s) => s.id == target.id);
            await remotePlayback.jumpTo(index);
          }
        } else {
          if (!isPlaylistPlaying) {
            // `startAt` resolves the tapped row by identity, after the
            // blacklist filter and the URI dedupe. A positional index was
            // off by one whenever an earlier row was filtered out, and the
            // artist page then played the wrong song.
            await playlistNotifier.load(
              tracks,
              startAt: target,
              autoPlay: true,
            );
          } else if (isPlaylistPlaying && target.id != activeTrackId) {
            await playlistNotifier.jumpToTrack(target);
          }
        }
      } finally {
        isLoading.value = false;
      }
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Text(
                  context.l10n.top_tracks,
                  style: theme.typography.h4,
                ),
              ),
              if (!isPlaylistPlaying)
                IconButton.outline(
                  icon: const Icon(
                    SpotubeIcons.queueAdd,
                  ),
                  onPressed: () {
                    playlistNotifier.addTracks(topTracks.toList());
                    showToast(
                      context: context,
                      location: ToastLocation.topRight,
                      builder: (context, overlay) {
                        return SurfaceCard(
                          child: Text(
                            context.l10n.added_to_queue(
                              topTracks.length,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              const SizedBox(width: 5),
              IconButton.primary(
                shape: ButtonShape.circle,
                // An active collection can always be paused/resumed, even
                // while its initial load future is still settling.
                enabled: isPlaylistPlaying || !isLoading.value,
                icon: isLoading.value && !isThisCollectionSounding
                    ? CircularProgressIndicator(
                        size: 20 * context.theme.scaling,
                        color: theme.colorScheme.primaryForeground,
                      )
                    : Skeleton.keep(
                        child: AnimatedPlayPauseIcon(
                          isPlaying: isThisCollectionSounding,
                        ),
                      ),
                onPressed: () async {
                  if (isPlaylistPlaying) {
                    final player = ref.read(audioPlayerPortProvider);
                    if (isSounding) {
                      await player.pause();
                    } else {
                      await player.resume();
                    }
                    return;
                  }
                  await playPlaylist(topTracks.toList());
                },
              )
            ],
          ),
        ),
        const SliverGap(10),
        SliverList.builder(
          itemCount: topTracks.length,
          itemBuilder: (context, index) {
            final track = topTracks.elementAt(index);
            return TrackTile(
              index: index,
              isPlaying: activeTrackId == track.id,
              track: track,
              onTap: () async {
                playPlaylist(
                  topTracks.toList(),
                  currentTrack: track,
                );
              },
            );
          },
        ),
      ],
    );
  }
}
