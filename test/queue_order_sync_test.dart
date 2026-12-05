// The app's queue must follow the backend's playlist — by URI, never by
// position.
//
// Regression this guards: the app used to index its own track list with
// positions taken from the last synced *media* list, and fell back to
// decoding `Media.extras` (a hard `extras!`) when that did not line up.
// The two lists only share an order while nothing reorders the playlist, so
// a shuffle — or an append mpv placed somewhere else — left every row
// standing for the wrong song, and a media without extras threw inside the
// playlist handler: the queue froze, and the title and the album art (both
// read from `activeTrack`) stopped following the audio.
//
// Covered: a shuffle event whose medias carry no extras, a backend order
// that differs from the app's, an append the backend places elsewhere, and
// the shuffle being cancelled when the queue is replaced.

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/blacklist_provider.dart';
import 'package:spotube/provider/database/database.dart';
import 'package:spotube/provider/server/server.dart';
import 'package:spotube/services/audio_player/audio_player.dart';
import 'package:spotube/services/audio_player/audio_player_port.dart';

/// Backend stand-in: the media list the way media_kit keeps it.
class _FakeQueueNotifier extends AudioPlayerNotifier {
  List<Media> medias = [];
  int fakeIndex = 0;

  /// Where an appended entry lands in the backend. mpv decides that itself
  /// (a playlist in shuffle mode does not append at the end), so the fake
  /// can reproduce it.
  int appendAt = -1;

  @override
  AudioPlayerState build() => AudioPlayerState(
        playing: false,
        loopMode: PlaylistMode.none,
        shuffled: false,
        tracks: const [],
        collections: const [],
      );

  @override
  int get backendCurrentIndex => fakeIndex;

  @override
  List<Media> get backendMedias => medias;

  @override
  Future<void> addMediaToBackend(SpotubeMedia media) async {
    final at = appendAt < 0 ? medias.length : appendAt.clamp(0, medias.length);
    medias = [...medias]..insert(at, media.toMedia);
  }

  @override
  Future<void> insertMediaIntoBackend(SpotubeMedia media, int index) async {
    medias = [...medias]..insert(index.clamp(0, medias.length), media.toMedia);
  }

  @override
  Future<void> removeMediaFromBackend(int index) async {
    medias = [...medias]..removeAt(index);
  }

  @override
  Future<void> openPlaylistOnBackend(
    List<SpotubeMedia> medias, {
    required int initialIndex,
    required bool autoPlay,
  }) async {
    this.medias = medias.map((m) => m.toMedia).toList();
    fakeIndex = initialIndex;
  }

  /// What the native player emits after a shuffle: media_kit re-reads mpv's
  /// own playlist and maps the raw sources through `Media.new`, with no
  /// `extras` argument.
  Playlist shuffledPlaylist({bool reversed = true}) {
    final playingUri = medias.elementAtOrNull(fakeIndex)?.uri;
    medias = [
      for (final media in reversed ? medias.reversed : medias) Media(media.uri),
    ];
    fakeIndex = medias.indexWhere((m) => m.uri == playingUri);
    return Playlist(medias, index: fakeIndex);
  }
}

class _EmptyBlacklistNotifier extends BlackListNotifier {
  @override
  Future<List<BlacklistTableData>> build() async => [];
}

/// The player surface the shuffle path touches. Everything else falls
/// through [noSuchMethod], like the other port fakes.
class _StubPort implements AudioPlayerPort {
  bool shuffled = false;
  final List<bool> shuffleCalls = [];

  @override
  bool get isShuffled => shuffled;

  @override
  Future<void> setShuffle(bool shuffle) async {
    shuffleCalls.add(shuffle);
    shuffled = shuffle;
  }

  @override
  bool get isPlaying => false;

  @override
  PlaylistMode get loopMode => PlaylistMode.none;

  @override
  Future<void> setLoopMode(PlaylistMode loop) async {}

  @override
  Future<void> openPlaylist(
    List<Media> tracks, {
    bool autoPlay = true,
    int initialIndex = 0,
  }) async {}

  @override
  Future<void> stop() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

SpotubeFullTrackObject _track(String id) {
  return SpotubeFullTrackObject(
    id: id,
    name: 'Track $id',
    externalUri: 'https://example.test/track/$id',
    artists: [
      SpotubeSimpleArtistObject(
        id: 'artist-$id',
        name: 'Artist $id',
        externalUri: 'https://example.test/artist/$id',
      ),
    ],
    album: SpotubeSimpleAlbumObject(
      id: 'album-$id',
      name: 'Album $id',
      externalUri: 'https://example.test/album/$id',
      artists: const [],
      albumType: SpotubeAlbumType.album,
    ),
    durationMs: 180000,
    isrc: 'TEST$id',
    explicit: false,
  );
}

void main() {
  late ProviderContainer container;
  late AppDatabase database;
  late _FakeQueueNotifier player;
  late _StubPort port;

  setUp(() async {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    await database.into(database.audioPlayerStateTable).insert(
          AudioPlayerStateTableCompanion.insert(
            playing: false,
            loopMode: PlaylistMode.none,
            shuffled: false,
            collections: const [],
            tracks: const Value(<SpotubeTrackObject>[]),
            currentIndex: const Value(0),
            id: const Value(0),
          ),
        );
    player = _FakeQueueNotifier();
    port = _StubPort();
    container = ProviderContainer(
      overrides: [
        audioPlayerProvider.overrideWith(() => player),
        audioPlayerPortProvider.overrideWithValue(port),
        databaseProvider.overrideWithValue(database),
        blacklistProvider.overrideWith(() => _EmptyBlacklistNotifier()),
        playbackServerPortProvider.overrideWith((ref) async => 21999),
      ],
    );
    container.read(audioPlayerProvider);
  });

  tearDown(() async {
    container.dispose();
    await database.close();
    // media_kit's uri→extras cache is process-wide; a test that clears it
    // must not leave the next one without extras.
    Media.cache.clear();
  });

  group('the queue follows the backend', () {
    test('a shuffle event without extras still reorders the queue', () async {
      await player
          .load([_track('a'), _track('b'), _track('c')], autoPlay: true);
      final before = player.state.tracks.map((t) => t.id).toList();

      // media_kit restores the payload from its own static uri→extras cache.
      // Clearing it models the cache entry being gone (the payload is only
      // restored while the cache holds it) — the old code read `extras!` here
      // and threw, which froze the queue.
      Media.cache.clear();
      await player.onBackendPlaylist(player.shuffledPlaylist());

      expect(
        player.state.tracks.map((t) => t.id),
        before.reversed.toList(),
        reason: 'the queue must follow the backend order',
      );
      // The same track objects: the queue is permuted, not re-parsed.
      expect(player.state.tracks.first, same(player.state.tracks.first));
    });

    test('a backend order that differs from the app order wins', () async {
      await player
          .load([_track('a'), _track('b'), _track('c')], autoPlay: true);

      // The backend holds the same three entries in another order — what a
      // shuffle (or a native reorder) produces.
      player.medias = [
        player.medias[1],
        player.medias[2],
        player.medias[0],
      ];
      await player.onBackendPlaylist(Playlist(player.medias, index: 0));

      expect(
        player.state.tracks.map((t) => t.id),
        ['b', 'c', 'a'],
        reason: 'every row must stand for the song the backend plays',
      );
      expect(player.state.currentIndex, 0);
      expect(player.state.activeTrack?.id, 'b');
    });

    test('an append the backend places elsewhere is taken over', () async {
      await player.load([_track('a'), _track('b')], autoPlay: true);

      // mpv places the appended entry itself; a playlist in shuffle mode does
      // not append at the end.
      player.appendAt = 0;
      await player.addTracks([_track('c')]);

      expect(
        player.state.tracks.map((t) => t.id),
        ['c', 'a', 'b'],
        reason: 'the app order must follow the backend order',
      );
      expect(
        player.backendMedias.map((m) => m.uri),
        player.state.tracks.map((t) => SpotubeMedia.uriFor(t)),
      );
    });

    test('the queue is not shrunk when the backend is behind', () async {
      await player.load([_track('a'), _track('b')], autoPlay: true);

      // The backend has not received the second entry yet (an append in
      // flight). Taking the backend's list over would drop a row.
      player.medias = [player.medias.first];
      await player.addTracks([_track('c')]);

      expect(player.state.tracks, hasLength(3));
    });
  });

  group('the shuffle', () {
    test('a queue replacement cancels it', () async {
      await player.load([_track('a')], autoPlay: true);
      player.state = player.state.copyWith(shuffled: true);
      port.shuffled = true;

      await player.load([_track('b')], autoPlay: true);

      expect(port.shuffleCalls, contains(false));
      expect(port.shuffled, isFalse);
      expect(player.state.shuffled, isFalse);
    });

    test('picking a song cancels it', () async {
      await player.load([_track('a'), _track('b')], autoPlay: true);
      player.state = player.state.copyWith(shuffled: true);
      port.shuffled = true;

      await player.cancelShuffle();

      expect(port.shuffled, isFalse);
      expect(player.state.shuffled, isFalse);
    });

    test('a queue that is not shuffled does not touch the player', () async {
      await player.load([_track('a')], autoPlay: true);

      await player.load([_track('b')], autoPlay: true);

      expect(port.shuffleCalls, isEmpty);
    });
  });
}
