/// Media-id codec for the car browse tree.
///
/// `audio_service`'s Android side passes back *only* the media id string to
/// `getChildren` / `playFromMediaId`; Android Auto caches ids across app
/// restarts and may replay one it was shown earlier. So every id is
/// self-describing and re-resolvable: the collection a track belongs to is
/// encoded in the id, not kept only in memory.
///
/// Scheme (all segments after the `spotube:` prefix are percent-encoded with
/// [Uri.encodeComponent]; track ids can contain `:`, `/`, `?`, local paths…):
///
/// ```
/// root                                            (supplied by audio_service, not produced here)
/// recent                                          (audio_service recent root id)
/// spotube:liked
/// spotube:playlists
/// spotube:playlist:<encoded playlist id>
/// spotube:downloads
/// spotube:recent
/// spotube:track:<encoded collection key>:<encoded track id>
/// ```
///
/// Collection keys (also the `collectionKey` remembered per browsed list):
///
/// ```
/// liked                    Liked Tracks
/// playlist:<playlist id>   one saved playlist
/// downloads                completed downloads
/// recent                   recently played history
/// search:<query>           one search result set
/// ```
///
/// A *car* item can never be both browsable and playable, so containers use
/// `playable: false` ids that are not `spotube:track:…`.
library;

/// Root id `audio_service` sends for a normal browse (not produced here).
const kCarRootMediaId = 'root';

/// Root id `audio_service` sends for a "recent" request
/// (`AudioService.recentRootId`); `getChildren("recent")` must answer.
const kCarRecentRootMediaId = 'recent';

/// `AudioService`'s now-playing / queue ids stay the raw `track.id`; car
/// browse ids are namespaced under this prefix so they can never collide.
const kCarMediaScheme = 'spotube';

const kCarLikedNodeId = '$kCarMediaScheme:liked';
const kCarPlaylistsNodeId = '$kCarMediaScheme:playlists';
const kCarDownloadsNodeId = '$kCarMediaScheme:downloads';
const kCarRecentNodeId = '$kCarMediaScheme:recent';

const kCarLikedCollectionKey = 'liked';
const kCarDownloadsCollectionKey = 'downloads';
const kCarRecentCollectionKey = 'recent';

const _kPlaylistNodePrefix = '$kCarMediaScheme:playlist:';
const _kPlaylistCollectionPrefix = 'playlist:';
const _kTrackPrefix = '$kCarMediaScheme:track:';
const _kSearchCollectionPrefix = 'search:';

/// Which kind of car media id this is.
enum CarMediaKind {
  likedNode,
  playlistsNode,
  playlistNode,
  downloadsNode,
  recentNode,
  track,
}

/// A parsed car media id. `root` / `recent` (OS-supplied) are not parsed
/// here; handle [kCarRootMediaId] / [kCarRecentRootMediaId] first.
class CarMediaId {
  const CarMediaId(this.kind, {this.collectionKey, this.trackId});

  final CarMediaKind kind;

  /// Collection key for [CarMediaKind.track]; the playlist id for
  /// [CarMediaKind.playlistNode].
  final String? collectionKey;

  /// Track id for [CarMediaKind.track].
  final String? trackId;

  // ---------------------------------------------------------------- encoding

  static String likedNode() => kCarLikedNodeId;
  static String playlistsNode() => kCarPlaylistsNodeId;
  static String downloadsNode() => kCarDownloadsNodeId;
  static String recentNode() => kCarRecentNodeId;

  static String playlistNode(String playlistId) =>
      '$_kPlaylistNodePrefix${_encode(playlistId)}';

  static String playlistCollectionKey(String playlistId) =>
      '$_kPlaylistCollectionPrefix${_encode(playlistId)}';

  static String searchCollectionKey(String query) =>
      '$_kSearchCollectionPrefix${_encode(query.trim())}';

  /// `spotube:track:<collectionKey>:<trackId>`, both encoded.
  static String track(String collectionKey, String trackId) =>
      '$_kTrackPrefix${_encode(collectionKey)}:${_encode(trackId)}';

  // ---------------------------------------------------------------- decoding

  static bool isCarMediaId(String id) => id.startsWith('$kCarMediaScheme:');

  static CarMediaId? parse(String id) {
    if (id == kCarLikedNodeId) {
      return const CarMediaId(CarMediaKind.likedNode);
    }
    if (id == kCarPlaylistsNodeId) {
      return const CarMediaId(CarMediaKind.playlistsNode);
    }
    if (id == kCarDownloadsNodeId) {
      return const CarMediaId(CarMediaKind.downloadsNode);
    }
    if (id == kCarRecentNodeId) {
      return const CarMediaId(CarMediaKind.recentNode);
    }
    if (id.startsWith(_kPlaylistNodePrefix)) {
      final raw = id.substring(_kPlaylistNodePrefix.length);
      final playlistId = _decode(raw);
      if (playlistId == null || playlistId.isEmpty) return null;
      return CarMediaId(
        CarMediaKind.playlistNode,
        collectionKey: playlistCollectionKey(playlistId),
        trackId: playlistId,
      );
    }
    if (id.startsWith(_kTrackPrefix)) {
      final rest = id.substring(_kTrackPrefix.length);
      // `_encode` escapes `:`, so the first unencoded `:` is the separator.
      final sep = rest.indexOf(':');
      if (sep <= 0 || sep == rest.length - 1) return null;
      final collectionKey = _decode(rest.substring(0, sep));
      final trackId = _decode(rest.substring(sep + 1));
      if (collectionKey == null || trackId == null) return null;
      if (collectionKey.isEmpty || trackId.isEmpty) return null;
      return CarMediaId(
        CarMediaKind.track,
        collectionKey: collectionKey,
        trackId: trackId,
      );
    }
    return null;
  }

  /// Playlist id out of a `playlist:<id>` collection key, `null` if not one.
  static String? playlistIdOfCollectionKey(String collectionKey) {
    if (!collectionKey.startsWith(_kPlaylistCollectionPrefix)) return null;
    final encoded = collectionKey.substring(_kPlaylistCollectionPrefix.length);
    final id = _decode(encoded);
    return (id == null || id.isEmpty) ? null : id;
  }

  /// Query out of a `search:<query>` collection key, `null` if not one.
  static String? queryOfCollectionKey(String collectionKey) {
    if (!collectionKey.startsWith(_kSearchCollectionPrefix)) return null;
    final encoded = collectionKey.substring(_kSearchCollectionPrefix.length);
    final query = _decode(encoded);
    return (query == null || query.isEmpty) ? null : query;
  }

  static String _encode(String value) => Uri.encodeComponent(value);

  static String? _decode(String value) {
    try {
      return Uri.decodeComponent(value);
    } catch (_) {
      // `Uri.decodeComponent` throws `FormatException` on a stray `%`.
      return null;
    }
  }
}
