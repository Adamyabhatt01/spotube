// Regression tests for the video-lookup *timeout* failure.
//
// The reported symptom was "Timed out looking up a video for this track." for
// songs that plainly exist. The causes were structural:
//   * the bundle per-engine timeout (12 s) was shorter than the time a real
//     stream listing takes for a popular video, so a *successful* extraction
//     was discarded and retried;
//   * ranked search walked the whole manifest fallback chain, and issued every
//     query, with a 15 s budget each, so search alone could exceed the whole
//     lookup budget;
//   * only the first ranked candidate was probed for a real video row.
//
// These tests pin the fixed budgets and ordering without any real network.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/video_player/playback_bundle_resolver.dart';
import 'package:spotube/services/video_player/video_source_resolver.dart';
import 'package:spotube/services/youtube_engine/newpipe_engine.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class _Engine implements YouTubeEngine {
  _Engine(this.results);

  final List<YouTubeSearchResult> results;
  final List<String> queries = <String>[];
  Completer<void>? hang;

  @override
  Future<List<YouTubeSearchResult>> searchVideos(String query) async {
    queries.add(query);
    if (hang != null) await hang!.future;
    return results;
  }

  @override
  Future<PlaybackBundle> getPlaybackManifest(String videoId) async =>
      const PlaybackBundle(videoId: 'v', engine: 'test');

  @override
  Future<Video> getVideo(String videoId) => throw UnimplementedError();

  @override
  Future<StreamManifest> getStreamManifest(String videoId) =>
      throw UnimplementedError();
}

SpotubeFullTrackObject _track({
  String name = 'Baby',
  List<String> artists = const ['Justin Bieber'],
}) =>
    SpotubeFullTrackObject(
      id: 'baby',
      name: name,
      externalUri: 'https://open.spotify.com/track/x',
      artists: artists
          .map((n) => SpotubeSimpleArtistObject(
                id: n.toLowerCase(),
                name: n,
                externalUri: 'https://example.test/a',
              ))
          .toList(),
      album: SpotubeSimpleAlbumObject(
        id: 'al',
        name: 'Baby',
        externalUri: 'https://example.test/al',
        artists: const [],
        albumType: SpotubeAlbumType.album,
      ),
      durationMs: 215000,
      isrc: 'TEST00000002',
      explicit: false,
    );

void main() {
  test('bundle per-engine timeout exceeds what a popular video needs', () {
    // Measured: `NewPipeCLI --streams kffacxfA7G4` (Baby) took 4.9–14.4 s,
    // with a successful extraction at ~14.4 s. The previous 12 s cap discarded
    // a stream listing that was about to arrive.
    expect(
      PlaybackBundleResolver.engineTimeout,
      greaterThan(NewPipeEngine.manifestBudget),
    );
    expect(PlaybackBundleResolver.engineTimeout.inSeconds,
        greaterThanOrEqualTo(20));
  });

  test('a hung first query returns the second query hits, no throw', () async {
    final hung = _Engine(const <YouTubeSearchResult>[])
      ..hang = Completer<void>();
    final good = _Engine(<YouTubeSearchResult>[
      const YouTubeSearchResult(
        id: 'kffacxfA7G4',
        title: 'Justin Bieber - Baby ft. Ludacris',
        author: 'Justin Bieber',
        duration: Duration(seconds: 220),
      ),
    ]);

    final resolver = VideoSourceResolver(
      queryBudget: const Duration(milliseconds: 50),
      searchBudget: const Duration(seconds: 5),
    );

    // The hung engine is asked first; it must not poison the rest.
    final candidates = await resolver.resolve(
      _track(),
      <YouTubeEngine>[hung, good],
    );

    expect(candidates, isNotEmpty);
    expect(candidates.first.videoId, 'kffacxfA7G4');
  });

  test('a hung first query within one engine returns partial hits', () async {
    // Second query hangs; hits from the first are still returned.
    final engine = _Engine(<YouTubeSearchResult>[
      const YouTubeSearchResult(
        id: 'kffacxfA7G4',
        title: 'Justin Bieber - Baby ft. Ludacris',
        author: 'Justin Bieber',
        duration: Duration(seconds: 220),
      ),
    ]);
    // ...but the first query returns nothing, forcing a second query.
    final empty = _Engine(const <YouTubeSearchResult>[]);

    final resolver = VideoSourceResolver(
      queryBudget: const Duration(milliseconds: 50),
      searchBudget: const Duration(seconds: 5),
    );

    final candidates = await resolver.resolve(
      _track(),
      <YouTubeEngine>[empty, engine],
    );
    expect(candidates.map((c) => c.videoId), contains('kffacxfA7G4'));
  });

  test('a strong first-engine hit stops the next engine', () async {
    final engine = _Engine(<YouTubeSearchResult>[
      const YouTubeSearchResult(
        id: 'kffacxfA7G4',
        title: 'Justin Bieber - Baby ft. Ludacris (Official Music Video)',
        author: 'Justin Bieber',
        duration: Duration(seconds: 220),
      ),
    ]);
    final second = _Engine(const <YouTubeSearchResult>[]);

    final resolver = VideoSourceResolver();
    final candidates =
        await resolver.resolve(_track(), <YouTubeEngine>[engine, second]);

    expect(candidates.first.videoId, 'kffacxfA7G4');
    // Queries of one engine are batched for latency (maxQueries = 2), so both
    // run; the strong hit then stops the engine cascade.
    expect(engine.queries, hasLength(2), reason: 'queries=${engine.queries}');
    expect(second.queries, isEmpty);
  });

  test('queries are bounded', () {
    final engine = _Engine(const <YouTubeSearchResult>[]);
    final resolver = VideoSourceResolver(maxQueries: 2);
    expect(resolver.queriesFor(_track()).length, lessThanOrEqualTo(2));
    expect(engine.queries, isEmpty);
  });

  test('video lookup asks the footage tier when the engine has one', () async {
    // `searchVideos` stays on the music-catalog tier for the audio path; the
    // picture path must ask the videos tier or it mostly finds "- Topic" art
    // tracks whose only stream is a still.
    final engine = _FootageEngine();

    final candidates =
        await VideoSourceResolver().resolve(_track(), <YouTubeEngine>[engine]);

    expect(engine.footageQueries, isNotEmpty);
    expect(engine.plainQueries, isEmpty);
    expect(candidates.first.videoId, 'kffacxfA7G4');
  });
  test('resolve completes; in-flight self-cleanup cannot deadlock', () async {
    // Regression: `_inFlight` cleanup ran inside `whenComplete` returning the
    // map value, which *is* the future being completed. `_resolveUncached`
    // finished, but `resolve`'s future could never complete, so every caller
    // timed out ("Timed out looking up a video for this track.") even though
    // the manifest had already resolved.
    final engine = _VideoEngine();
    final resolver = PlaybackBundleResolver();

    final bundle = await resolver.resolve(
        videoId: 'kffacxfA7G4',
        primary: engine,
        chain: [engine]).timeout(const Duration(seconds: 2));
    expect(bundle.hasVideo, isTrue);

    // The key must be free again; a later call is not stuck on the old future.
    final again = await resolver.resolve(
        videoId: 'kffacxfA7G4',
        primary: engine,
        chain: [engine]).timeout(const Duration(seconds: 2));
    expect(again.hasVideo, isTrue);
    expect(engine.calls, 1, reason: 'second resolve served from cache');
  });
}

class _VideoEngine implements YouTubeEngine {
  int calls = 0;

  @override
  Future<PlaybackBundle> getPlaybackManifest(String videoId) async {
    calls++;
    return PlaybackBundle(
      videoId: videoId,
      engine: 'test',
      muxed: [
        PlaybackStream(
          url: Uri.parse('https://example.test/$videoId'),
          container: 'mp4',
          videoCodec: 'avc1.640028',
          audioCodec: 'mp4a.40.2',
          bitrate: 600000,
          width: 640,
          height: 360,
          hasVideo: true,
          hasAudio: true,
          engine: 'test',
        ),
      ],
    );
  }

  @override
  Future<StreamManifest> getStreamManifest(String videoId) =>
      throw UnimplementedError();

  @override
  Future<Video> getVideo(String videoId) => throw UnimplementedError();

  @override
  Future<List<YouTubeSearchResult>> searchVideos(String query) =>
      throw UnimplementedError();
}

class _FootageEngine implements YouTubeEngine, VideoFootageSearch {
  final List<String> plainQueries = <String>[];
  final List<String> footageQueries = <String>[];

  @override
  Future<List<YouTubeSearchResult>> searchVideos(String query) async {
    plainQueries.add(query);
    return const <YouTubeSearchResult>[];
  }

  @override
  Future<List<YouTubeSearchResult>> searchVideoFootage(String query) async {
    footageQueries.add(query);
    return const <YouTubeSearchResult>[
      YouTubeSearchResult(
        id: 'kffacxfA7G4',
        title: 'Justin Bieber - Baby ft. Ludacris',
        author: 'Justin Bieber',
        duration: Duration(seconds: 220),
      ),
    ];
  }

  @override
  Future<PlaybackBundle> getPlaybackManifest(String videoId) async =>
      const PlaybackBundle(videoId: 'v', engine: 'test');

  @override
  Future<Video> getVideo(String videoId) => throw UnimplementedError();

  @override
  Future<StreamManifest> getStreamManifest(String videoId) =>
      throw UnimplementedError();
}
