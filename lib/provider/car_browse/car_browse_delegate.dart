import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart';
import 'package:flutter/material.dart' show Locale;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/l10n/l10n.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/audio_player/append_collection_tail.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/database/database.dart';
import 'package:spotube/provider/history/history.dart';
import 'package:spotube/provider/metadata_plugin/library/playlists.dart';
import 'package:spotube/provider/metadata_plugin/library/tracks.dart';
import 'package:spotube/provider/metadata_plugin/search/tracks.dart';
import 'package:spotube/provider/playlist/liked_tracks_playlist_id.dart';
import 'package:spotube/provider/playlist/playlist_tracks.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';
import 'package:spotube/services/audio_services/car_browse.dart';
import 'package:spotube/services/audio_services/car_media_id.dart';
import 'package:spotube/services/audio_services/track_media_item.dart';
import 'package:spotube/services/downloads/download_store.dart';
import 'package:spotube/services/logger/logger.dart';

/// How many items a car collection returns. Android Auto renders a folder;
/// it has no paging UI through `audio_service`, so a single `limit`-sized
/// request keeps the browse fast and the list useful.
const int kCarBrowsePageSize = 100;

/// How many recently-played tracks the car gets.
const int kCarRecentLimit = 50;

/// LRU bound on collections remembered for `playFromMediaId`.
const int _kMaxCachedCollections = 8;

/// Android Auto / Android Automotive media-browser tree.
///
/// Registered as [carBrowseDelegateProvider] and handed to
/// `MobileAudioService`. Everything is read through [ref]; nothing here
/// needs a `BuildContext`. Implementations never throw — `getChildren`
/// returns an empty folder and `playFromMediaId` no-ops — because a thrown
/// error becomes a car-side browse error (an empty library).
///
/// Tree (labels localized):
///
/// ```
/// root
/// ├── Liked Tracks
/// ├── Playlists → <saved playlist> → tracks
/// ├── Downloads
/// └── Recently Played
/// recent → recently played tracks (Android Auto's Recent root)
/// ```
class CarBrowseDelegateImpl implements CarBrowseDelegate {
  CarBrowseDelegateImpl(this.ref);

  final Ref ref;

  /// Collections browsed this session, keyed by collection key, so a car
  /// can tap a track without re-fetching the list. LRU, bounded.
  final Map<String, List<SpotubeTrackObject>> _browsedCollections =
      <String, List<SpotubeTrackObject>>{};

  /// Saved playlists seen this session, by id.
  final Map<String, SpotubeSimplePlaylistObject> _playlistsById =
      <String, SpotubeSimplePlaylistObject>{};

  /// `spotube:track:…` id → item, for `getMediaItem` and a last-resort
  /// single-track fallback. Bounded.
  final Map<String, MediaItem> _itemsByMediaId = <String, MediaItem>{};

  /// Track object per media id (for `getMediaItem` / fallback playback).
  final Map<String, SpotubeTrackObject> _tracksByMediaId =
      <String, SpotubeTrackObject>{};

  // ------------------------------------------------------------------ read

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    try {
      if (parentMediaId == kCarRootMediaId) return _rootChildren();
      if (parentMediaId == kCarRecentRootMediaId) {
        return _trackChildren(await _recentTracks(), kCarRecentCollectionKey);
      }
      final parsed = CarMediaId.parse(parentMediaId);
      if (parsed == null) return const [];
      switch (parsed.kind) {
        case CarMediaKind.likedNode:
          return _trackChildren(await _likedTracks(), kCarLikedCollectionKey);
        case CarMediaKind.playlistsNode:
          return _playlistChildren(await _savedPlaylists());
        case CarMediaKind.downloadsNode:
          return _trackChildren(
              await _downloadedTracks(), kCarDownloadsCollectionKey);
        case CarMediaKind.recentNode:
          return _trackChildren(await _recentTracks(), kCarRecentCollectionKey);
        case CarMediaKind.playlistNode:
          final playlist = await _playlistById(parsed.trackId!);
          if (playlist == null) return const [];
          return _trackChildren(
            await _playlistTracks(playlist),
            parsed.collectionKey ??
                CarMediaId.playlistCollectionKey(playlist.id),
          );
        case CarMediaKind.track:
          return const []; // a track is a leaf
      }
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.getChildren($parentMediaId)');
      return const [];
    }
  }

  @override
  Future<MediaItem?> getMediaItem(String mediaId) async {
    if (_itemsByMediaId.containsKey(mediaId)) return _itemsByMediaId[mediaId];
    final track = _tracksByMediaId[mediaId];
    if (track == null) return null;
    return _trackItem(
        track, track.id, _collectionKeyForMediaId(mediaId) ?? track.id);
  }

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    if (query.trim().isEmpty) return const [];
    try {
      final tracks = await _searchTracks(query);
      return _trackChildren(tracks, CarMediaId.searchCollectionKey(query));
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.search($query)');
      return const [];
    }
  }

  // --------------------------------------------------------------- playback

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    try {
      final parsed = CarMediaId.parse(mediaId);
      if (parsed == null || parsed.kind != CarMediaKind.track) {
        AppLogger.reportError(
          StateError('not a playable car media id: $mediaId'),
          StackTrace.current,
          'car.playFromMediaId',
        );
        return;
      }
      await _playFromCollection(
          parsed.collectionKey!, parsed.trackId!, mediaId);
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.playFromMediaId($mediaId)');
    }
  }

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    try {
      final tracks = await _searchTracks(query);
      if (tracks.isEmpty) return;
      await _startPlayback(tracks: tracks, initialIndex: 0);
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.playFromSearch($query)');
    }
  }

  // ------------------------------------------------------------- collections

  List<MediaItem> _rootChildren() {
    final l10n = _l10n();
    return [
      MediaItem(
        id: CarMediaId.likedNode(),
        title: l10n.liked_tracks,
        playable: false,
      ),
      MediaItem(
        id: CarMediaId.playlistsNode(),
        title: l10n.playlists,
        playable: false,
      ),
      MediaItem(
        id: CarMediaId.downloadsNode(),
        title: l10n.downloads,
        playable: false,
      ),
      MediaItem(
        id: CarMediaId.recentNode(),
        title: l10n.recently_played,
        playable: false,
      ),
    ];
  }

  List<MediaItem> _playlistChildren(
      List<SpotubeSimplePlaylistObject> playlists) {
    return [
      for (final playlist in playlists) _playlistItem(playlist),
    ];
  }

  MediaItem _playlistItem(SpotubeSimplePlaylistObject playlist) {
    final artUrls = [
      for (final image in playlist.images)
        if (image.url.startsWith('http')) image.url,
    ];
    return MediaItem(
      id: CarMediaId.playlistNode(playlist.id),
      title: playlist.name,
      artist: playlist.owner.name.isEmpty ? null : playlist.owner.name,
      artUri: artUrls.isEmpty ? null : Uri.parse(artUrls.first),
      playable: false,
    );
  }

  List<MediaItem> _trackChildren(
    List<SpotubeTrackObject> tracks,
    String collectionKey,
  ) {
    _rememberCollection(collectionKey, tracks);
    final items = <MediaItem>[
      for (final track in tracks) _trackItem(track, track.id, collectionKey),
    ];
    for (final item in items) {
      _rememberItem(item.id, item);
    }
    return items;
  }

  MediaItem _trackItem(
    SpotubeTrackObject track,
    String trackId,
    String collectionKey,
  ) {
    final id = CarMediaId.track(collectionKey, trackId);
    _tracksByMediaId[id] = track;
    _trim(_tracksByMediaId, 1000);
    return trackToMediaItem(
      track,
      id: id,
      allowLocalFile: false, // a car cannot read app-private files
    );
  }

  Future<List<SpotubeTrackObject>> _likedTracks() async {
    final notifier = ref.read(metadataPluginSavedTracksProvider.notifier);
    try {
      final page = await notifier.fetch(0, kCarBrowsePageSize);
      return page.items;
    } catch (e, stack) {
      // Fall back to whatever is already loaded / snapshotted.
      try {
        return (await ref.read(metadataPluginSavedTracksProvider.future)).items;
      } catch (_) {
        AppLogger.reportError(e, stack, 'car.liked');
        return const [];
      }
    }
  }

  Future<List<SpotubeSimplePlaylistObject>> _savedPlaylists() async {
    final notifier = ref.read(metadataPluginSavedPlaylistsProvider.notifier);
    try {
      final page = await notifier.fetch(0, kCarBrowsePageSize);
      final playlists = page.items;
      for (final playlist in playlists) {
        _playlistsById[playlist.id] = playlist;
      }
      return playlists;
    } catch (e, stack) {
      try {
        final playlists =
            (await ref.read(metadataPluginSavedPlaylistsProvider.future)).items;
        for (final playlist in playlists) {
          _playlistsById[playlist.id] = playlist;
        }
        return playlists;
      } catch (_) {
        AppLogger.reportError(e, stack, 'car.playlists');
        return const [];
      }
    }
  }

  Future<SpotubeSimplePlaylistObject?> _playlistById(String id) async {
    final cached = _playlistsById[id];
    if (cached != null) return cached;
    // Not seen yet (car replayed a cached id after a restart): the saved
    // list is the only source.
    await _savedPlaylists();
    return _playlistsById[id];
  }

  Future<List<SpotubeFullTrackObject>> _playlistTracks(
    SpotubeSimplePlaylistObject playlist,
  ) {
    return fetchPlaylistInitialTracks(ref.read, playlist,
        limit: kCarBrowsePageSize);
  }

  Future<List<SpotubeTrackObject>> _downloadedTracks() async {
    try {
      final rows = await allDownloads(ref.read(databaseProvider));
      final tracks = <SpotubeTrackObject>[];
      final seen = <String>{};
      for (final row in rows) {
        if (row.status != DownloadPersistedStatus.completed) continue;
        try {
          final track = SpotubeTrackObject.fromJson(
            jsonDecode(row.trackData) as Map<String, dynamic>,
          );
          if (seen.add(track.id)) tracks.add(track);
        } catch (e, stack) {
          AppLogger.reportError(e, stack, 'car.downloads');
        }
      }
      return tracks;
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.downloads');
      return const [];
    }
  }

  Future<List<SpotubeTrackObject>> _recentTracks() async {
    try {
      final db = ref.read(databaseProvider);
      final rows = await db.customSelect(
        'SELECT data FROM history_table '
        'WHERE type = ? ORDER BY created_at DESC LIMIT ?',
        variables: [
          Variable.withString(HistoryEntryType.track.name),
          Variable.withInt(kCarRecentLimit * 3),
        ],
        readsFrom: {db.historyTable},
      ).get();
      final tracks = <SpotubeTrackObject>[];
      final seen = <String>{};
      for (final row in rows) {
        try {
          final track = SpotubeTrackObject.fromJson(
            jsonDecode(row.read<String>('data')) as Map<String, dynamic>,
          );
          if (seen.add(track.id)) tracks.add(track);
          if (tracks.length >= kCarRecentLimit) break;
        } catch (e, stack) {
          AppLogger.reportError(e, stack, 'car.recent');
        }
      }
      return tracks;
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.recent');
      return const [];
    }
  }

  Future<List<SpotubeFullTrackObject>> _searchTracks(String query) async {
    try {
      final result = await ref.read(
        metadataPluginSearchTracksProvider(query.trim()).future,
      );
      return result.items;
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.search');
      return const [];
    }
  }

  /// Resolve a `spotube:track:<collection>:<trackId>` and start playback.
  Future<void> _playFromCollection(
    String collectionKey,
    String trackId,
    String mediaId,
  ) async {
    var tracks = await _collectionTracks(collectionKey);
    var index = tracks.indexWhere((track) => track.id == trackId);

    if (index < 0) {
      // The list moved on; a track we handed out still plays on its own.
      final cached = _tracksByMediaId[mediaId];
      if (cached != null) {
        tracks = [cached];
        index = 0;
      } else {
        AppLogger.reportError(
          StateError('track $trackId no longer in $collectionKey'),
          StackTrace.current,
          'car.playFromMediaId',
        );
        return;
      }
    }

    final collectionId = _collectionIdFor(collectionKey);
    final playlist =
        (collectionId == null || collectionId == likedTracksPlaylistId)
            ? null
            : _playlistsById[collectionId];

    await _startPlayback(
      tracks: tracks,
      initialIndex: index,
      collectionId: collectionId,
      playlist: playlist,
      // Tail streaming needs full tracks; liked + saved playlists qualify.
      fullPage: (collectionId == likedTracksPlaylistId || playlist != null)
          ? tracks.whereType<SpotubeFullTrackObject>().toList()
          : null,
    );
  }

  Future<List<SpotubeTrackObject>> _collectionTracks(
      String collectionKey) async {
    final cached = _browsedCollections[collectionKey];
    if (cached != null && cached.isNotEmpty) return cached;

    if (collectionKey == kCarLikedCollectionKey) return _likedTracks();
    if (collectionKey == kCarDownloadsCollectionKey) return _downloadedTracks();
    if (collectionKey == kCarRecentCollectionKey) return _recentTracks();

    final playlistId = CarMediaId.playlistIdOfCollectionKey(collectionKey);
    if (playlistId != null) {
      final playlist = await _playlistById(playlistId);
      if (playlist == null) return const [];
      return _playlistTracks(playlist);
    }
    final query = CarMediaId.queryOfCollectionKey(collectionKey);
    if (query != null) return _searchTracks(query);

    return const [];
  }

  /// `liked` → `user-liked-tracks`, `playlist:x` → `x`, …
  String? _collectionIdFor(String collectionKey) {
    if (collectionKey == kCarLikedCollectionKey) return likedTracksPlaylistId;
    return CarMediaId.playlistIdOfCollectionKey(collectionKey);
  }

  // -------------------------------------------------------------- playback

  Future<void> _startPlayback({
    required List<SpotubeTrackObject> tracks,
    required int initialIndex,
    String? collectionId,
    SpotubeSimplePlaylistObject? playlist,
    List<SpotubeFullTrackObject>? fullPage,
  }) async {
    if (tracks.isEmpty) return;
    final notifier = ref.read(audioPlayerProvider.notifier);

    final committed = await notifier.load(
      tracks,
      initialIndex: initialIndex.clamp(0, tracks.length - 1),
      autoPlay: true,
    );
    if (!committed) return;

    if (collectionId != null) await notifier.addCollection(collectionId);
    if (playlist != null) {
      await ref.read(playbackHistoryActionsProvider).addPlaylists([playlist]);
    }

    // A car can't page a huge library; stream the rest of the collection
    // into the queue in the background, exactly like the app does on tap.
    if (fullPage != null && fullPage.isNotEmpty && collectionId != null) {
      unawaited(appendCollectionTail(
        appendTail: (tail) => notifier.addTracks(tail),
        readCollections: () => ref.read(audioPlayerProvider).collections,
        collectionId: collectionId,
        alreadyLoaded: fullPage,
        fetchAll: () async {
          if (collectionId == likedTracksPlaylistId) {
            return ref
                .read(metadataPluginSavedTracksProvider.notifier)
                .fetchAll();
          }
          if (playlist == null) return fullPage;
          return fetchPlaylistAllTracks(ref.read, playlist);
        },
        readEpoch: () => notifier.queueEpoch,
        readQueuedIds: () =>
            ref.read(audioPlayerProvider).tracks.map((e) => e.id).toSet(),
      ));
    }
  }

  // -------------------------------------------------------------- internals

  AppLocalizations _l10n() {
    final locale = ref.read(userPreferencesProvider).locale;
    return lookupAppLocalizations(
      locale.languageCode == 'system' ? const Locale('en') : locale,
    );
  }

  String? _collectionKeyForMediaId(String mediaId) =>
      CarMediaId.parse(mediaId)?.collectionKey;

  void _rememberCollection(String key, List<SpotubeTrackObject> tracks) {
    _browsedCollections.remove(key);
    _browsedCollections[key] = tracks;
    _trim(_browsedCollections, _kMaxCachedCollections);
  }

  void _rememberItem(String mediaId, MediaItem item) {
    _itemsByMediaId.remove(mediaId);
    _itemsByMediaId[mediaId] = item;
    _trim(_itemsByMediaId, 1000);
  }

  void _trim<V>(Map<String, V> map, int max) {
    while (map.length > max) {
      map.remove(map.keys.first);
    }
  }
}

/// The car browse delegate. Kept alive for the app lifetime.
final carBrowseDelegateProvider = Provider<CarBrowseDelegate>(
  (ref) => CarBrowseDelegateImpl(ref),
);
