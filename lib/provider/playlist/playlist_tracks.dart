import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/metadata_plugin/library/tracks.dart';
import 'package:spotube/provider/metadata_plugin/tracks/playlist.dart';
import 'package:spotube/provider/playlist/liked_tracks_playlist_id.dart';
import 'package:spotube/provider/playlist_download_provider.dart';

/// First page of [playlist]'s tracks for an immediate queue load.
///
/// [read] is a `read` tear-off (`WidgetRef.read` in widgets,
/// `ProviderContainer.read` in tests) — the helpers only ever read, which is
/// also what makes them unit-testable without pumping widgets.
///
/// Liked Tracks reads the `savedTracks` snapshot (stale-while-revalidate, so
/// it answers offline). A regular playlist reads the network provider, and on
/// failure falls back to the mirror — the same rule `PlaylistPage` renders
/// by — so an offline mirrored playlist still plays its downloaded subset.
/// Throws when neither answers (never mirrored, unreachable); callers turn
/// that into a toast, never a dead tap.
///
/// [limit], when set, asks for `limit` tracks instead of the provider's own
/// page size (a `limit`-sized single request); the fallback order is
/// unchanged. `null` keeps the provider's page 1.
Future<List<SpotubeFullTrackObject>> fetchPlaylistInitialTracks(
  T Function<T>(ProviderListenable<T> provider) read,
  SpotubeSimplePlaylistObject playlist, {
  int? limit,
}) async {
  if (playlist.id == likedTracksPlaylistId) {
    if (limit != null) {
      try {
        final page = await read(metadataPluginSavedTracksProvider.notifier)
            .fetch(0, limit);
        return page.items;
      } catch (_) {
        // Fall through to the provider's own page-1 state below.
      }
    }
    final tracks = await read(metadataPluginSavedTracksProvider.future);
    return tracks.items;
  }

  try {
    if (limit != null) {
      final page =
          await read(metadataPluginPlaylistTracksProvider(playlist.id).notifier)
              .fetch(0, limit);
      return page.items;
    }
    final result = await read(
      metadataPluginPlaylistTracksProvider(playlist.id).future,
    );
    return result.items;
  } catch (e, stack) {
    // An empty playlist is a legitimate `[]` from the network above, never
    // from here: an empty mirror means there is nothing to serve, so the
    // original failure propagates and the caller toasts instead of
    // silently loading nothing.
    final mirrored = await read(
      mirroredPlaylistTracksProvider(playlist.id).future,
    );
    if (mirrored.isEmpty) Error.throwWithStackTrace(e, stack);
    return mirrored;
  }
}

/// The whole [playlist] for queue completion and remote playback.
///
/// Page 1 first (so audio starts on the tap), then the provider walk.
/// Offline the walk throws and the already-loaded page 1 is what plays —
/// `appendCollectionTail` drops a failed tail by design.
Future<List<SpotubeFullTrackObject>> fetchPlaylistAllTracks(
  T Function<T>(ProviderListenable<T> provider) read,
  SpotubeSimplePlaylistObject playlist,
) async {
  await fetchPlaylistInitialTracks(read, playlist);

  if (playlist.id == likedTracksPlaylistId) {
    return read(metadataPluginSavedTracksProvider.notifier).fetchAll();
  }

  return read(metadataPluginPlaylistTracksProvider(playlist.id).notifier)
      .fetchAll();
}
