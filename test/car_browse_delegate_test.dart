// Android Auto browse delegate: the tree shape, stable media ids, empty
// folders on failure, and what plays. Everything is read through a
// `ProviderContainer`, no widgets.
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/car_browse/car_browse_delegate.dart';
import 'package:spotube/provider/database/database.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';
import 'package:spotube/services/audio_services/car_media_id.dart';
import 'package:spotube/services/downloads/download_store.dart';
import 'package:spotube/services/logger/logger.dart';

import 'support/common_fakes.dart';

SpotubeFullTrackObject _track(String id) {
  return SpotubeFullTrackObject(
    id: id,
    name: 'Track $id',
    externalUri: 'https://example.test/track/$id',
    artists: [
      SpotubeSimpleArtistObject(
        id: 'artist-1',
        name: 'Test Artist',
        externalUri: 'https://example.test/artist/1',
      ),
    ],
    album: SpotubeSimpleAlbumObject(
      id: 'album-1',
      name: 'Test Album',
      externalUri: 'https://example.test/album/1',
      artists: const [],
      albumType: SpotubeAlbumType.album,
    ),
    durationMs: 180000,
    isrc: 'TEST000000$id',
    explicit: false,
  );
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUpAll(() {
    AppLogger.initialize(false);
  });

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      metadataPluginsProvider.overrideWith(() => EmptyMetadataPluginNotifier()),
      userPreferencesProvider.overrideWith(
        () => StubPrefsNotifier(PreferencesTable.defaults()),
      ),
    ]);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('root is four localized browsable containers', () async {
    final impl =
        container.read(carBrowseDelegateProvider) as CarBrowseDelegateImpl;
    final children = await impl.getChildren(kCarRootMediaId);
    expect(children.length, 4);
    expect(children.map((c) => c.id), [
      CarMediaId.likedNode(),
      CarMediaId.playlistsNode(),
      CarMediaId.downloadsNode(),
      CarMediaId.recentNode(),
    ]);
    expect(children.every((c) => c.playable == false), isTrue);
    expect(children.every((c) => c.title.isNotEmpty), isTrue);
  });

  test('unknown parent returns an empty folder, never an error', () async {
    final impl =
        container.read(carBrowseDelegateProvider) as CarBrowseDelegateImpl;
    expect(await impl.getChildren('spotube:nonsense'), isEmpty);
    expect(await impl.getChildren('nope'), isEmpty);
    // A track is a leaf.
    expect(
      await impl.getChildren(CarMediaId.track(kCarLikedCollectionKey, 'x')),
      isEmpty,
    );
  });

  test('downloads node lists completed downloads as playable items', () async {
    await writeDownloadStatus(
      db,
      DownloadRecord(
        trackId: 'd1',
        filePath: '/tmp/d1.weba',
        baseName: 'd1',
        status: DownloadPersistedStatus.completed,
        trackData: jsonEncode(_track('d1').toJson()),
      ),
    );
    await writeDownloadStatus(
      db,
      DownloadRecord(
        trackId: 'd2',
        filePath: '/tmp/d2.weba',
        baseName: 'd2',
        status: DownloadPersistedStatus.failed,
        trackData: jsonEncode(_track('d2').toJson()),
      ),
    );

    final impl =
        container.read(carBrowseDelegateProvider) as CarBrowseDelegateImpl;
    final children = await impl.getChildren(kCarDownloadsNodeId);
    expect(children.length, 1);
    expect(children.single.title, 'Track d1');
    expect(children.single.playable, isTrue);
    expect(
        children.single.id, CarMediaId.track(kCarDownloadsCollectionKey, 'd1'));
  });

  test('recent root and node list recently played tracks, deduped', () async {
    for (final id in ['a', 'b', 'a']) {
      await db.into(db.historyTable).insert(
            HistoryTableCompanion.insert(
              type: HistoryEntryType.track,
              itemId: id,
              data: _track(id).toJson(),
            ),
          );
    }

    final impl =
        container.read(carBrowseDelegateProvider) as CarBrowseDelegateImpl;
    final viaRoot = await impl.getChildren(kCarRecentRootMediaId);
    expect(viaRoot.map((c) => c.title).toSet(), {'Track a', 'Track b'});
    expect(viaRoot.every((c) => c.playable == true), isTrue);

    final viaNode = await impl.getChildren(kCarRecentNodeId);
    expect(viaNode.map((c) => c.id).toSet(), viaRoot.map((c) => c.id).toSet());
  });

  test('non-playable ids passed to playFromMediaId no-op', () async {
    final impl =
        container.read(carBrowseDelegateProvider) as CarBrowseDelegateImpl;
    // Must not throw; nothing playable is requested.
    await impl.playFromMediaId(kCarPlaylistsNodeId);
    await impl.playFromMediaId('spotube:nonsense');
  });
}
