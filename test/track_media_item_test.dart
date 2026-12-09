// SpotubeTrackObject -> audio_service MediaItem mapping, incl. the art rules
// Android Auto depends on (its browse icons are read by another process, so
// only real http(s) URLs are safe for browse items).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/services/audio_services/track_media_item.dart';

SpotubeFullTrackObject track({
  String id = 't1',
  String name = 'Song',
  List<SpotubeImageObject> images = const [],
}) {
  return SpotubeFullTrackObject(
    id: id,
    name: name,
    externalUri: 'https://example.test/track/$id',
    artists: [
      SpotubeSimpleArtistObject(
        id: 'a1',
        name: 'Artist',
        externalUri: 'https://example.test/artist/a1',
      ),
    ],
    album: SpotubeSimpleAlbumObject(
      id: 'album-1',
      name: 'Album',
      externalUri: 'https://example.test/album/1',
      artists: const [],
      albumType: SpotubeAlbumType.album,
      images: images,
    ),
    durationMs: 180000,
    isrc: 'TEST0000001',
    explicit: false,
  );
}

void main() {
  test('maps title, artist, album, duration, id', () {
    final item = trackToMediaItem(track(name: 'Hey'));
    expect(item.id, 't1');
    expect(item.title, 'Hey');
    expect(item.artist, 'Artist');
    expect(item.album, 'Album');
    expect(item.duration, const Duration(milliseconds: 180000));
    expect(item.playable, isTrue);
  });

  test('id can be overridden and playable set', () {
    final item = trackToMediaItem(
      track(),
      id: 'spotube:track:liked:t1',
      playable: false,
    );
    expect(item.id, 'spotube:track:liked:t1');
    expect(item.playable, isFalse);
  });

  test('https art is kept, placeholder asset is dropped', () {
    final https = trackToMediaItem(track(images: [
      SpotubeImageObject(
          url: 'https://cdn.test/art.jpg', width: 300, height: 300),
    ]));
    expect(https.artUri, Uri.parse('https://cdn.test/art.jpg'));

    final placeholder = trackToMediaItem(track());
    expect(placeholder.artUri, isNull,
        reason: 'bundled asset path is not a real URI');

    // The synthetic asset placeholder used elsewhere must not leak through.
    final asset = trackToMediaItem(track(images: [
      SpotubeImageObject(
          url: 'assets/images/album-placeholder.png', width: 300, height: 300),
    ]));
    expect(asset.artUri, isNull);
  });

  test('allowLocalFile=false drops local art for car browse', () async {
    final dir = await Directory.systemTemp.createTemp('car_art');
    final file = File('${dir.path}/cover.png')..writeAsBytesSync([1, 2, 3]);
    try {
      final local = track(images: [
        SpotubeImageObject(url: file.path, width: 300, height: 300),
      ]);
      expect(trackToMediaItem(local).artUri, Uri.file(file.path));
      expect(
        trackToMediaItem(local, allowLocalFile: false).artUri,
        isNull,
        reason: 'a car cannot read app-private files',
      );
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('missing local art file is dropped', () {
    final item = trackToMediaItem(track(images: [
      SpotubeImageObject(
          url: '/definitely/not/there.png', width: 300, height: 300),
    ]));
    expect(item.artUri, isNull);
  });
}
