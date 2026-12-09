// Car media-id codec for the Android Auto browse tree.
//
// Android passes back ONLY the media-id string, and Android Auto caches ids
// across app restarts; ids must be self-describing, unambiguous when track
// ids contain `:` / `/` / `%`, and round-trip exactly.

import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/services/audio_services/car_media_id.dart';

void main() {
  group('nodes', () {
    test('root ids match what audio_service sends', () {
      expect(kCarRootMediaId, 'root');
      expect(kCarRecentRootMediaId, 'recent');
    });

    test('node ids are namespaced and distinct', () {
      final ids = [
        CarMediaId.likedNode(),
        CarMediaId.playlistsNode(),
        CarMediaId.downloadsNode(),
        CarMediaId.recentNode(),
      ];
      expect(ids.toSet().length, ids.length);
      for (final id in ids) {
        expect(CarMediaId.isCarMediaId(id), isTrue);
      }
      // `spotube:playlists` must not be parsed as `spotube:playlist:…`.
      expect(CarMediaId.parse(kCarPlaylistsNodeId)!.kind,
          CarMediaKind.playlistsNode);
    });

    test('root / recent are not car-scheme ids', () {
      expect(CarMediaId.isCarMediaId(kCarRootMediaId), isFalse);
      expect(CarMediaId.isCarMediaId(kCarRecentRootMediaId), isFalse);
    });
  });

  group('playlist node', () {
    test('round trips ids containing separators', () {
      const playlistId = 'a:b/c% d';
      final id = CarMediaId.playlistNode(playlistId);
      final parsed = CarMediaId.parse(id)!;
      expect(parsed.kind, CarMediaKind.playlistNode);
      expect(parsed.trackId, playlistId);
      expect(
          parsed.collectionKey, CarMediaId.playlistCollectionKey(playlistId));
      expect(CarMediaId.playlistIdOfCollectionKey(parsed.collectionKey!),
          playlistId);
    });

    test('empty ids are rejected', () {
      expect(CarMediaId.playlistNode('').length, greaterThan(0));
      expect(CarMediaId.parse(CarMediaId.playlistNode('')), isNull);
    });
  });

  group('track ids', () {
    test('round trip', () {
      const collection = kCarLikedCollectionKey;
      const track = 'track-1';
      final id = CarMediaId.track(collection, track);
      final parsed = CarMediaId.parse(id)!;
      expect(parsed.kind, CarMediaKind.track);
      expect(parsed.collectionKey, collection);
      expect(parsed.trackId, track);
    });

    test('collection keys containing colons survive', () {
      // `playlist:<id>`, `search:<query>` are collection keys with a colon.
      final collectionKey = CarMediaId.playlistCollectionKey('a:b');
      final id = CarMediaId.track(collectionKey, 'x');
      final parsed = CarMediaId.parse(id)!;
      expect(parsed.collectionKey, collectionKey);
      expect(
          CarMediaId.playlistIdOfCollectionKey(parsed.collectionKey!), 'a:b');
    });

    test('track ids that are absolute local paths survive', () {
      const collection = kCarDownloadsCollectionKey;
      const track = '/home/user/music/a:b song.mp3';
      final id = CarMediaId.track(collection, track);
      final parsed = CarMediaId.parse(id)!;
      expect(parsed.collectionKey, collection);
      expect(parsed.trackId, track);
    });

    test('track ids containing colons and percent-encoding survive', () {
      const track = 'a:b%3Ac/d';
      final id = CarMediaId.track(kCarRecentCollectionKey, track);
      expect(CarMediaId.parse(id)!.trackId, track);
    });

    test('a `spotube:track:…` id is never mistaken for a container', () {
      final id = CarMediaId.track(kCarLikedCollectionKey, 'spotube:playlists');
      expect(CarMediaId.parse(id)!.kind, CarMediaKind.track);
    });

    test('malformed ids parse to null', () {
      expect(CarMediaId.parse(''), isNull);
      expect(CarMediaId.parse('spotube:track:'), isNull);
      expect(CarMediaId.parse('spotube:track:a'), isNull); // no separator
      expect(CarMediaId.parse('spotube:track::a'), isNull); // empty collection
      expect(CarMediaId.parse('spotube:track:a:'), isNull); // empty track
      expect(CarMediaId.parse('spotube:track:%E0%A4%A:x'), isNull); // bad %xx
      expect(CarMediaId.parse('spotube:nonsense'), isNull);
      expect(CarMediaId.parse('not-spotube:track:a:b'), isNull);
    });
  });

  group('collection keys', () {
    test('playlist keys', () {
      expect(CarMediaId.playlistCollectionKey('p1'), 'playlist:p1');
      expect(CarMediaId.playlistIdOfCollectionKey('playlist:p1'), 'p1');
      expect(
          CarMediaId.playlistIdOfCollectionKey(kCarLikedCollectionKey), isNull);
    });

    test('search keys are normalized', () {
      final key = CarMediaId.searchCollectionKey('  Bohemian Rhapsody ');
      expect(CarMediaId.queryOfCollectionKey(key), 'Bohemian Rhapsody');
      expect(CarMediaId.queryOfCollectionKey(kCarRecentCollectionKey), isNull);
    });
  });
}
