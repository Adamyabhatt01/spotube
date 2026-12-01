import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/components/dialogs/select_device_dialog.dart';
import 'package:spotube/components/track_presentation/append_playback_tail.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/models/connect/connect.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/playlist/playlist_tracks.dart';
import 'package:spotube/provider/audio_player/querying_track_info.dart';
import 'package:spotube/provider/connect/connect.dart';
import 'package:spotube/provider/history/history.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/services/connectivity_adapter.dart';
import 'package:spotube/services/logger/logger.dart';

export 'package:spotube/provider/playlist/playlist_tracks.dart';

typedef UsePlaylistPlay = ({
  bool isPlaylistPlaying,

  /// Whether the audio is currently sounding.
  ///
  /// Distinct from [isPlaylistPlaying]: the collection stays in the queue
  /// while paused, so the play/pause icon has to follow the audio.
  bool isPlaying,
  bool isLoading,
  Future<List<SpotubeFullTrackObject>> Function() fetchInitialTracks,
  Future<List<SpotubeFullTrackObject>> Function() fetchAllTracks,
  Future<void> Function() onPlaybuttonPressed,
});

/// Play/pause for a playlist card or sidebar pin: pause while this collection
/// plays, resume while it is paused, otherwise load page 1 with autoplay and
/// stream the tail in behind it. Extracted verbatim from `PlaylistCard` so
/// both surfaces share one playback path (including the Connect remote
/// branch and the history write).
UsePlaylistPlay usePlaylistPlay(
  WidgetRef ref,
  SpotubeSimplePlaylistObject playlist,
) {
  final context = useContext();
  // Perf: only collection membership is consumed (isPlaylistPlaying).
  final playlistCollections =
      ref.watch(audioPlayerProvider.select((s) => s.collections));
  final playlistNotifier = ref.watch(audioPlayerProvider.notifier);
  final historyNotifier = ref.read(playbackHistoryActionsProvider);
  final isOnline = ref.watch(isOnlineProvider).asData?.value ?? true;
  final player = ref.read(audioPlayerPortProvider);

  final playing = useStream(player.playingStream).data ?? player.isPlaying;

  final isPlaylistPlaying = useMemoized<bool>(
    () => playlistCollections.contains(playlist.id),
    [playlistCollections, playlist.id],
  );
  // Short-circuits the watch, so only the tile that is actually in the queue
  // subscribes: a track change used to rebuild every visible card.
  final isResolving =
      isPlaylistPlaying && ref.watch(isResolvingActiveTrackProvider);

  final updating = useState(false);

  final fetchInitialTracks = useCallback(
    () => fetchPlaylistInitialTracks(ref.read, playlist),
    [playlist, ref],
  );

  final fetchAllTracks = useCallback(
    () => fetchPlaylistAllTracks(ref.read, playlist),
    [playlist, ref],
  );

  final onPlaybuttonPressed = useCallback(() async {
    try {
      // Pause/resume has no preparation step and must not flash the button
      // into a spinner while the player is still stopping/starting.
      if (isPlaylistPlaying) {
        return playing ? player.pause() : player.resume();
      }

      updating.value = true;

      late final List<SpotubeFullTrackObject> fetchedInitialTracks;
      try {
        fetchedInitialTracks = await fetchInitialTracks();
      } catch (e, stack) {
        AppLogger.reportError(e, stack);
        if (!context.mounted) return;
        // A tap that loads nothing used to end in an unhandled async throw.
        // Offline (or with nothing cached) say so; anything else is unexpected.
        showToast(
          context: context,
          builder: (context, overlay) => SurfaceCard(
            child: Text(
              isOnline
                  ? context.l10n.something_went_wrong
                  : context.l10n.you_are_offline,
            ),
          ),
        );
        return;
      }

      if (fetchedInitialTracks.isEmpty || !context.mounted) return;

      final isRemoteDevice = await showSelectDeviceDialog(context, ref.read);
      if (isRemoteDevice == null) return;
      if (isRemoteDevice) {
        final remotePlayback = ref.read(connectProvider.notifier);
        final allTracks = await fetchAllTracks();
        await remotePlayback.load(
          WebSocketLoadEventData.playlist(
            tracks: allTracks,
            collection: playlist,
          ),
        );
      } else {
        // A no-op load leaves the previous queue in place; the playlist's
        // tail must not be appended to it.
        final committed = await playlistNotifier.load(
          fetchedInitialTracks,
          autoPlay: true,
        );
        if (!committed) return;
        playlistNotifier.addCollection(playlist.id);
        historyNotifier.addPlaylists([playlist]);

        unawaited(appendCollectionTail(
          appendTail: (tail) => playlistNotifier.addTracks(tail),
          readCollections: () => ref.read(audioPlayerProvider).collections,
          collectionId: playlist.id,
          alreadyLoaded: fetchedInitialTracks,
          fetchAll: fetchAllTracks,
          readEpoch: () => playlistNotifier.queueEpoch,
          readQueuedIds: () => ref
              .read(audioPlayerProvider)
              .tracks
              .map((element) => element.id)
              .toSet(),
        ));
      }
    } finally {
      if (context.mounted) {
        updating.value = false;
      }
    }
  }, [
    isPlaylistPlaying,
    playing,
    fetchInitialTracks,
    context,
    ref,
    playlist,
    playlistNotifier,
    historyNotifier,
    fetchAllTracks,
    updating,
    isOnline,
  ]);

  return (
    isPlaylistPlaying: isPlaylistPlaying,
    isPlaying: isPlaylistPlaying && playing,
    isLoading: isResolving || updating.value,
    fetchInitialTracks: fetchInitialTracks,
    fetchAllTracks: fetchAllTracks,
    onPlaybuttonPressed: onPlaybuttonPressed,
  );
}
