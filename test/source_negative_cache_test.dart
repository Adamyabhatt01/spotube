// The negative source-match cache: "this track has no source".
//
// Regression this guards: a cached miss used to be a plain row whose payload
// could not be parsed, and any such row was read as "not found" — for any
// engine, for six hours, and across app restarts (the row lives in the
// database). The effect the user saw: playback failed instantly, without a
// single network request, and switching the YouTube engine did not help,
// because the cached answer was not tied to the engine that produced it.
//
// Covered:
// - a miss is remembered, and the next attempt does not search again;
// - a miss recorded by one engine order does not suppress another one;
// - a row that cannot be read (a legacy tombstone, garbage) is re-searched
//   instead of locking the track out.

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/services/metadata/endpoints/audio_source.dart';
import 'package:spotube/services/metadata/metadata.dart';
import 'package:spotube/services/sourced_track/exceptions.dart';
import 'package:spotube/services/sourced_track/manifest_cache.dart';
import 'package:spotube/services/sourced_track/source_dependencies.dart';
import 'package:spotube/services/sourced_track/sourced_track.dart';
import 'package:dio/dio.dart';

class _StubAudioSource implements MetadataPluginAudioSourceEndpoint {
  int matchesCalls = 0;

  @override
  Future<List<SpotubeAudioSourceMatchObject>> matches(
    SpotubeFullTrackObject track,
  ) async {
    matchesCalls++;
    return const [];
  }

  @override
  Future<List<SpotubeAudioSourceStreamObject>> streams(
    SpotubeAudioSourceMatchObject match,
  ) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _StubPlugin implements MetadataPlugin {
  _StubPlugin(this.audioSource);

  @override
  final MetadataPluginAudioSourceEndpoint audioSource;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

/// Every candidate gets the one fake plugin, so no Hetu VM is ever built.
class _StubPluginCache implements MetadataPluginCache {
  _StubPluginCache(this.plugin);

  final MetadataPlugin plugin;

  @override
  Future<MetadataPlugin> getOrCreate(
    String key,
    Future<MetadataPlugin> Function() factory,
  ) async =>
      plugin;
}

class _StubPresets implements AudioSourcePresetSelection {
  @override
  List<SpotubeAudioSourceContainerPreset> get presets => const [];

  @override
  int get selectedStreamingContainerIndex => 0;

  @override
  int get selectedStreamingQualityIndex => 0;
}

/// A [SourceDependencies] whose only moving parts are the engine and the
/// database; the plugin always answers "no match".
class _FakeDeps implements SourceDependencies {
  _FakeDeps({
    required AppDatabase db,
    required this.engine,
  }) : database = db {
    plugin = _StubPlugin(audioSource);
  }

  @override
  final AppDatabase database;
  late final MetadataPlugin plugin;
  YoutubeClientEngine engine;

  final audioSource = _StubAudioSource();

  @override
  Future<SourcePluginSnapshot> pluginSnapshot() async => SourcePluginSnapshot(
        plugins: [_config],
        defaultAudioSourcePluginConfig: _config,
      );

  PluginConfiguration get _config => PluginConfiguration(
        name: 'YouTube Audio',
        description: 'test',
        version: '1.0.0',
        author: 'test',
        entryPoint: 'plugin.out',
        pluginApiVersion: '2.0.0',
        abilities: [PluginAbilities.audioSource],
      );

  @override
  Future<MetadataPlugin?> defaultAudioSourcePlugin() async => plugin;

  @override
  Future<Uint8List> pluginByteCode(PluginConfiguration config) async =>
      Uint8List(0);

  @override
  MetadataPluginCache get pluginCache => _StubPluginCache(plugin);

  @override
  ManifestCache get manifestCache => ManifestCache();

  @override
  List<String> get sourcePriority => const [];

  @override
  YoutubeClientEngine get youtubeClientEngine => engine;

  @override
  Dio get dio => Dio();

  @override
  AudioSourcePresetSelection get presets => _StubPresets();
}

SpotubeFullTrackObject _track() {
  return SpotubeFullTrackObject(
    id: 't1',
    name: 'Wassup',
    externalUri: 'https://open.spotify.com/track/t1',
    artists: [
      SpotubeSimpleArtistObject(id: 'a1', name: 'Flawed', externalUri: ''),
    ],
    album: SpotubeSimpleAlbumObject(
      id: 'al1',
      name: 'Singles',
      externalUri: '',
      artists: const [],
      albumType: SpotubeAlbumType.album,
    ),
    durationMs: 274000,
    isrc: '',
    explicit: false,
  );
}

void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
  });

  Future<List<String>> missRows() async {
    final rows = await database.select(database.sourceMatchTable).get();
    return [for (final row in rows) row.sourceInfo];
  }

  test('a miss is remembered and the next attempt does not search', () async {
    final deps = _FakeDeps(
      db: database,
      engine: YoutubeClientEngine.newPipe,
    );

    await expectLater(
      SourcedTrack.fetchFromTrack(query: _track(), deps: deps),
      throwsA(isA<TrackNotFoundError>()),
    );
    final searched = deps.audioSource.matchesCalls;
    expect(searched, greaterThan(0), reason: 'the first attempt searches');

    // The row is a tombstone, and it names the engine order that produced it.
    final rows = await missRows();
    expect(rows, hasLength(1));
    expect(rows.single, contains('spotubeSourceMiss'));

    // Second attempt: the cached miss answers without another search.
    await expectLater(
      SourcedTrack.fetchFromTrack(query: _track(), deps: deps),
      throwsA(isA<TrackNotFoundError>()),
    );
    expect(
      deps.audioSource.matchesCalls,
      searched,
      reason: 'the cached miss stands',
    );
  });

  test('a miss recorded by another engine order does not suppress this one',
      () async {
    final deps = _FakeDeps(
      db: database,
      engine: YoutubeClientEngine.newPipe,
    );

    await expectLater(
      SourcedTrack.fetchFromTrack(query: _track(), deps: deps),
      throwsA(isA<TrackNotFoundError>()),
    );
    final searched = deps.audioSource.matchesCalls;
    expect(searched, greaterThan(0));

    // The user picks another engine: the cached answer describes the old
    // engine order, so the new one must search.
    deps.engine = YoutubeClientEngine.youtubeExplode;

    await expectLater(
      SourcedTrack.fetchFromTrack(query: _track(), deps: deps),
      throwsA(isA<TrackNotFoundError>()),
    );
    expect(
      deps.audioSource.matchesCalls,
      greaterThan(searched),
      reason: 'the new engine order must search again',
    );
  });

  test('a legacy tombstone row is re-searched, not read as a miss', () async {
    // The old format: an empty JSON object. It used to be read as "not
    // found" for any engine, which locked the track out of playback.
    await database.into(database.sourceMatchTable).insert(
          SourceMatchTableCompanion.insert(
            trackId: 't1',
            sourceInfo: const Value('{}'),
            sourceType: 'youtube-audio',
          ),
        );

    final deps = _FakeDeps(
      db: database,
      engine: YoutubeClientEngine.newPipe,
    );

    await expectLater(
      SourcedTrack.fetchFromTrack(query: _track(), deps: deps),
      throwsA(isA<TrackNotFoundError>()),
    );
    expect(
      deps.audioSource.matchesCalls,
      greaterThan(0),
      reason: 'the row must re-search',
    );
  });

  test('an unreadable row is re-searched, not read as a miss', () async {
    await database.into(database.sourceMatchTable).insert(
          SourceMatchTableCompanion.insert(
            trackId: 't1',
            sourceInfo: const Value('not json at all'),
            sourceType: 'youtube-audio',
          ),
        );

    final deps = _FakeDeps(
      db: database,
      engine: YoutubeClientEngine.newPipe,
    );

    await expectLater(
      SourcedTrack.fetchFromTrack(query: _track(), deps: deps),
      throwsA(isA<TrackNotFoundError>()),
    );
    expect(
      deps.audioSource.matchesCalls,
      greaterThan(0),
      reason: 'the row must re-search',
    );
  });
}
