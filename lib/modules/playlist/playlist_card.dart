import 'package:auto_route/auto_route.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/components/playbutton_view/collection_row_policy.dart';
import 'package:spotube/components/playbutton_view/playbutton_card.dart';
import 'package:spotube/components/playbutton_view/playbutton_tile.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/modules/playlist/playlist_context_menu.dart';
import 'package:spotube/modules/playlist/playlist_delete.dart';
import 'package:spotube/modules/playlist/use_playlist_play.dart';
import 'package:spotube/modules/root/sidebar/sidebar_visibility.dart';
import 'package:spotube/provider/history/history.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/metadata_plugin/core/user.dart';
import 'package:spotube/services/logger/logger.dart';

class PlaylistCard extends HookConsumerWidget {
  final SpotubeSimplePlaylistObject playlist;
  final bool _isTile;

  /// The theme-managed row policy: trailing action visibility, cover play,
  /// subtitle, density, cover size and radius. Defaults preserve the current
  /// presentation; a theme host widget passes a policy read from its props.
  final CollectionRowPolicy rowPolicy;

  const PlaylistCard(
    this.playlist, {
    super.key,
    this.rowPolicy = const CollectionRowPolicy(),
  }) : _isTile = false;

  const PlaylistCard.tile(
    this.playlist, {
    super.key,
    this.rowPolicy = const CollectionRowPolicy(),
  }) : _isTile = true;

  @override
  Widget build(BuildContext context, ref) {
    // Shared play path with the sidebar pins: pause/resume while this
    // collection plays, otherwise load page 1 + stream the tail behind it.
    final play = usePlaylistPlay(ref, playlist);
    final isPlaylistPlaying = play.isPlaylistPlaying;
    // Add-to-queue is not play preparation. Keeping it out of `isLoading`
    // stops the play button from turning into a spinner while the queue is
    // being filled.
    final queueUpdating = useState(false);
    final fetchAllTracks = play.fetchAllTracks;
    final onPlaybuttonPressed = play.onPlaybuttonPressed;

    final playlistNotifier = ref.watch(audioPlayerProvider.notifier);
    final historyNotifier = ref.read(playbackHistoryActionsProvider);

    final me = ref.watch(metadataPluginUserProvider);

    final onTap = useCallback(() {
      context.navigateTo(PlaylistRoute(id: playlist.id, playlist: playlist));
    }, [context, playlist]);

    final onAddToQueuePressed = useCallback(() async {
      queueUpdating.value = true;
      try {
        if (isPlaylistPlaying) return;

        final fetchedInitialTracks = await fetchAllTracks();

        if (fetchedInitialTracks.isEmpty) return;

        await playlistNotifier.addTracks(fetchedInitialTracks);
        await playlistNotifier.addCollection(playlist.id);
        await historyNotifier.addPlaylists([playlist]);
        if (context.mounted) {
          showToast(
            context: context,
            builder: (context, overlay) {
              return SurfaceCard(
                child: Basic(
                  content: Text(
                    context.l10n
                        .added_num_tracks_to_queue(fetchedInitialTracks.length),
                  ),
                  trailing: Button.outline(
                    child: Text(context.l10n.undo),
                    onPressed: () {
                      playlistNotifier
                          .removeTracks(fetchedInitialTracks.map((e) => e.id));
                    },
                  ),
                ),
              );
            },
          );
        }
      } catch (e, stack) {
        AppLogger.reportError(e, stack);
      } finally {
        queueUpdating.value = false;
      }
    }, [
      isPlaylistPlaying,
      fetchAllTracks,
      playlistNotifier,
      playlist.id,
      historyNotifier,
      playlist,
      context,
      queueUpdating
    ]);

    final imageUrl = useMemoized(
      () => playlist.images.from200PxTo300PxOrSmallestImage(
        ImagePlaceholder.collection,
      ),
      [playlist.images],
    );

    final isOwner = playlist.owner.id == me.asData?.value?.id &&
        me.asData?.value?.id != null;

    final isPinned = ref.watch(
      userPreferencesProvider
          .select((s) => s.pinnedPlaylistIds.contains(playlist.id)),
    );
    final layoutMode = ref.watch(
      userPreferencesProvider.select((s) => s.layoutMode),
    );
    final sidebarVisible = sidebarVisibleOf(context, layoutMode);
    final onPinPressed = useCallback(() {
      final wasPinned = ref
          .read(userPreferencesProvider)
          .pinnedPlaylistIds
          .contains(playlist.id);
      ref
          .read(userPreferencesProvider.notifier)
          .togglePinnedPlaylist(playlist.id);
      if (!wasPinned && context.mounted) {
        showToast(
          context: context,
          builder: (context, overlay) {
            return SurfaceCard(
              // No sidebar on phones: the pin lands at the top of this page
              // instead, so naming the sidebar would describe a UI the user
              // cannot see.
              child: Text(
                sidebarVisible
                    ? context.l10n.pinned_to_sidebar
                    : context.l10n.pinned_to_playlists,
              ),
            );
          },
        );
      }
    }, [playlist.id, ref, context, sidebarVisible]);

    final card = _isTile
        ? PlaybuttonTile(
            title: playlist.name,
            description: playlist.description,
            image: null,
            imageUrl: imageUrl,
            isPlaying: isPlaylistPlaying,
            // The icon follows the audio, not the queue membership: pausing
            // from elsewhere left the button showing "pause".
            isActuallyPlaying: play.isPlaying,
            isLoading: play.isLoading,
            isQueueLoading: queueUpdating.value,
            isOwner: isOwner,
            isPinned: isPinned,
            onTap: onTap,
            onCoverTap: rowPolicy.coverPlays ? onPlaybuttonPressed : null,
            rowPolicy: rowPolicy,
            onPlaybuttonPressed: onPlaybuttonPressed,
            onAddToQueuePressed: onAddToQueuePressed,
            onPinPressed: onPinPressed,
          )
        : PlaybuttonCard(
            title: playlist.name,
            description: playlist.description,
            image: null,
            imageUrl: imageUrl,
            isPlaying: isPlaylistPlaying,
            // The icon follows the audio, not the queue membership: pausing
            // from elsewhere left the button showing "pause".
            isActuallyPlaying: play.isPlaying,
            isLoading: play.isLoading,
            isQueueLoading: queueUpdating.value,
            isOwner: isOwner,
            isPinned: isPinned,
            onTap: onTap,
            onCoverTap: rowPolicy.coverPlays ? onPlaybuttonPressed : null,
            rowPolicy: rowPolicy,
            onPlaybuttonPressed: onPlaybuttonPressed,
            onAddToQueuePressed: onAddToQueuePressed,
            onPinPressed: onPinPressed,
          );

    return PlaylistContextMenu(
      playlist: playlist,
      isOwner: isOwner,
      isPinned: isPinned,
      isPlaying: play.isPlaying,
      isLoading: play.isLoading,
      isQueueLoading: queueUpdating.value,
      onOpen: onTap,
      onPlayPause: onPlaybuttonPressed,
      onAddToQueue: onAddToQueuePressed,
      onTogglePin: onPinPressed,
      onDelete: () =>
          deletePlaylistWithConfirmation(context, ref.read, playlist.id),
      child: card,
    );
  }
}
