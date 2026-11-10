import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:spotube/components/dialogs/select_device_dialog.dart';
import 'package:spotube/components/track_presentation/append_playback_tail.dart';
import 'package:spotube/components/track_presentation/presentation_props.dart';
import 'package:spotube/components/track_presentation/presentation_state.dart';

import 'package:spotube/models/connect/connect.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/connect/connect.dart';
import 'package:spotube/provider/history/history.dart';

Future<void> Function(SpotubeTrackObject track) useTrackTilePlayCallback(
  WidgetRef ref,
) {
  final context = useContext();
  final options = TrackPresentationOptions.of(context);
  final playlistNotifier = ref.watch(audioPlayerProvider.notifier);
  final historyNotifier = ref.watch(playbackHistoryActionsProvider);

  final onTapTrackTile = useCallback((SpotubeTrackObject track) async {
    final state = ref.read(presentationStateProvider(options.collection));
    final notifier =
        ref.read(presentationStateProvider(options.collection).notifier);

    if (state.selectedTracks.isNotEmpty) {
      if (state.selectedTracks.contains(track)) {
        notifier.deselectTrack(track);
      } else {
        notifier.selectTrack(track);
      }
      return;
    }

    final isRemoteDevice = await showSelectDeviceDialog(context, ref.read);
    if (isRemoteDevice == null) return;

    if (isRemoteDevice) {
      final remotePlayback = ref.read(connectProvider.notifier);
      final remoteQueue = ref.read(queueProvider);
      // Same rule as the local branch, but against the *remote* queue: the
      // collection being loaded there does not prove this row is in it, and
      // jumping the local player would move the wrong device. A missing row
      // is loaded (and appended when the fetched page lacks it), not jumped.
      final remoteIndex =
          remoteQueue.tracks.indexWhere((element) => element.id == track.id);
      if (remoteIndex != -1) {
        await remotePlayback.jumpTo(remoteIndex);
      } else {
        final tracks = await options.pagination.onFetchAll();
        // The screen may show a sorted or filtered order, so the tapped
        // track's position has to be resolved against this list by id.
        var initialIndex =
            tracks.indexWhere((element) => element.id == track.id);
        final tracksToLoad = initialIndex == -1
            ? <SpotubeTrackObject>[...tracks, track]
            : tracks;
        if (initialIndex == -1) initialIndex = tracksToLoad.length - 1;

        await remotePlayback.load(
          options.collection is SpotubeSimpleAlbumObject
              ? WebSocketLoadEventData.album(
                  tracks: tracksToLoad,
                  collection: options.collection as SpotubeSimpleAlbumObject,
                  initialIndex: initialIndex,
                  startAtId: track.id,
                )
              : WebSocketLoadEventData.playlist(
                  tracks: tracksToLoad,
                  collection: options.collection as SpotubeSimplePlaylistObject,
                  initialIndex: initialIndex,
                  startAtId: track.id,
                ),
        );
      }
    } else {
      // Picking a song cancels the shuffle. The shuffle was applied to the
      // queue, and mpv's shuffle also decides where later entries land — so
      // a shuffle that survives the pick means the queue plays in an order
      // the user did not ask for, and the row they tapped is not necessarily
      // the row that plays.
      await playlistNotifier.cancelShuffle();

      // Read fresh queue state at tap time instead of watching it.
      final queueTracks = ref.read(audioPlayerProvider.select((s) => s.tracks));
      // Membership, not collection membership: a collection can be listed as
      // active while the tapped row is not in the queue at all (the tail
      // append failed, or only part of a paginated collection was added).
      // Jumping to a missing index is a silent no-op, so the old track kept
      // playing and every tap on that row looked dead. Load the collection
      // instead, exactly as a tap from a non-active collection would.
      if (AudioPlayerState.listContainsTrack(queueTracks, track) &&
          await playlistNotifier.jumpToTrack(track)) {
        return;
      }

      // Start on the page already on screen; the tail of the collection
      // streams into the queue in the background.
      final initialTracks = options.tracks;
      // The rows render `presentationTracks`, which the sort dropdown and
      // the track filter reorder relative to this list, while the queue
      // loads in `initialTracks` order. `startAt` resolves the tapped track
      // by identity after the blacklist filter and URI dedupe, so a sorted
      // view and a filtered row both start the right song.
      final tracksToLoad =
          initialTracks.any((element) => element.id == track.id)
              ? initialTracks
              : <SpotubeTrackObject>[...initialTracks, track];

      // `load` reports whether it replaced the queue. A no-op load (every
      // track filtered out, or the tapped row itself blacklisted) leaves the
      // previous queue playing — and appending the collection's tail to it
      // would glue the rest of that collection onto whatever was playing.
      final committed = await playlistNotifier.load(
        tracksToLoad,
        startAt: track,
        autoPlay: true,
      );
      if (!committed) return;

      playlistNotifier.addCollection(options.collectionId);
      if (options.collection is SpotubeSimpleAlbumObject) {
        historyNotifier
            .addAlbums([options.collection as SpotubeSimpleAlbumObject]);
      } else {
        historyNotifier
            .addPlaylists([options.collection as SpotubeSimplePlaylistObject]);
      }
      unawaited(appendCollectionTail(
        appendTail: (tail) => playlistNotifier.addTracks(tail),
        readCollections: () => ref.read(audioPlayerProvider).collections,
        collectionId: options.collectionId,
        alreadyLoaded: initialTracks,
        fetchAll: options.pagination.onFetchAll,
        readEpoch: () => playlistNotifier.queueEpoch,
        readQueuedIds: () => ref
            .read(audioPlayerProvider)
            .tracks
            .map((element) => element.id)
            .toSet(),
      ));
    }
  }, [options, playlistNotifier, historyNotifier]);

  return onTapTrackTile;
}
