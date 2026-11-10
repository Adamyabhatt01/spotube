import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/components/dialogs/select_device_dialog.dart';
import 'package:spotube/components/playbutton_view/collection_row_policy.dart';
import 'package:spotube/components/playbutton_view/playbutton_card.dart';
import 'package:spotube/components/playbutton_view/playbutton_tile.dart';
import 'package:spotube/components/track_presentation/append_playback_tail.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/models/connect/connect.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/audio_player/querying_track_info.dart';
import 'package:spotube/provider/connect/connect.dart';
import 'package:spotube/provider/history/history.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/metadata_plugin/tracks/album.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/modules/theme_ui/host_item_context_menu.dart';

extension FormattedAlbumType on SpotubeAlbumType {
  String get formatted => name.replaceFirst(name[0], name[0].toUpperCase());
}

class AlbumCard extends HookConsumerWidget {
  final SpotubeSimpleAlbumObject album;
  final bool _isTile;

  /// The theme-managed row policy: trailing action visibility, cover play,
  /// subtitle, density, cover size and radius. Defaults preserve the current
  /// presentation; a theme host widget passes a policy read from its props.
  final CollectionRowPolicy rowPolicy;

  const AlbumCard(
    this.album, {
    super.key,
    this.rowPolicy = const CollectionRowPolicy(),
  }) : _isTile = false;

  const AlbumCard.tile(
    this.album, {
    super.key,
    this.rowPolicy = const CollectionRowPolicy(),
  }) : _isTile = true;

  @override
  Widget build(BuildContext context, ref) {
    // Perf: only collection membership is consumed (isPlaylistPlaying).
    final playlistCollections =
        ref.watch(audioPlayerProvider.select((s) => s.collections));
    final player = ref.read(audioPlayerPortProvider);
    final playing = useStream(player.playingStream).data ?? player.isPlaying;
    final playlistNotifier = ref.watch(audioPlayerProvider.notifier);
    final historyNotifier = ref.read(playbackHistoryActionsProvider);

    final isPlaylistPlaying = useMemoized<bool>(
      () => playlistCollections.contains(album.id),
      [playlistCollections, album.id],
    );
    // Short-circuits the watch, so only the card that is actually in the queue
    // subscribes: a track change used to rebuild every visible card.
    final isResolving =
        isPlaylistPlaying && ref.watch(isResolvingActiveTrackProvider);

    // Play preparation and add-to-queue are separate jobs. Reusing one flag
    // for both turned the play button into a spinner while the card was only
    // fetching tracks to append.
    final playUpdating = useState(false);
    final queueUpdating = useState(false);

    final fetchInitialTracks = useCallback(() async {
      final page =
          await ref.read(metadataPluginAlbumTracksProvider(album.id).future);
      return page.items;
    }, [album.id, ref]);

    final fetchAllTrack = useCallback(() async {
      await fetchInitialTracks();
      return ref
          .read(metadataPluginAlbumTracksProvider(album.id).notifier)
          .fetchAll();
    }, [album.id, ref, fetchInitialTracks]);

    final imageUrl = useMemoized(
      () => album.images.from200PxTo300PxOrSmallestImage(
        ImagePlaceholder.collection,
      ),
      [album.images],
    );

    final isLoading = isResolving || playUpdating.value;
    final description = "${album.albumType.name} • ${album.artists.asString()}";

    final onTap = useCallback(() {
      context.navigateTo(AlbumRoute(id: album.id, album: album));
    }, [context, album]);

    final onPlaybuttonPressed = useCallback(() async {
      // Pause/resume has no preparation step and must not flash the play
      // button back into a spinner while audio is still stopping/starting.
      if (isPlaylistPlaying) {
        return playing ? player.pause() : player.resume();
      }

      playUpdating.value = true;
      try {
        final fetchedInitialTracks = await fetchInitialTracks();

        if (fetchedInitialTracks.isEmpty || !context.mounted) return;

        final isRemoteDevice = await showSelectDeviceDialog(context, ref.read);
        if (isRemoteDevice == null) return;
        if (isRemoteDevice) {
          final remotePlayback = ref.read(connectProvider.notifier);
          final allTracks = await fetchAllTrack();
          await remotePlayback.load(
            WebSocketLoadEventData.album(
              tracks: allTracks,
              collection: album,
            ),
          );
        } else {
          // A no-op load leaves the previous queue in place; the album's
          // tail must not be appended to it.
          final committed = await playlistNotifier.load(
            fetchedInitialTracks,
            autoPlay: true,
          );
          if (!committed) return;
          playlistNotifier.addCollection(album.id);
          historyNotifier.addAlbums([album]);

          unawaited(appendCollectionTail(
            appendTail: (tail) => playlistNotifier.addTracks(tail),
            readCollections: () => ref.read(audioPlayerProvider).collections,
            collectionId: album.id,
            alreadyLoaded: fetchedInitialTracks,
            fetchAll: fetchAllTrack,
            readEpoch: () => playlistNotifier.queueEpoch,
            readQueuedIds: () => ref
                .read(audioPlayerProvider)
                .tracks
                .map((element) => element.id)
                .toSet(),
          ));
        }
      } finally {
        playUpdating.value = false;
      }
    }, [
      isPlaylistPlaying,
      playing,
      player,
      fetchInitialTracks,
      fetchAllTrack,
      context,
      ref,
      playlistNotifier,
      album,
      historyNotifier,
      playUpdating
    ]);

    final onAddToQueuePressed = useCallback(() async {
      if (isPlaylistPlaying) {
        return;
      }

      queueUpdating.value = true;
      try {
        final fetchedTracks = await fetchAllTrack();

        if (fetchedTracks.isEmpty) return;
        playlistNotifier.addTracks(fetchedTracks);
        playlistNotifier.addCollection(album.id);
        historyNotifier.addAlbums([album]);
        if (context.mounted) {
          showToast(
            context: context,
            builder: (context, overlay) {
              return SurfaceCard(
                child: Basic(
                  content: Text(
                    context.l10n.added_to_queue(fetchedTracks.length),
                  ),
                  trailing: Button.outline(
                    child: Text(context.l10n.undo),
                    onPressed: () {
                      playlistNotifier
                          .removeTracks(fetchedTracks.map((e) => e.id));
                    },
                  ),
                ),
              );
            },
          );
        }
      } finally {
        queueUpdating.value = false;
      }
    }, [
      isPlaylistPlaying,
      queueUpdating.value,
      fetchAllTrack,
      playlistNotifier,
      album.id,
      historyNotifier,
      album,
      context
    ]);

    // The cover stays part of the card's navigation target, like playlist
    // cards. A theme host widget may route cover taps through
    // `coverPlays: true` instead.
    final Widget card;
    if (_isTile) {
      card = PlaybuttonTile(
        imageUrl: imageUrl,
        isPlaying: isPlaylistPlaying,
        // The icon follows the audio, not the queue membership: pausing
        // from elsewhere left the button showing "pause".
        isActuallyPlaying: isPlaylistPlaying && playing,
        isLoading: isLoading,
        isQueueLoading: queueUpdating.value,
        title: album.name,
        description: description,
        onTap: onTap,
        onCoverTap: rowPolicy.coverPlays ? onPlaybuttonPressed : null,
        rowPolicy: rowPolicy,
        onPlaybuttonPressed: onPlaybuttonPressed,
        onAddToQueuePressed: onAddToQueuePressed,
      );
    } else {
      card = PlaybuttonCard(
        imageUrl: imageUrl,
        isPlaying: isPlaylistPlaying,
        // The icon follows the audio, not the queue membership: pausing
        // from elsewhere left the button showing "pause".
        isActuallyPlaying: isPlaylistPlaying && playing,
        isLoading: isLoading,
        isQueueLoading: queueUpdating.value,
        title: album.name,
        description: description,
        onTap: onTap,
        onCoverTap: rowPolicy.coverPlays ? onPlaybuttonPressed : null,
        rowPolicy: rowPolicy,
        onPlaybuttonPressed: onPlaybuttonPressed,
        onAddToQueuePressed: onAddToQueuePressed,
      );
    }

    // Self-wrap like PlaylistCard: every surface that draws an album cover —
    // search, library, home shelves, theme host widgets — gets the shared
    // item menu without each call site remembering to add one.
    return HostItemContextMenu(item: album, child: card);
  }
}
