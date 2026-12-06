// Regression tests for the video session state machine.
//
// Two failures used to strand the UI on "Loading video…" with no fetch and no
// terminal state:
//   * a `track-<id>` key that the surface knows but the session had never been
//     primed with (`watchTrack` was never called);
//   * recovery being swallowed by the `_prefetchInflight` / `_mountInFlight`
//     guards, so the retry was silently dropped.
//
// These tests assert the session always reaches a terminal state.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart' show PlaylistMode;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/provider/server/server.dart';
import 'package:spotube/provider/video_player/video_session.dart';
import 'package:spotube/provider/video_player/video_session_state.dart';
import 'package:spotube/provider/video_player/video_source_provider.dart';
import 'package:spotube/provider/video_player/video_quality_provider.dart';
import 'package:spotube/provider/youtube_engine/youtube_engine.dart';
import 'package:spotube/services/audio_player/audio_player_port.dart';
import 'package:spotube/services/kv_store/kv_store.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/video_player/playback_bundle_resolver.dart';
import 'package:spotube/services/video_player/video_source_resolver.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';

class _MusicPort implements AudioPlayerPort {
  final playing = StreamController<bool>.broadcast();
  Duration currentPosition = Duration.zero;
  double currentVolume = 0.7;
  bool isPlayingNow = false;

  @override
  Stream<bool> get playingStream => playing.stream;
  @override
  Duration get position => currentPosition;
  @override
  Duration get duration => const Duration(minutes: 3);
  @override
  double get volume => currentVolume;
  @override
  bool get isPlaying => isPlayingNow;

  @override
  Future<void> seek(Duration position) async {
    currentPosition = position;
  }

  @override
  Future<void> setVolume(double volume) async {
    currentVolume = volume;
  }

  @override
  Future<void> pause() async {
    isPlayingNow = false;
    playing.add(false);
  }

  @override
  Future<void> resume() async {
    isPlayingNow = true;
    playing.add(true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _VideoTransport implements VideoTransport {
  bool failOpen = false;
  int openCalls = 0;
  final openedUrls = <Uri>[];
  final openedAudioUrls = <Uri>[];
  final openedStartAts = <Duration?>[];
  final seekCalls = <Duration>[];
  bool started = false;
  bool playingNow = false;
  double currentVolume = 1;
  Duration currentPosition = Duration.zero;

  @override
  Future<void> releaseIdlePlayer() async {
    started = false;
    playingNow = false;
  }

  @override
  bool get isStarted => started;
  @override
  bool get isPlaying => playingNow;
  @override
  Duration get position => currentPosition;
  @override
  Duration get duration => const Duration(minutes: 3);
  @override
  double get volume => currentVolume;
  @override
  List<Uri> get playlistUris => const <Uri>[];
  @override
  List<Map<String, dynamic>?> get playlistExtras =>
      const <Map<String, dynamic>?>[];
  @override
  int get playlistIndex => 0;

  @override
  VideoController get controller => throw UnimplementedError();

  @override
  Uri proxied({
    required Uri origin,
    required int port,
    String? userAgent,
  }) =>
      origin;

  @override
  Future<bool> open({
    required Uri videoUrl,
    Uri? audioUrl,
    Duration? startAt,
  }) async {
    openCalls++;
    openedStartAts.add(startAt);
    if (failOpen) throw StateError('media could not be opened');
    started = true;
    openedUrls.add(videoUrl);
    if (audioUrl != null) openedAudioUrls.add(audioUrl);
    return audioUrl != null;
  }

  @override
  Future<void> play() async {
    playingNow = true;
  }

  @override
  Future<void> pause() async {
    playingNow = false;
  }

  @override
  Future<void> stop() async {
    playingNow = false;
    started = false;
  }

  @override
  Future<void> seek(Duration position) async {
    seekCalls.add(position);
    currentPosition = position;
  }

  @override
  Future<void> logDiagnostics(String phase) async {}
  @override
  Future<void> ensureVideoTrack() async {}

  @override
  Future<void> setVolume(double volume) async {
    currentVolume = volume;
  }

  @override
  Future<void> setAudioFromPicture(bool enabled) async {}

  @override
  Stream<bool> get playingStream => const Stream<bool>.empty();
  @override
  Stream<bool> get bufferingStream => const Stream<bool>.empty();
  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();
  @override
  Stream<Duration> get durationStream => const Stream<Duration>.empty();
  @override
  Stream<bool> get completedStream => const Stream<bool>.empty();
  @override
  Stream<double> get volumeStream => const Stream<double>.empty();
  @override
  Stream<String> get errorStream => const Stream<String>.empty();
  @override
  Stream<int?> get videoHeightStream => const Stream<int?>.empty();
  @override
  Future<Uint8List?> screenshot() async => null;
}

class _Engine implements YouTubeEngine {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _BundleResolver extends PlaybackBundleResolver {
  _BundleResolver(this.bundle);

  PlaybackBundle bundle;
  bool fail = false;
  Completer<void>? blockFirst;
  int _calls = 0;

  /// Video ids that answer with a no-video bundle.
  final noVideoFor = <String>{};

  /// Build a real per-id bundle instead of returning [bundle] verbatim.
  bool perVideoId = false;

  @override
  Future<PlaybackBundle> resolve({
    required String videoId,
    required YouTubeEngine primary,
    List<YouTubeEngine>? chain,
    bool requireVideo = true,
    bool sameSource = false,
    bool forceRefresh = false,
  }) async {
    _calls++;
    if (_calls == 1) {
      await blockFirst?.future;
    }
    if (fail) throw StateError('every backend failed');
    if (noVideoFor.contains(videoId)) {
      return PlaybackBundle(videoId: videoId, engine: 'test-engine');
    }
    if (perVideoId) return _bundleFor(videoId);
    return bundle;
  }

  @override
  Future<PlaybackBundle> resolveFirstUsable({
    required String videoId,
    required YouTubeEngine primary,
    List<YouTubeEngine>? chain,
    bool sameSource = false,
    Duration hedgeDelay = const Duration(milliseconds: 250),
  }) =>
      resolve(
        videoId: videoId,
        primary: primary,
        chain: chain,
        sameSource: sameSource,
      );
}

class _SourceResolver extends VideoSourceResolver {
  List<VideoCandidate> candidates = const <VideoCandidate>[];
  int calls = 0;

  @override
  Future<List<VideoCandidate>> resolve(
    SpotubeTrackObject track,
    List<YouTubeEngine> engines, {
    bool useCache = true,
    String? sourceVideoId,
  }) async {
    calls++;
    return candidates;
  }
}

class _QueueNotifier extends AudioPlayerNotifier {
  _QueueNotifier(this.initialState);

  final AudioPlayerState initialState;

  @override
  AudioPlayerState build() => initialState;
}

PlaybackBundle _bundleFor(String videoId) => PlaybackBundle(
      videoId: videoId,
      engine: 'test-engine',
      videoOnly: <PlaybackStream>[
        PlaybackStream(
          url: Uri.parse('https://example.test/video/$videoId/137.mp4'),
          container: 'mp4',
          hasVideo: true,
          hasAudio: false,
          engine: 'test-engine',
          videoCodec: 'avc1.640028',
          bitrate: 3000000,
          width: 1920,
          height: 1080,
          itag: 137,
        ),
      ],
    );

PlaybackBundle _bundleWithHeights(String videoId, List<int> heights) =>
    PlaybackBundle(
      videoId: videoId,
      engine: 'test-engine',
      videoOnly: <PlaybackStream>[
        for (final height in heights)
          PlaybackStream(
            url: Uri.parse(
              'https://example.test/video/$videoId/$height.mp4',
            ),
            container: 'mp4',
            hasVideo: true,
            hasAudio: false,
            engine: 'test-engine',
            videoCodec: 'avc1.640028',
            bitrate: height * 1000,
            width: (height * 16) ~/ 9,
            height: height,
            itag: height,
          ),
      ],
      audioOnly: <PlaybackStream>[
        PlaybackStream(
          url: Uri.parse('https://example.test/audio/$videoId.m4a'),
          container: 'm4a',
          hasVideo: false,
          hasAudio: true,
          engine: 'test-engine',
          audioCodec: 'mp4a.40.2',
          bitrate: 128000,
        ),
      ],
    );

VideoCandidate _candidate(String videoId) => VideoCandidate(
      videoId: videoId,
      title: 'Pyari Amaanat (Official Music Video)',
      author: 'Arpit Bala',
      duration: const Duration(seconds: 189),
      matchKind: VideoMatchKind.officialMusicVideo,
      score: 100,
      engine: 'test-engine',
    );

SpotubeFullTrackObject _track(String id) => SpotubeFullTrackObject(
      id: id,
      name: 'Pyari Amaanat',
      externalUri: 'https://example.test/track/$id',
      artists: <SpotubeSimpleArtistObject>[
        SpotubeSimpleArtistObject(
          id: '$id-artist',
          name: 'Arpit Bala',
          externalUri: 'https://example.test/artist/$id',
        ),
      ],
      album: SpotubeSimpleAlbumObject(
        id: '$id-album',
        name: 'Test Album',
        externalUri: 'https://example.test/album/$id',
        artists: const <SpotubeSimpleArtistObject>[],
        albumType: SpotubeAlbumType.album,
      ),
      durationMs: 189000,
      isrc: 'TEST00000001',
      explicit: false,
    );

void main() {
  late ProviderContainer container;
  late _MusicPort music;
  late _VideoTransport transport;
  late _BundleResolver resolver;
  late _SourceResolver sourceResolver;

  final trackA = _track('a');
  final trackB = _track('b');

  VideoSessionNotifier session() =>
      container.read(videoPlaybackProvider.notifier);

  VideoSessionState state() =>
      container.read(videoPlaybackProvider).requireValue;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await KVStoreService.initialize();
    music = _MusicPort();
    transport = _VideoTransport();
    resolver = _BundleResolver(_bundleFor('vid-a'));
    sourceResolver = _SourceResolver()
      ..candidates = <VideoCandidate>[_candidate('vid-a')];

    container = ProviderContainer(
      overrides: <Override>[
        effectiveThemeDefinitionProvider.overrideWithValue(null),
        audioPlayerProvider.overrideWith(
          () => _QueueNotifier(
            AudioPlayerState(
              playing: false,
              loopMode: PlaylistMode.none,
              shuffled: false,
              collections: const <String>[],
              tracks: <SpotubeTrackObject>[trackA, trackB],
              currentIndex: 0,
            ),
          ),
        ),
        audioPlayerPortProvider.overrideWithValue(music),
        videoPlayerHostProvider.overrideWithValue(transport),
        youtubeEngineProvider.overrideWithValue(_Engine()),
        playbackServerPortProvider.overrideWith((ref) async => 1234),
        playbackBundleResolverProvider.overrideWithValue(resolver),
        videoSourceResolverProvider.overrideWithValue(sourceResolver),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await music.playing.close();
  });

  test('a track route key resolves from the queue without watchTrack',
      () async {
    // What the inline `player.video` host widget does: it only knows
    // `routeKeyForTrack(activeTrack)`, never `watchTrack`.
    await session().ensureVideo(routeKeyForTrack(trackA));

    expect(state().status, VideoSessionStatus.ready);
    expect(state().hasPicture, isTrue);
    expect(state().videoId, routeKeyForTrack(trackA));
    expect(transport.openCalls, 1);
  });

  test('an honest empty ranking ends unsupported, not loading', () async {
    sourceResolver.candidates = const <VideoCandidate>[];

    await session().ensureVideo(routeKeyForTrack(trackA));

    expect(state().status, VideoSessionStatus.unsupported);
    expect(state().status, isNot(VideoSessionStatus.loading));
    expect(transport.openCalls, 0);
  });

  test('bundle failures stay bounded and end failed, not loading', () async {
    resolver.fail = true;

    await session().ensureVideo(routeKeyForTrack(trackA));

    expect(state().status, VideoSessionStatus.failed);
    expect(state().status, isNot(VideoSessionStatus.loading));
  });

  test('a mount that always fails ends failed instead of loading', () async {
    transport.failOpen = true;

    await session().ensureVideo(routeKeyForTrack(trackA));

    expect(state().status, VideoSessionStatus.failed);
    expect(state().status, isNot(VideoSessionStatus.loading));
    expect(transport.openCalls, greaterThan(1));
  });

  test('a newer track wins while the previous lookup is in flight', () async {
    resolver.blockFirst = Completer<void>();

    final first = session().ensureVideo(routeKeyForTrack(trackA));
    // Let the first attempt reach the blocked bundle resolve.
    await Future<void>.delayed(Duration.zero);

    sourceResolver.candidates = <VideoCandidate>[_candidate('vid-b')];
    await session().ensureVideo(routeKeyForTrack(trackB));

    resolver.blockFirst!.complete();
    await first;

    expect(state().videoId, routeKeyForTrack(trackB));
    expect(state().status, VideoSessionStatus.ready);
  });

  test('top ranked recording has no video row, next ranked one mounts',
      () async {
    // Ranked #1 is still/audio-only; ranked #2 is a real video. A famous song
    // must not become "no video" because the first hit can't produce a picture.
    sourceResolver.candidates = <VideoCandidate>[
      _candidate('vid-a'),
      _candidate('vid-b'),
    ];
    resolver
      ..noVideoFor.add('vid-a')
      ..perVideoId = true;

    await session().ensureVideo(routeKeyForTrack(trackA));

    expect(state().status, VideoSessionStatus.ready);
    expect(state().hasPicture, isTrue);
    expect(state().selection!.video.url.toString(), contains('vid-b'));
  });

  test('probing is bounded; a no-video list ends unsupported, not loading',
      () async {
    sourceResolver.candidates = <VideoCandidate>[
      for (var i = 0; i < 10; i++) _candidate('v$i'),
    ];
    for (var i = 0; i < 10; i++) {
      resolver.noVideoFor.add('v$i');
    }

    await session().ensureVideo(routeKeyForTrack(trackA));

    expect(state().status, VideoSessionStatus.unsupported);
    expect(state().status, isNot(VideoSessionStatus.loading));
    expect(transport.openCalls, 0);
  });

  test('play/pause drives music and mirrors the picture', () async {
    await session().ensureVideo(routeKeyForTrack(trackA));

    // Music was paused when the video opened, so the picture must be paused
    // too instead of silently running ahead.
    expect(music.isPlayingNow, isFalse);
    expect(transport.playingNow, isFalse);

    await session().togglePlayback();
    final resumed = await _waitFor(() => transport.playingNow);
    expect(resumed, isTrue);
    expect(music.isPlayingNow, isTrue);

    await session().togglePlayback();
    final paused = await _waitFor(() => !transport.playingNow);
    expect(paused, isTrue);
    expect(music.isPlayingNow, isFalse);
  });

  test('seek moves music and picture to the same position', () async {
    await session().ensureVideo(routeKeyForTrack(trackA));

    await session().seekTo(const Duration(seconds: 42));

    expect(music.currentPosition, const Duration(seconds: 42));
    expect(transport.seekCalls.last, const Duration(seconds: 42));
  });

  test('quality switch remounts the same upload without another search',
      () async {
    resolver.bundle = _bundleWithHeights('vid-a', <int>[1080, 720, 360]);
    await session().ensureVideo(routeKeyForTrack(trackA));

    expect(state().selection!.video.height, 1080);
    final searchesBefore = sourceResolver.calls;
    final opensBefore = transport.openCalls;

    await container.read(videoQualityProvider.notifier).setQuality(360);
    final remounted = await _waitFor(
      () => transport.openCalls > opensBefore,
    );

    expect(remounted, isTrue);
    expect(state().selection!.video.height, 360);
    expect(
      transport.openedUrls.last.toString(),
      contains('/360.mp4'),
    );
    // Reusing the resolved bundle means no second ranked search.
    expect(sourceResolver.calls, searchesBefore);
  });

  test('switching to video audio remounts when audio was never attached',
      () async {
    resolver.bundle = _bundleWithHeights('vid-a', <int>[1080]);
    await session().ensureVideo(routeKeyForTrack(trackA));

    // Separate mode mounts the picture without an audio track.
    expect(state().mountedAudio, isFalse);
    final opensBefore = transport.openCalls;

    await session().applySoundMode(VideoSoundMode.sameSource);
    final remounted = await _waitFor(
      () => transport.openCalls > opensBefore,
    );

    expect(remounted, isTrue);
    expect(state().soundMode, VideoSoundMode.sameSource);
    expect(state().mountedAudio, isTrue);
    expect(transport.openedAudioUrls, isNotEmpty);
  });

  test('picture mute returns to the previous level, not 100%', () async {
    resolver.bundle = _bundleWithHeights('vid-a', <int>[1080]);
    await session().ensureVideo(routeKeyForTrack(trackA));
    await session().applySoundMode(VideoSoundMode.sameSource);

    await session().setVolume(0.4);
    expect(transport.currentVolume, 40);

    await session().toggleMute();
    expect(transport.currentVolume, 0);

    await session().toggleMute();
    expect(transport.currentVolume, 40);
  });

  test('a manual video starts at its own beginning, not the music position',
      () async {
    music.currentPosition = const Duration(minutes: 2);

    await session().ensureVideo('manual-vid', manual: true);

    expect(state().status, VideoSessionStatus.ready);
    expect(transport.openedStartAts.last, Duration.zero);
  });

  test('a manual video keeps its playhead across a quality remount', () async {
    resolver.bundle = _bundleWithHeights('manual-vid', <int>[1080, 360]);
    await session().ensureVideo('manual-vid', manual: true);
    transport.currentPosition = const Duration(seconds: 50);
    final opensBefore = transport.openCalls;

    await container.read(videoQualityProvider.notifier).setQuality(360);
    final remounted = await _waitFor(
      () => transport.openCalls > opensBefore,
    );

    expect(remounted, isTrue);
    expect(transport.openedStartAts.last, const Duration(seconds: 50));
  });
}

/// Yields to the event loop until [predicate] is true or the budget runs out.
Future<bool> _waitFor(bool Function() predicate) async {
  for (var i = 0; i < 100; i++) {
    if (predicate()) return true;
    await Future<void>.delayed(Duration.zero);
  }
  return predicate();
}
