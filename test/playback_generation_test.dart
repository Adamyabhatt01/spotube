// Queue generation: who owns the queue when two operations overlap.
//
// Regression this guards: the queue had no single owner. A session restore
// that finished after the user's first tap replaced the queue with the
// previous session's; a stop that landed while a load was resolving was
// undone by that load; a "play next" insert that ran into a queue
// replacement kept writing into the backend playlist the replacement was
// about to open. Every one of those ends with the queue describing one thing
// and the backend holding another.
//
// Covered: the load's commitment result, the restore yielding to a user
// load, a stop cancelling an in-flight load, the "play next" insert
// dropping its tail when the queue is replaced, a removal waiting for a
// bulk append to settle, and the blacklist reaching the live queue.

import 'dart:async';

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

class _RecordingBackendNotifier extends AudioPlayerNotifier {
  final List<String> backendCalls = [];
  final List<SpotubeTrackObject> backendQueue = [];

  List<Media> medias = const [];
  int fakeIndex = 0;

  @override
  AudioPlayerState build() => _playerState(tracks: const []);

  @override
  List<Media> get backendMedias => medias;

  void backendOpen(List<SpotubeMedia> opened) {
    backendQueue
      ..clear()
      ..addAll(opened.map((m) => m.track));
    medias = opened.map((m) => m.toMedia).toList();
  }

  @override
  Future<void> addMediaToBackend(SpotubeMedia media) async {
    backendCalls.add('add:${media.track.id}');
    backendQueue.add(media.track);
    medias = [...medias, media.toMedia];
  }

  @override
  Future<void> insertMediaIntoBackend(SpotubeMedia media, int index) async {
    backendCalls.add('insert:$index:${media.track.id}');
    final at = index.clamp(0, backendQueue.length);
    backendQueue.insert(at, media.track);
    medias = [...medias]..insert(at, media.toMedia);
  }

  @override
  Future<void> removeMediaFromBackend(int index) async {
    backendCalls.add('remove:$index');
    backendQueue.removeAt(index);
    medias = [...medias]..removeAt(index);
  }

  @override
  Future<void> jumpToBackend(int index) async {
    backendCalls.add('jump:$index');
    fakeIndex = index;
  }

  @override
  Future<void> openPlaylistOnBackend(
    List<SpotubeMedia> medias, {
    required int initialIndex,
    required bool autoPlay,
  }) async {
    backendCalls.add('open:$initialIndex:${medias.length}');
    backendOpen(medias);
  }

  @override
  int get backendCurrentIndex => fakeIndex;
}

/// Backend whose `openPlaylist` parks until [gate] completes, modelling the
/// window where a load is resolving while the user acts.
class _BlockingOpenNotifier extends _RecordingBackendNotifier {
  final Completer<void> gate = Completer<void>();
  bool block = false;

  @override
  Future<void> openPlaylistOnBackend(
    List<SpotubeMedia> medias, {
    required int initialIndex,
    required bool autoPlay,
  }) async {
    backendCalls.add('open:$initialIndex:${medias.length}');
    if (block) await gate.future;
    backendOpen(medias);
  }
}

/// Backend where the first append of [blockId] parks until [gate] completes.
class _BlockingAppendNotifier extends _RecordingBackendNotifier {
  String? blockId;
  final Completer<void> gate = Completer<void>();
  bool _blocked = false;

  @override
  Future<void> addMediaToBackend(SpotubeMedia media) async {
    if (!_blocked && media.track.id == blockId) {
      _blocked = true;
      backendCalls.add('awaiting:${media.track.id}');
      await gate.future;
    }
    await super.addMediaToBackend(media);
  }

  @override
  Future<void> insertMediaIntoBackend(SpotubeMedia media, int index) async {
    if (!_blocked && media.track.id == blockId) {
      _blocked = true;
      backendCalls.add('awaiting:${media.track.id}');
      await gate.future;
    }
    await super.insertMediaIntoBackend(media, index);
  }
}

/// The player surface the restore path touches. Everything else falls
/// through [noSuchMethod], like the other port fakes.
class _StubBackendPort implements AudioPlayerPort {
  final List<List<Media>> opened = [];
  bool stopped = false;

  @override
  bool get isPlaying => false;

  @override
  bool get isShuffled => false;

  @override
  PlaylistMode get loopMode => PlaylistMode.none;

  @override
  Future<void> setLoopMode(PlaylistMode loop) async {}

  @override
  Future<void> setShuffle(bool shuffle) async {}

  @override
  Future<void> openPlaylist(
    List<Media> tracks, {
    bool autoPlay = true,
    int initialIndex = 0,
  }) async {
    opened.add(tracks);
  }

  @override
  Future<void> stop() async {
    stopped = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubBlacklistNotifier extends BlackListNotifier {
  final Set<String> blockedIds = {};
  List<BlacklistTableData> rows = [];

  @override
  Future<List<BlacklistTableData>> build() async => rows;

  @override
  bool contains(SpotubeTrackObject track) =>
      blockedIds.contains(track.id) ||
      track.artists.any((a) => blockedIds.contains(a.id));
}

SpotubeFullTrackObject _testTrack(String id) {
  return SpotubeFullTrackObject(
    id: id,
    name: 'Test Track $id',
    externalUri: 'https://example.test/track/$id',
    artists: [
      SpotubeSimpleArtistObject(
        id: 'test-artist-1',
        name: 'Test Artist',
        externalUri: 'https://example.test/artist/1',
      ),
    ],
    album: SpotubeSimpleAlbumObject(
      id: 'test-album-1',
      name: 'Test Album',
      externalUri: 'https://example.test/album/1',
      artists: const [],
      albumType: SpotubeAlbumType.album,
    ),
    durationMs: 180000,
    isrc: 'TEST00000001',
    explicit: false,
  );
}

AudioPlayerState _playerState({
  required List<SpotubeTrackObject> tracks,
  int currentIndex = 0,
  bool playing = false,
  bool shuffled = false,
  PlaylistMode loopMode = PlaylistMode.none,
}) {
  return AudioPlayerState(
    playing: playing,
    loopMode: loopMode,
    shuffled: shuffled,
    collections: const [],
    currentIndex: currentIndex,
    tracks: tracks,
  );
}

void main() {
  late ProviderContainer container;
  late AppDatabase database;

  Future<ProviderContainer> makeContainer(
    AudioPlayerNotifier notifier, {
    BlackListNotifier? blacklist,
  }) async {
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
    final secondary = ProviderContainer(
      overrides: [
        audioPlayerProvider.overrideWith(() => notifier),
        databaseProvider.overrideWithValue(database),
        blacklistProvider.overrideWith(
          () => blacklist ?? _StubBlacklistNotifier(),
        ),
        playbackServerPortProvider.overrideWith((ref) async => 21999),
        audioPlayerPortProvider.overrideWithValue(_StubBackendPort()),
      ],
    );
    secondary.read(audioPlayerProvider);
    addTearDown(secondary.dispose);
    return secondary;
  }

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  /// Writes the persisted queue row the session restore reads back.
  Future<void> persistQueue(List<SpotubeTrackObject> tracks) async {
    await (database.update(database.audioPlayerStateTable)
          ..where((t) => t.id.equals(0)))
        .write(
      AudioPlayerStateTableCompanion(
        tracks: Value(tracks),
        currentIndex: const Value(0),
      ),
    );
  }

  Future<List<String>> persistedIds() async {
    final row =
        await database.select(database.audioPlayerStateTable).getSingle();
    return [for (final t in row.tracks) t.id];
  }

  group('load commitment', () {
    test('a normal load reports that it replaced the queue', () async {
      final player = _RecordingBackendNotifier();
      container = await makeContainer(player);

      final committed = await player.load([_testTrack('a')], autoPlay: true);

      expect(committed, isTrue);
      expect(player.state.tracks.map((t) => t.id), ['a']);
    });

    test('an empty load reports that it replaced nothing', () async {
      final player = _RecordingBackendNotifier();
      container = await makeContainer(player);

      expect(await player.load([]), isFalse);
      expect(player.backendCalls, isEmpty);
    });

    test('a start row the blacklist removed reports that it replaced nothing',
        () async {
      final player = _RecordingBackendNotifier();
      final blacklist = _StubBlacklistNotifier()..blockedIds.add('blocked');
      container = await makeContainer(player, blacklist: blacklist);

      final committed = await player.load(
        [_testTrack('a'), _testTrack('blocked')],
        startAt: _testTrack('blocked'),
        autoPlay: true,
      );

      // The tap was on a row that cannot play: the queue must be left alone
      // so the caller knows there is nothing to append a collection to.
      expect(committed, isFalse);
      expect(player.state.tracks, isEmpty);
      expect(player.backendCalls, isEmpty);
    });
  });

  group('generation', () {
    test('a stop cancels a load that is still resolving', () async {
      final player = _BlockingOpenNotifier()..block = true;
      container = await makeContainer(player);

      final load = player.load([_testTrack('a')], autoPlay: true);
      await pumpEventQueue();
      expect(player.backendCalls, contains('open:0:1'));

      // The user hits stop while the source resolves.
      final stop = player.stop();
      player.gate.complete();

      await load;
      await stop;

      // The stop owns the queue: the load must not bring its playlist back.
      expect(player.state.tracks, isEmpty);
      expect(await persistedIds(), isEmpty);
    });

    test('a user load wins over a session restore in flight', () async {
      final player = _RecordingBackendNotifier();
      container = await makeContainer(player);

      // The persisted queue holds a track the user is about to replace.
      await persistQueue([_testTrack('old')]);

      final restore = player.syncSavedState();
      await pumpEventQueue();

      final committed = await player.load([_testTrack('new')], autoPlay: true);
      await restore;

      // The restore must not overwrite the queue the user just loaded.
      expect(committed, isTrue);
      expect(player.state.tracks.map((t) => t.id), ['new']);
      expect(await persistedIds(), ['new']);
    });

    test('"play next" drops its tail when the queue is replaced mid-insert',
        () async {
      final player = _BlockingAppendNotifier();
      container = await makeContainer(player);

      await player.addTracks([_testTrack('x'), _testTrack('y')]);
      player.backendCalls.clear();

      // "Play next" inserts after the cursor; the first insert parks.
      player.blockId = 'n1';
      final insert =
          player.addTracksAtFirst([_testTrack('n1'), _testTrack('n2')]);
      await pumpEventQueue();
      expect(player.backendCalls, contains('awaiting:n1'));

      // A load replaces the queue while the insert is in flight.
      final loaded = player.load([_testTrack('z')], autoPlay: true);
      await pumpEventQueue();
      player.gate.complete();

      await insert;
      await loaded;

      // Neither inserted track may leak into the new queue.
      expect(player.state.tracks.map((t) => t.id), ['z']);
      expect(player.backendQueue.map((t) => t.id), ['z']);
      expect(await persistedIds(), ['z']);
    });

    test('a removal waits for a bulk append to settle', () async {
      final player = _BlockingAppendNotifier();
      container = await makeContainer(player);

      // The append publishes the tail into the state before the backend has
      // it, so a removal issued during the append would compute its index
      // against a queue the backend does not hold yet.
      player.blockId = 'a';
      final append = player.addTracks([_testTrack('a'), _testTrack('b')]);
      await pumpEventQueue();
      expect(player.backendCalls, contains('awaiting:a'));

      final removal = player.removeTrack('a');
      await pumpEventQueue();
      player.gate.complete();

      await append;
      await removal;

      // The removed track is gone from the backend too: the removal hit the
      // row it named, not a shifted neighbour.
      expect(player.state.tracks.map((t) => t.id), ['b']);
      expect(player.backendQueue.map((t) => t.id), ['b']);
      expect(await persistedIds(), ['b']);
    });
  });

  group('blacklist', () {
    test('a blacklisted row leaves the live queue', () async {
      final player = _RecordingBackendNotifier();
      final blacklist = _StubBlacklistNotifier();
      container = await makeContainer(player, blacklist: blacklist);

      await player.addTracks([_testTrack('a'), _testTrack('b')]);
      expect(player.state.tracks.map((t) => t.id), ['a', 'b']);

      blacklist.blockedIds.add('a');
      await player.removeBlacklistedTracks();

      expect(player.state.tracks.map((t) => t.id), ['b']);
      expect(player.backendQueue.map((t) => t.id), ['b']);
      expect(await persistedIds(), ['b']);
    });

    test('a restored queue does not bring a blacklisted row back', () async {
      final player = _RecordingBackendNotifier();
      final blacklist = _StubBlacklistNotifier()
        ..blockedIds.add('blocked')
        ..rows = [
          const BlacklistTableData(
            id: 0,
            elementId: 'blocked',
            elementType: BlacklistedType.track,
            name: 'blocked',
          ),
        ];
      container = await makeContainer(player, blacklist: blacklist);

      await persistQueue([_testTrack('blocked'), _testTrack('keep')]);

      await player.syncSavedState();

      expect(player.state.tracks.map((t) => t.id), ['keep']);
    });
  });
}
