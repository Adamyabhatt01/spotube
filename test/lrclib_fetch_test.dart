// LRCLib fetch behaviour (lib/services/lyrics/lrclib_provider.dart) against
// a fake HTTP adapter: a plain-only /api/get answer must trigger /api/search
// (another release may carry timestamps), a synced search result replaces
// it, and a plain search result never does.

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/services/lyrics/lrclib_provider.dart';
import 'package:spotube/services/lyrics/lyrics_provider.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ({int status, Object? data}) Function(Uri uri) handler;
  final List<String> paths = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.path);
    final result = handler(options.uri);
    return ResponseBody.fromString(
      jsonEncode(result.data),
      result.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

SpotubeFullTrackObject _track() {
  return SpotubeFullTrackObject(
    id: 't1',
    name: 'Test Song',
    externalUri: 'http://example.test/t1',
    artists: [
      SpotubeSimpleArtistObject(
        id: 'a1',
        name: 'Artist',
        externalUri: 'http://example.test/a1',
      ),
    ],
    album: SpotubeSimpleAlbumObject(
      id: 'al1',
      name: 'Album',
      externalUri: 'http://example.test/al1',
      artists: const [],
      albumType: SpotubeAlbumType.album,
    ),
    durationMs: 180000,
    isrc: 'ISRC',
    explicit: false,
  );
}

const _exactPlain = {
  'trackName': 'Test Song',
  'artistName': 'Artist',
  'albumName': 'Album',
  'duration': 180,
  'syncedLyrics': '',
  'plainLyrics': 'exact words\nsecond line',
};

Map<String, dynamic> _searchEntry(
    {required String? synced, String plain = 'words'}) {
  return {
    'trackName': 'Test Song',
    'artistName': 'Artist',
    'albumName': 'Album',
    'duration': 180,
    'syncedLyrics': synced,
    'plainLyrics': plain,
  };
}

void main() {
  setUp(() => debugOverrideLyricsUserAgent(() async => 'test-agent'));
  tearDown(() => debugOverrideLyricsUserAgent(null));

  LRCLibLyricsProvider providerWith(
    _FakeAdapter adapter,
  ) {
    final dio = Dio()..httpClientAdapter = adapter;
    return LRCLibLyricsProvider(dio);
  }

  test('a plain-only exact match searches, and a synced result wins', () async {
    final adapter = _FakeAdapter(
      (uri) => uri.path.endsWith('/api/get')
          ? (status: 200, data: _exactPlain)
          : (
              status: 200,
              data: [
                _searchEntry(synced: '[00:01.00] timed words\n[00:05.00] next'),
              ],
            ),
    );

    final result = await providerWith(adapter).fetchLyrics(_track());

    expect(adapter.paths, ['/api/get', '/api/search']);
    expect(result.isSynced, isTrue);
    expect(result.lyrics.first.text, 'timed words');
    expect(result.lyrics.first.time, const Duration(seconds: 1));
  });

  test('a plain search result never replaces a plain exact match', () async {
    final adapter = _FakeAdapter(
      (uri) => uri.path.endsWith('/api/get')
          ? (status: 200, data: _exactPlain)
          : (
              status: 200,
              data: [_searchEntry(synced: null, plain: 'other words')],
            ),
    );

    final result = await providerWith(adapter).fetchLyrics(_track());

    expect(adapter.paths, ['/api/get', '/api/search']);
    expect(result.isSynced, isFalse);
    expect(result.lyrics.first.text, 'exact words');
  });

  test('a synced exact match skips the search entirely', () async {
    final adapter = _FakeAdapter(
      (uri) => (
        status: 200,
        data: {..._exactPlain, 'syncedLyrics': '[00:02.00] exact timed'},
      ),
    );

    final result = await providerWith(adapter).fetchLyrics(_track());

    expect(adapter.paths, ['/api/get']);
    expect(result.lyrics.first.text, 'exact timed');
  });

  test('an exact miss still falls back to search', () async {
    final adapter = _FakeAdapter(
      (uri) => uri.path.endsWith('/api/get')
          ? (status: 404, data: const <String, dynamic>{})
          : (
              status: 200,
              data: [_searchEntry(synced: '[00:03.00] found timed')],
            ),
    );

    final result = await providerWith(adapter).fetchLyrics(_track());

    expect(result.lyrics.first.text, 'found timed');
    expect(result.lyrics.first.time, const Duration(seconds: 3));
  });
}
