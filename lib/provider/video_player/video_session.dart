import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/provider/server/media_proxy.dart';
import 'package:spotube/provider/server/server.dart';
import 'package:spotube/provider/video_player/video_quality_provider.dart';
import 'package:spotube/provider/video_player/video_session_state.dart';
import 'package:spotube/provider/video_player/video_sound_mode_provider.dart';
import 'package:spotube/provider/video_player/video_source_provider.dart';
import 'package:spotube/provider/video_player/video_visibility_provider.dart';
import 'package:spotube/provider/youtube_engine/youtube_engine.dart';
import 'package:spotube/services/audio_player/audio_player.dart';
import 'package:spotube/services/audio_player/audio_player_port.dart';
import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/services/video_player/playback_bundle.dart';
import 'package:spotube/services/video_player/video_error.dart';
import 'package:spotube/services/video_player/video_source_resolver.dart';
import 'package:spotube/services/youtube_engine/yt_extract_native_engine.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';

/// Dedicated video-player transport.
///
/// The video player is separate from `AudioPlayerPort`: video never owns the
/// music queue. `separate` mode is picture-only/muted; `setAudioFromPicture`
/// exists for later `sameSource` work and is off by default. `setVolume` uses
/// mpv's 0–100 scale; the music port speaks 0–1.
abstract interface class VideoTransport {
  Future<void> releaseIdlePlayer();

  bool get isStarted;
  bool get isPlaying;
  Duration get position;
  Duration get duration;
  double get volume;
  List<Uri> get playlistUris;
  List<Map<String, dynamic>?> get playlistExtras;
  int get playlistIndex;
  VideoController get controller;

  Uri proxied({
    required Uri origin,
    required int port,
    String? userAgent,
  });

  Future<bool> open({
    required Uri videoUrl,
    Uri? audioUrl,
    Duration? startAt,
  });

  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> logDiagnostics(String phase);
  Future<void> ensureVideoTrack();
  Future<void> setVolume(double volume);
  Future<void> setAudioFromPicture(bool enabled);

  Stream<bool> get playingStream;
  Stream<bool> get bufferingStream;
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get completedStream;
  Stream<double> get volumeStream;
  Stream<String> get errorStream;

  /// Decoded picture height; null while no video frame is available. Used to
  /// time/clear the switch frame overlay.
  Stream<int?> get videoHeightStream;

  /// Last rendered frame as encoded image bytes, or null when unavailable.
  /// Used to bridge the black gap while a new video opens.
  Future<Uint8List?> screenshot();
}

/// One dedicated media_kit video player. Does not extend `CustomPlayer`, which
/// is deliberately audio-only (`vid=no`, `sid=no`, `vo=null`).
class VideoPlayerHost implements VideoTransport {
  VideoPlayerHost({MediaProxyRegistry? mediaProxyRegistry})
      : mediaProxyRegistry = mediaProxyRegistry ?? MediaProxyRegistry();

  final MediaProxyRegistry mediaProxyRegistry;
  Player? _player;
  VideoController? _videoController;
  bool _audioFromPicture = false;

  @override
  Future<void> releaseIdlePlayer() async {
    final player = _player;
    _player = null;
    _videoController = null;
    _audioFromPicture = false;
    await player?.dispose();
  }

  @override
  bool get isStarted => _player != null;

  @override
  bool get isPlaying => _player?.state.playing ?? false;

  @override
  Duration get position => _player?.state.position ?? Duration.zero;

  @override
  Duration get duration => _player?.state.duration ?? Duration.zero;

  @override
  double get volume => (_player?.state.volume ?? 0) / 100;

  @override
  List<Uri> get playlistUris =>
      _player?.state.playlist.medias
          .map((media) => Uri.tryParse(media.uri) ?? Uri.dataFromString(''))
          .toList() ??
      const <Uri>[];

  @override
  List<Map<String, dynamic>?> get playlistExtras =>
      _player?.state.playlist.medias.map((media) => media.extras).toList() ??
      const <Map<String, dynamic>?>[];

  @override
  int get playlistIndex => _player?.state.playlist.index ?? 0;

  @override
  VideoController get controller {
    final player = _player ??= _createPlayer();
    return _videoController ??= VideoController(player);
  }

  @override
  Uri proxied({
    required Uri origin,
    required int port,
    String? userAgent,
  }) =>
      mediaProxyRegistry.proxied(
        origin: origin,
        port: port,
        userAgent: userAgent,
      );

  @override
  Future<bool> open({
    required Uri videoUrl,
    Uri? audioUrl,
    Duration? startAt,
  }) async {
    final player = await _ensurePlayer();

    await player.stop();
    await player.open(
      Media(
        videoUrl.toString(),
        start: startAt ?? Duration.zero,
      ),
      play: false,
    );

    if (audioUrl == null) return false;

    final platform = player.platform;
    if (platform is NativePlayer) {
      await platform
          .command(<String>['audio-add', audioUrl.toString(), 'select']);
    }
    await _setProperty(player, 'aid', 'auto');
    return _isAudioSelected(player);
  }

  @override
  Future<void> play() => _player?.play() ?? Future.value();

  @override
  Future<void> pause() => _player?.pause() ?? Future.value();

  @override
  Future<void> stop() => _player?.stop() ?? Future.value();

  @override
  Future<void> seek(Duration position) =>
      _player?.seek(position) ?? Future.value();

  @override
  Future<void> logDiagnostics(String phase) async {
    if (kDebugMode) {
      debugPrint(
        '[video] $phase isStarted=$isStarted position=$position duration=$duration',
      );
    }
  }

  @override
  Future<void> ensureVideoTrack() async {
    final player = _player;
    if (player == null) return;
    await _setProperty(player, 'vid', 'auto');
  }

  @override
  Future<void> setVolume(double volume) async {
    await _player?.setVolume(volume.clamp(0, 100));
  }

  @override
  Future<void> setAudioFromPicture(bool enabled) async {
    _audioFromPicture = enabled;
    final player = _player;
    if (player == null) return;

    if (enabled) {
      await _setProperty(player, 'aid', 'auto');
      await _setProperty(player, 'ao', 'auto');
      await _setProperty(player, 'mute', 'no');
    } else {
      await _setProperty(player, 'aid', 'no');
      await _setProperty(player, 'ao', 'null');
      await _setProperty(player, 'mute', 'yes');
    }
  }

  @override
  Stream<bool> get playingStream =>
      _player?.stream.playing ?? const Stream<bool>.empty();

  @override
  Stream<bool> get bufferingStream =>
      _player?.stream.buffering ?? const Stream<bool>.empty();

  @override
  Stream<Duration> get positionStream =>
      _player?.stream.position ?? const Stream<Duration>.empty();

  @override
  Stream<Duration> get durationStream =>
      _player?.stream.duration ?? const Stream<Duration>.empty();

  @override
  Stream<bool> get completedStream =>
      _player?.stream.completed ?? const Stream<bool>.empty();

  @override
  Stream<double> get volumeStream =>
      _player?.stream.volume.map((value) => value / 100) ??
      const Stream<double>.empty();

  @override
  Stream<String> get errorStream =>
      _player?.stream.error ?? const Stream<String>.empty();

  @override
  Stream<int?> get videoHeightStream =>
      _player?.stream.videoParams.map((params) => params.h) ??
      const Stream<int?>.empty();

  @override
  Future<Uint8List?> screenshot() async {
    try {
      return await _player?.screenshot();
    } catch (_) {
      return null;
    }
  }

  bool get audioFromPicture => _audioFromPicture;

  Player _createPlayer() {
    return Player(
      configuration: const PlayerConfiguration(
        title: 'Spotube Video',
        logLevel: kDebugMode ? MPVLogLevel.info : MPVLogLevel.error,
        async: true,
        muted: true,
        vo: 'null',
      ),
    );
  }

  Future<Player> _ensurePlayer() async {
    final existing = _player;
    if (existing != null) {
      await _applyPictureOnlyProperties(existing);
      return existing;
    }

    final player = _createPlayer();
    _player = player;
    await _applyPictureOnlyProperties(player);
    return player;
  }

  Future<void> _applyPictureOnlyProperties(Player player) async {
    await _setProperty(player, 'network-timeout', '120');
    await _setProperty(player, 'cache-on-disk', 'no');
    await _setProperty(player, 'vid', 'auto');
    await _setProperty(player, 'sid', 'no');
    await _setProperty(player, 'aid', 'no');
    await _setProperty(player, 'ao', 'null');
    await _setProperty(player, 'mute', 'yes');
  }

  Future<bool> _isAudioSelected(Player player) async {
    final platform = player.platform;
    if (platform is! NativePlayer) return false;
    try {
      final aid = await platform.getProperty('aid');
      return isSelectedAudioTrack(aid);
    } catch (_) {
      return false;
    }
  }

  Future<void> _setProperty(Player player, String name, String value) async {
    final platform = player.platform;
    if (platform is NativePlayer) {
      // The player is created with `async: true`; touching mpv before its
      // native handle is initialized segfaults. Wait for initialization.
      await platform
          .setProperty(name, value)
          .timeout(const Duration(seconds: 5));
    }
  }

  Future<void> dispose() => releaseIdlePlayer();
}

/// Dedicated video-player seam; tests override with a [VideoTransport].
final videoPlayerHostProvider = Provider<VideoTransport>((ref) {
  final host = VideoPlayerHost(
    mediaProxyRegistry: ref.watch(mediaProxyRegistryProvider),
  );
  ref.onDispose(() => unawaited(host.dispose()));
  return host;
});

// ---------------------------------------------------------------------------
// Video session (music master; separate muted or sameSource; nothing touches
// the music queue except sameSource muting/restore). Music is never paused,
// seeked, stopped or reloaded BY VIDEO. Audio-only failure returns sound to
// music; picture-open failure walks bounded same-upload/row/refresh recovery.
// ---------------------------------------------------------------------------

String routeKeyForTrack(SpotubeTrackObject track) =>
    routeKeyForTrackId(track.id);

String routeKeyForTrackId(String trackId) => 'track-$trackId';

class VideoSessionNotifier extends AsyncNotifier<VideoSessionState> {
  static Duration videoIdleDisposeDelay = const Duration(seconds: 30);

  /// How long a freshly opened picture may go without a decoded frame before
  /// the session assumes its video output attached too late and re-opens once.
  static Duration videoFirstFrameWatchDelay = const Duration(seconds: 2);

  static const _kMaxRefresh = 1;
  static const _kMaxRowSwap = 4;

  /// Phase deadlines. A hung engine or slow backend must always end in a
  /// terminal state, never an endless "Loading…"; [ensureVideo] always returns.
  ///
  /// [_kSearchTimeout]: the ranked search (itself budgeted inside
  /// `VideoSourceResolver`, so this is a guard, not the expected cost).
  static const _kSearchTimeout = Duration(seconds: 12);

  /// [_kBundleTimeout]: one candidate's manifest. Must stay above
  /// `PlaybackBundleResolver.engineTimeout` so we don't cancel a call the
  /// engine would have answered.
  static const _kBundleTimeout = Duration(seconds: 32);

  /// [_kLookupTimeout]: the whole attempt — search plus up to
  /// [_kMaxRankedProbes] candidate probes. Overall guard.
  static const _kLookupTimeout = Duration(seconds: 50);

  /// How many ranked candidates are probed for a real video row before
  /// giving up. A top pick can be a still or audio-only upload; the answer is
  /// then the next same-song recording, never a different song.
  static const _kMaxRankedProbes = 3;

  /// Wall-clock ceiling for recovery remounts for one video, on top of the
  /// `_kMaxRowSwap + _kMaxRefresh` count caps.
  static const _kRecoveryBudget = Duration(seconds: 30);

  SpotubeTrackObject? _currentTrack;
  String _currentTrackId = '';
  String _currentVideoId = '';
  PlaybackBundle? _bundle;
  VideoPlaybackSelection? _selection;

  int _mountGeneration = 0;
  bool _disposed = false;
  bool _mountedAudio = false;
  bool _mountInFlight = false;
  bool _prefetchInflight = false;
  final bool _validationInflight = false;

  /// Latest prefetch request. A request that arrives while another attempt is
  /// in flight is kept here instead of being dropped, and the in-flight
  /// attempt is superseded so the newest track/video wins.
  _PrefetchRequest? _requestedPrefetch;
  _PendingMount? _pendingMount;
  bool _mutedMusic = false;
  bool _surfaceMuted = false;
  bool _muted = false;
  double _savedMusicVolume = 1;
  double _savedPictureVolume = 1;
  VideoSoundMode _soundMode = VideoSoundMode.separate;

  /// Theme-imposed picture-height ceiling for the current surface, if any.
  int? _requestedMaxHeight;
  String? _mountedVideoToken;
  String? _mountedAudioToken;
  String? _lastSourceId;
  VideoMatchKind _lastMatchKind = VideoMatchKind.unknown;
  String? _lastMatchLabel;
  Timer? _idleTimer;

  final _failedVideoIds = <String>{};
  final _lastRecoveryByVideoId = <String, int>{};
  final _recoverySinceMs = <String, int>{};
  final _subscriptions = <StreamSubscription<dynamic>>[];

  /// Per-switch timing: search, bundle and mount all log against this.
  final Stopwatch _switchWatch = Stopwatch();
  StreamSubscription<int?>? _frameSubscription;

  /// One-shot first-frame guard for a cold mount. See [_armFirstFrameWatch].
  Timer? _firstFrameTimer;
  bool _firstFrameSeen = false;
  bool _blackPictureReopened = false;

  VideoTransport get _host => _hostRef;
  AudioPlayerPort get _music => _musicRef;

  /// Captured once so disposal never reads a provider from an already disposed
  /// container (`ref.onDispose` runs after the container is torn down in tests
  /// and during app shutdown).
  late final VideoTransport _hostRef = ref.read(videoPlayerHostProvider);
  late final AudioPlayerPort _musicRef = ref.read(audioPlayerPortProvider);

  VideoSessionState get _current =>
      state.valueOrNull ?? VideoSessionState.initial;

  /// True when this picture belongs to the track that is actually in the
  /// queue. A manual video, or a video whose track has since been replaced,
  /// must not be driven by music.
  bool get _followsMusic {
    if (!_currentVideoId.startsWith('track-')) return false;
    if (_currentTrackId.isEmpty) return false;
    final active = ref.read(audioPlayerProvider).activeTrack;
    return active != null && active.id == _currentTrackId;
  }

  @override
  Future<VideoSessionState> build() async {
    _soundMode = ref.read(videoSoundModeProvider);
    _attachMusic();
    ref.onDispose(() async {
      _disposed = true;
      await _frameSubscription?.cancel();
      _frameSubscription = null;
      await _stop();
      for (final sub in _subscriptions) {
        await sub.cancel();
      }
      _subscriptions.clear();
    });
    return VideoSessionState.initial;
  }

  void _attachMusic() {
    final music = _music;
    ref.listen(videoSoundModeProvider, (previous, next) {
      unawaited(applySoundMode(next));
    });
    ref.listen(videoQualityProvider, (previous, next) {
      unawaited(applyQuality(next));
    });

    _subscriptions.add(music.playingStream.listen((playing) {
      if (_disposed) return;
      if (_current.status != VideoSessionStatus.ready) return;
      if (!_followsMusic) return;
      if (playing) {
        unawaited(_seekWhenReady(music.position));
        unawaited(_host.play());
      } else {
        unawaited(_host.pause());
      }
    }));
  }

  Future<void> watchTrack(SpotubeTrackObject track) async {
    final key = routeKeyForTrack(track);
    final current = _current;
    _currentTrack = track;
    _currentTrackId = track.id;
    if (current.videoId == key &&
        (current.status == VideoSessionStatus.ready ||
            current.status == VideoSessionStatus.loading)) {
      // Same session already resolved/being resolved: just show it again.
      await present();
      return;
    }
    // `watchTrack` is only reached from an explicit "watch this" action, so it
    // must fetch even when the inline surface preference is off.
    await _prefetch(track, key, force: true);
  }

  Future<void> ensureVideo(
    String videoId, {
    bool manual = false,
    bool force = false,
    int? maxHeight,
  }) async {
    // A theme's `player.video` surface may cap the picture height for its
    // box; the user's own quality preference still applies underneath.
    _requestedMaxHeight = maxHeight;
    _cancelIdleDispose();
    final current = _current;
    if (current.videoId == videoId &&
        (current.status == VideoSessionStatus.ready ||
            current.status == VideoSessionStatus.loading)) {
      await present();
      return;
    }
    final track = _currentTrack;
    if (track != null && routeKeyForTrack(track) == videoId) {
      await _prefetch(track, videoId, force: force);
    } else if (manual) {
      // Open-by-link manual mode: real YouTube id, no ranked search remap.
      await _prefetchManual(videoId);
    } else if (videoId.startsWith('track-')) {
      // The surface only knows the route key. Resolve the track from the
      // current queue instead of leaving the session idle forever.
      final resolved = _trackForRouteKey(videoId);
      if (resolved == null) {
        await _failWith(
          'This track is no longer in the queue.',
          videoId,
        );
        return;
      }
      await _prefetch(resolved, videoId, force: force);
    } else {
      // Open-by-link manual mode: real YouTube id, no ranked search remap.
      await _prefetchManual(videoId);
    }
  }

  SpotubeTrackObject? _trackForRouteKey(String key) {
    if (!key.startsWith('track-')) return null;
    final id = key.substring('track-'.length);
    if (id.isEmpty) return null;
    for (final track in ref.read(audioPlayerProvider).tracks) {
      if (track.id == id) return track;
    }
    return null;
  }

  /// Public seam used by callers that already hold a track object.
  Future<void> prefetch(
    SpotubeTrackObject track,
    String videoId, {
    bool manual = false,
  }) =>
      _prefetch(track, videoId, raw: manual, force: manual);

  bool _warming = false;
  int _warmGeneration = 0;

  /// Fills the source and bundle caches for [track] without touching the
  /// mounted session. A later switch then skips search+manifest and only
  /// mounts. Best effort: failures leave the normal resolve path intact.
  Future<void> warmTrack(SpotubeTrackObject track) async {
    if (_disposed || _warming) return;
    if (_prefetchInflight || _requestedPrefetch != null || _mountInFlight) {
      return;
    }
    final generation = ++_warmGeneration;
    _warming = true;
    final watch = Stopwatch()..start();
    try {
      final ranked = await ref.read(videoSourceResolverProvider).resolve(
            track,
            _searchEngines(),
            sourceVideoId: _youtubeIdFrom(track.externalUri),
          );
      if (_disposed || generation != _warmGeneration) return;
      final searchMs = watch.elapsedMilliseconds;

      final resolver = ref.read(playbackBundleResolverProvider);
      final primary = ref.read(youtubeEngineProvider);
      final sameSource = _soundMode == VideoSoundMode.sameSource;
      final probes = <VideoCandidate>[
        ...ranked.where(
          (c) => c.matchKind != VideoMatchKind.officialAudioOrStill,
        ),
        ...ranked.where(
          (c) => c.matchKind == VideoMatchKind.officialAudioOrStill,
        ),
      ].take(2);

      var warmed = false;
      for (final candidate in probes) {
        if (_prefetchInflight || _requestedPrefetch != null || _mountInFlight) {
          break;
        }
        try {
          final bundle = await resolver.resolve(
            videoId: candidate.videoId,
            primary: primary,
            sameSource: sameSource,
          );
          if (bundle.hasVideo) {
            warmed = true;
            break;
          }
        } catch (_) {
          // Best effort; the switch will resolve again if this was the only
          // candidate.
        }
        if (_disposed || generation != _warmGeneration) return;
      }
      AppLogger.logEvent(
        '[video] warm track=${track.id} search=${searchMs}ms '
        'total=${watch.elapsedMilliseconds}ms warmed=$warmed',
      );
    } catch (error) {
      AppLogger.logEvent('[video] warm failed track=${track.id}: $error');
    } finally {
      if (generation == _warmGeneration) _warming = false;
    }
  }

  /// Drops warm bookkeeping (a running best-effort warm still caches its
  /// result, which is harmless).
  void cancelWarm() {
    _warmGeneration++;
    _warming = false;
  }

  Future<void> present() async {
    _cancelIdleDispose();
    final selection = _selection;
    if (selection == null) return;
    // A video that is already open resumes where it is; a tied picture is
    // realigned to music, a manual one keeps its own playhead.
    await _seekWhenReady(_currentPlayhead);
    await _resumePicture();
    _applySoundMode();
  }

  Future<void> play() => present();

  Future<void> pause() async {
    await _host.pause();
  }

  /// User-initiated transport. When the picture belongs to the active track,
  /// music and picture move together (music stays the master clock); a manual
  /// video moves on its own.
  Future<void> togglePlayback() async {
    if (_followsMusic) {
      if (_music.isPlaying) {
        await _music.pause();
      } else {
        await _music.resume();
      }
      return;
    }
    if (_host.isPlaying) {
      await _host.pause();
    } else {
      await _host.play();
    }
  }

  /// Seeks music and picture together when they are the same session. The
  /// picture is best-effort; a failed seek must not undo the music seek.
  Future<void> seekTo(Duration position) async {
    var target = position < Duration.zero ? Duration.zero : position;
    if (_followsMusic) {
      final max = _music.duration;
      if (max > Duration.zero && target > max) target = max;
      await _music.seek(target);
    } else {
      final max = _host.duration;
      if (max > Duration.zero && target > max) target = max;
    }
    if (!_host.isStarted) return;
    try {
      await _host.seek(target);
    } catch (_) {
      // The music seek above is the source of truth when tied.
    }
  }

  /// Music only drives a picture that belongs to the track in the queue.
  /// Manual open-by-link videos start at their own beginning.
  Duration get _startPosition =>
      _followsMusic ? _music.position : Duration.zero;

  /// Where the current picture should resume after a remount (quality, sound
  /// source, recovery). Tied pictures follow music; a manual video keeps its
  /// own playhead instead of restarting at zero.
  Duration get _currentPlayhead =>
      _followsMusic ? _music.position : _host.position;

  Future<void> stop() async {
    await _stop();
  }

  Future<void> _stop() async {
    _mountGeneration++;
    _mountedAudio = false;
    _muted = false;
    _surfaceMuted = false;
    _mountedVideoToken = null;
    _mountedAudioToken = null;
    _selection = null;
    _bundle = null;
    _clearPerSessionMaps();
    _idleTimer?.cancel();
    _idleTimer = null;
    _firstFrameTimer?.cancel();
    _firstFrameTimer = null;
    await _releaseAudioOwnership();
    await _host.stop();
    _scheduleIdleDispose();
    _set(_current.copyWith(
      status: VideoSessionStatus.stopped,
      clearSelection: true,
      clearHeldFrame: true,
      pictureActive: false,
      soundMode: _soundMode,
      mountedAudio: false,
      stage: VideoStage.none,
    ));
  }

  Future<void> _prefetch(
    SpotubeTrackObject track,
    String videoId, {
    bool raw = false,
    bool force = false,
  }) =>
      _requestPrefetch(
        _PrefetchRequest(track, videoId, raw: raw, force: force),
      );

  Future<void> _prefetchManual(String videoId) async {
    // Manual open-by-link: no ranked search remap, no validation/correction.
    final track = _currentTrack;
    if (track != null) {
      return _prefetch(track, videoId, raw: true, force: true);
    }
    return _requestPrefetch(
      _PrefetchRequest(null, videoId, raw: true, force: true),
    );
  }

  /// Single entry point for every lookup. Only the newest request is kept and
  /// attempts run one at a time, so a recovery attempt can never be dropped by
  /// an in-flight guard (that used to leave the session on `loading` forever).
  Future<void> _requestPrefetch(_PrefetchRequest request) async {
    _cancelIdleDispose();
    final previousTrackId = _currentTrackId;
    final previousVideoId = _currentVideoId;
    if (request.track != null) {
      _currentTrack = request.track;
      _currentTrackId = request.track!.id;
    }
    _currentVideoId = request.videoId;

    if (!_surfaceWantsVideo && !request.force) {
      _requestedPrefetch = null;
      _mountGeneration++;
      await _endWithoutPicture('surface hidden', request.videoId);
      return;
    }

    final changingTrack = previousTrackId != _currentTrackId;
    final changingVideo = previousVideoId != request.videoId;
    if (changingTrack || changingVideo) {
      _resetSessionState(keepVideoId: request.videoId);
      await _releaseAudioOwnership();
    }

    _requestedPrefetch = request;
    if (_prefetchInflight) {
      // Supersede the running attempt at its next generation check; the worker
      // loop picks this request up as soon as that attempt unwinds.
      _mountGeneration++;
      return;
    }
    await _drainPrefetchRequests();
  }

  Future<void> _drainPrefetchRequests() async {
    if (_prefetchInflight) return;
    _prefetchInflight = true;
    try {
      while (!_disposed) {
        final request = _requestedPrefetch;
        if (request == null) break;
        _requestedPrefetch = null;
        await _runPrefetchAttempt(request);
        if (_requestedPrefetch == null) break;
      }
    } finally {
      _prefetchInflight = false;
      _set(_current.copyWith(prefetching: false, stage: VideoStage.none));
    }
  }

  bool _isCurrent(int generation) =>
      !_disposed && generation == _mountGeneration;

  void _ensureCurrent(int generation) {
    if (!_isCurrent(generation)) throw const _PrefetchSuperseded();
  }

  Future<void> _runPrefetchAttempt(_PrefetchRequest request) async {
    final generation = ++_mountGeneration;
    _switchWatch
      ..reset()
      ..start();
    AppLogger.logEvent(
      '[video] switch start track=$_currentTrackId video=${request.videoId}',
    );
    _set(_current.copyWith(
      videoId: request.videoId,
      status: VideoSessionStatus.loading,
      prefetching: true,
      clearError: true,
      stage: VideoStage.searching,
    ));

    try {
      await _attemptResolveAndMount(request, generation).timeout(
        _kLookupTimeout,
      );
    } on _PrefetchSuperseded {
      // A newer request now owns the session.
      return;
    } on _NoPlayableVideo catch (error) {
      if (!_isCurrent(generation)) return;
      _set(_current.copyWith(stage: VideoStage.none));
      await _endWithoutPicture(error.reason, request.videoId);
    } on TimeoutException {
      if (!_isCurrent(generation)) return;
      // `.timeout` does not cancel the underlying work. Invalidate this
      // attempt so a lookup that finishes late can't mount or pile more
      // engine calls on top of a Retry.
      _mountGeneration++;
      _set(_current.copyWith(stage: VideoStage.none));
      await _failWith(
        'Timed out looking up a video for this track.',
        request.videoId,
      );
    } catch (error, stack) {
      if (!_isCurrent(generation)) return;
      AppLogger.reportError(error, stack);
      await _handleOpenFailure(error, request.videoId, generation);
    }
  }

  /// Ranked search (selected engine only) then a bounded probe for a real,
  /// non-still video row. Bundle-resolve failures are bounded recovery inside
  /// `_handleOpenFailure`; a candidate with no video row moves to the next
  /// ranked recording of the same song.
  Future<void> _attemptResolveAndMount(
    _PrefetchRequest request,
    int generation,
  ) async {
    final resolver = ref.read(playbackBundleResolverProvider);
    final primary = ref.read(youtubeEngineProvider);
    final sameSource = _soundMode == VideoSoundMode.sameSource;

    // ---- phase 1: ranked same-song candidates --------------------------
    _set(_current.copyWith(stage: VideoStage.searching));
    final ranked = await _rankedCandidates(request, generation).timeout(
      _kSearchTimeout,
    );
    _ensureCurrent(generation);
    AppLogger.logEvent(
      '[video] switch search=${_switchWatch.elapsedMilliseconds}ms '
      'ranked=${ranked.length}',
    );

    if (request.raw) {
      _lastMatchKind = VideoMatchKind.unknown;
      _lastMatchLabel = 'Manual open-by-link';
    }

    // A key that is already a real YouTube id is used as-is; `track-<id>` is
    // not, and is replaced by ranked same-song candidates.
    final directIds = <String>[
      if (request.raw ||
          request.track == null ||
          !request.videoId.startsWith('track-'))
        request.videoId,
    ];
    final ids = <String>[
      ...directIds,
      // Footage-capable recordings first. A "- Topic" art track resolves to a
      // 360×360 still and is rejected after the manifest round-trip anyway,
      // so probing one before a real video only burns the lookup budget.
      for (final candidate in <VideoCandidate>[
        ...ranked
            .where((c) => c.matchKind != VideoMatchKind.officialAudioOrStill),
        ...ranked
            .where((c) => c.matchKind == VideoMatchKind.officialAudioOrStill),
      ].take(_kMaxRankedProbes))
        candidate.videoId,
    ];
    // De-duplicate while preserving rank order.
    final probeIds = <String>{
      for (final id in ids)
        if (id.isNotEmpty) id,
    }.toList();

    if (probeIds.isEmpty) {
      throw const _NoPlayableVideo('No video found for this track.');
    }

    // ---- phase 2: one candidate at a time, until a real video row -------
    _set(_current.copyWith(stage: VideoStage.stream));
    Object? lastBundleError;
    StackTrace? lastBundleStack;
    String lastReason = 'no video row';

    for (final id in probeIds) {
      // A timeout on one candidate is not a verdict about the others.
      PlaybackBundle bundle;
      try {
        bundle = await resolver
            .resolveFirstUsable(
              videoId: id,
              primary: primary,
              sameSource: sameSource,
            )
            .timeout(_kBundleTimeout);
      } on _PrefetchSuperseded {
        rethrow;
      } on TimeoutException catch (error, stack) {
        lastBundleError = error;
        lastBundleStack = stack;
        lastReason = 'timed out reading the video stream';
        AppLogger.logEvent(
          '[video] bundle timed out for $id; trying next ranked recording',
        );
        _ensureCurrent(generation);
        continue;
      } catch (error, stack) {
        lastBundleError = error;
        lastBundleStack = stack;
        lastReason = 'stream manifest failed';
        AppLogger.logEvent(
          '[video] bundle failed for $id: $error; trying next ranked recording',
        );
        _ensureCurrent(generation);
        continue;
      }

      _ensureCurrent(generation);
      if (!bundle.hasVideo) {
        lastReason = 'no video row';
        continue;
      }

      AppLogger.logEvent(
        '[video] switch bundle=${_switchWatch.elapsedMilliseconds}ms id=$id '
        'engine=${bundle.engine}',
      );

      final selection = defaultSelection(
        bundle,
        sameSource: sameSource,
        maxHeight: _effectiveMaxHeight,
      );
      if (selection == null || selection.video.isStillCover) {
        lastReason = 'no non-still video';
        continue;
      }

      // ---- mount -------------------------------------------------------
      _bundle = bundle;
      _selection = selection;
      _lastSourceId = id;
      if (ranked.isNotEmpty) {
        final picked = ranked.where((c) => c.videoId == id);
        if (picked.isNotEmpty) {
          _lastMatchKind = picked.first.matchKind;
          _lastMatchLabel = _labelForKind(picked.first.matchKind);
        }
      }
      _set(_current.copyWith(stage: VideoStage.mounting));
      await _mountNow(selection, generation);
      _set(_current.copyWith(stage: VideoStage.none));
      return;
    }

    // Nothing ranked produced a real video.
    if (lastBundleError != null) {
      AppLogger.reportError(
          lastBundleError, lastBundleStack ?? StackTrace.current);
      await _handleOpenFailure(lastBundleError, request.videoId, generation);
      return;
    }
    await _endWithoutPicture(lastReason, request.videoId);
  }

  /// Ranked same-song candidates. Returns no list when the key is already a
  /// real YouTube id (or raw/manual open): ranked search must not remap it.
  /// `track-<id>` is not a real YouTube id; track metadata drives ranking and
  /// the source audio id is only a hint.
  Future<List<VideoCandidate>> _rankedCandidates(
    _PrefetchRequest request,
    int generation,
  ) async {
    final track = request.track;
    if (track == null || request.raw) return const <VideoCandidate>[];
    if (!request.videoId.startsWith('track-')) {
      return const <VideoCandidate>[];
    }

    // The selected engine is searched first; only manifest resolution widens
    // (see `manifest_fallback.dart`). The in-process `yt-extract` engine is
    // added for candidate recall: it queries YouTube's regular `videos` tier
    // (official uploads, full metadata), which can find the official music
    // video when the selected engine returns only art tracks / few results.
    final sourceVideoId = _youtubeIdFrom(track.externalUri);
    final candidates = await ref
        .read(videoSourceResolverProvider)
        .resolve(track, _searchEngines(), sourceVideoId: sourceVideoId);
    _ensureCurrent(generation);
    return candidates;
  }

  List<YouTubeEngine> _searchEngines() {
    final selected = ref.read(youtubeEngineProvider);
    return <YouTubeEngine>[
      selected,
      if (selected is! YtExtractNativeEngine &&
          YtExtractNativeEngine.isSupported)
        YtExtractNativeEngine(),
    ];
  }

  String _labelForKind(VideoMatchKind kind) {
    switch (kind) {
      case VideoMatchKind.officialMusicVideo:
        return 'Official music video';
      case VideoMatchKind.musicVideo:
        return 'Music video';
      case VideoMatchKind.realFootage:
        return 'Not the official music video';
      case VideoMatchKind.officialAudioOrStill:
        return 'Official audio/still';
      case VideoMatchKind.wrong:
      case VideoMatchKind.unknown:
        return 'Not verified';
    }
  }

  String? _youtubeIdFrom(String? uri) {
    if (uri == null || uri.isEmpty) return null;
    final parsed = Uri.tryParse(uri);
    if (parsed == null) return null;
    if (parsed.host.endsWith('youtube.com') ||
        parsed.host.endsWith('youtu.be')) {
      final v = parsed.queryParameters['v'];
      if (v != null && v.isNotEmpty) return v;
      if (parsed.host.endsWith('youtu.be') && parsed.pathSegments.isNotEmpty) {
        return parsed.pathSegments.last;
      }
    }
    return null;
  }

  Future<void> _mountNow(
    VideoPlaybackSelection selection,
    int generation, {
    Duration? startAt,
  }) async {
    if (_mountInFlight) {
      // Queue instead of dropping. Recovery runs while the failing mount is
      // still unwinding, and the old guard silently discarded that remount.
      _pendingMount = _PendingMount(selection, generation, startAt);
      return;
    }
    await _runMount(selection, generation, startAt: startAt);
  }

  Future<void> _runMount(
    VideoPlaybackSelection selection,
    int generation, {
    Duration? startAt,
  }) async {
    _mountInFlight = true;
    Object? failure;
    StackTrace? failureStack;
    try {
      await _host.logDiagnostics('mount-start');
      await _mount(selection, generation, startAt: startAt);
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
    } finally {
      _mountInFlight = false;
    }

    // Handled after the guard is released so recovery can remount immediately.
    if (failure != null && _isCurrent(generation)) {
      AppLogger.reportError(failure, failureStack!);
      await _handleOpenFailure(
        failure,
        _lastSourceId ?? _currentVideoId,
        generation,
      );
    }

    final pending = _pendingMount;
    _pendingMount = null;
    if (pending != null && _isCurrent(pending.generation)) {
      await _runMount(
        pending.selection,
        pending.generation,
        startAt: pending.startAt,
      );
    }
  }

  Future<void> _mount(
    VideoPlaybackSelection selection,
    int generation, {
    Duration? startAt,
  }) async {
    _cancelIdleDispose();
    final port = await ref.read(playbackServerPortProvider.future);
    if (!_isCurrent(generation)) return;

    SpotubeMedia.serverPort = port;

    final videoUri = Uri.parse(selection.video.url.toString());
    final videoProxied = _host.proxied(origin: videoUri, port: port);
    _mountedVideoToken = _tokenFrom(videoProxied);

    final sameSource = _soundMode == VideoSoundMode.sameSource;
    final wantsAudio =
        sameSource && (selection.audio != null || selection.video.hasAudio);
    final audioOrigin = selection.audio?.url ??
        (selection.video.hasAudio ? selection.video.url : null);
    Uri? audioProxied;
    if (wantsAudio && audioOrigin != null) {
      audioProxied = _host.proxied(origin: audioOrigin, port: port);
      _mountedAudioToken = _tokenFrom(audioProxied);
    } else {
      _mountedAudioToken = null;
    }

    // Failures propagate to `_runMount`, which reports them only after
    // clearing `_mountInFlight`.
    final mountedStart = startAt ?? _startPosition;
    // A cold player has no video output yet: the `Video` widget (and with it
    // the `VideoController`) only mounts once this mount publishes a picture.
    // Arm the first-frame guard for that case only; a warm player already has
    // an attached output and needs no re-open.
    final coldPlayer = !_host.isStarted;
    await _frameSubscription?.cancel();
    _firstFrameSeen = false;
    _blackPictureReopened = false;
    _frameSubscription = _host.videoHeightStream.listen((height) {
      if (height == null || height <= 0) return;
      _firstFrameSeen = true;
      AppLogger.logEvent(
        '[video] switch firstFrame=${_switchWatch.elapsedMilliseconds}ms '
        'height=$height',
      );
      _frameSubscription?.cancel();
      _frameSubscription = null;
      if (_current.heldFrame != null) {
        _set(_current.copyWith(clearHeldFrame: true));
      }
    });
    // Bridge the gap between stopping the old media and the first new frame.
    if (_current.selection != null) {
      final frame = await _host.screenshot();
      if (frame != null && _isCurrent(generation)) {
        _set(_current.copyWith(heldFrame: frame));
      }
    }
    final audioAttached = await _host
        .open(
          videoUrl: videoProxied,
          audioUrl: audioProxied,
          startAt: mountedStart,
        )
        .timeout(const Duration(seconds: 12));
    if (!_isCurrent(generation)) return;

    // A source toggle that lands while this mount is in flight wins: only
    // claim picture audio when the session is still in `sameSource`.
    _mountedAudio =
        wantsAudio && audioAttached && _soundMode == VideoSoundMode.sameSource;
    _applySoundMode();

    // Seek to the session start + start. `Media(start:)` then confirm seek.
    await _seekWhenReady(mountedStart);
    await _resumePicture();

    await _host.logDiagnostics('mount-ready');
    AppLogger.logEvent(
      '[video] switch mount=${_switchWatch.elapsedMilliseconds}ms',
    );
    _set(_current.copyWith(
      videoId: _currentVideoId,
      status: VideoSessionStatus.ready,
      selection: selection,
      bundle: _bundle,
      matchKind: _lastMatchKind,
      matchLabel: _lastMatchLabel,
      soundMode: _soundMode,
      mountedAudio: _mountedAudio,
      pictureActive: true,
      clearError: true,
    ));
    if (coldPlayer) {
      _armFirstFrameWatch(generation, videoProxied, audioProxied);
    }
  }

  /// One-shot recovery for a cold first picture.
  ///
  /// The mpv video output is created by the `Video` widget, which mounts only
  /// after a picture exists. A cold mount therefore opens the media while mpv
  /// still has `vo=null`; the output then attaches, but mpv does not bind the
  /// already-opened stream to it, so the first picture stays black until the
  /// next song re-opens the player. Once the surface is up, re-open the same
  /// source at the current position a single time.
  void _armFirstFrameWatch(int generation, Uri videoUrl, Uri? audioUrl) {
    _firstFrameTimer?.cancel();
    _firstFrameTimer = Timer(videoFirstFrameWatchDelay, () async {
      if (_disposed || !_isCurrent(generation)) return;
      if (_firstFrameSeen || _blackPictureReopened) return;
      _blackPictureReopened = true;
      final resumeAt = _currentPlayhead;
      AppLogger.logEvent(
        '[video] no first frame after '
        '${videoFirstFrameWatchDelay.inMilliseconds}ms; re-opening at '
        '${resumeAt.inMilliseconds}ms',
      );
      try {
        await _host.open(
          videoUrl: videoUrl,
          audioUrl: audioUrl,
          startAt: resumeAt,
        );
        if (_disposed || !_isCurrent(generation)) return;
        _applySoundMode();
        await _resumePicture();
      } catch (error) {
        AppLogger.logEvent('[video] first-frame re-open failed: $error');
      }
    });
  }

  String? _tokenFrom(Uri uri) =>
      uri.pathSegments.isNotEmpty ? uri.pathSegments.last : null;

  Future<void> _seekWhenReady(Duration position) async {
    try {
      await _host.seek(position);
    } catch (_) {
      // best-effort; `_mount` confirms.
    }
  }

  /// Starts the picture only when its audio clock is running. Opening a video
  /// while music is paused should show a frame, not a silent moving picture.
  Future<void> _resumePicture() async {
    if (_followsMusic && !_music.isPlaying) {
      await _host.pause();
      return;
    }
    await _host.play();
  }

  void _applySoundMode() {
    _syncAudioOwnership();
  }

  void _syncAudioOwnership() {
    final sameSource = _soundMode == VideoSoundMode.sameSource;
    if (sameSource && _mountedAudio) {
      if (!_mutedMusic) {
        _savedMusicVolume = _music.volume;
        _mutedMusic = true;
      }
      unawaited(_music.setVolume(0));
      unawaited(_host.setAudioFromPicture(true));
    } else {
      unawaited(_host.setAudioFromPicture(false));
      _restoreMusic();
    }
    // `setSurfaceMuted` applies picture volume; not music. Preserve the
    // listener's level across source switches and mute toggles.
    unawaited(_host.setVolume(
      _muted || _surfaceMuted ? 0 : _savedPictureVolume * 100,
    ));
  }

  void _restoreMusic() {
    if (_mutedMusic) {
      _mutedMusic = false;
      unawaited(_music.setVolume(_savedMusicVolume.clamp(0, 1)));
    }
  }

  Future<void> _releaseAudioOwnership() async {
    await _host.setAudioFromPicture(false);
    _mountedAudio = false;
    _mountedAudioToken = null;
    _restoreMusic();
  }

  Future<void> applySoundMode(VideoSoundMode mode) async {
    _soundMode = mode;
    final current = _selection;

    if (mode == VideoSoundMode.sameSource) {
      if (current == null) {
        _set(_current.copyWith(soundMode: mode, mountedAudio: _mountedAudio));
        return;
      }
      if (!current.hasAudio) {
        // Nothing to hear in the picture. Keep music audible and let the UI
        // explain why the switch is unavailable.
        _mountedAudio = false;
        _set(_current.copyWith(soundMode: mode, mountedAudio: false));
        _applySoundMode();
        return;
      }
      if (!_mountedAudio) {
        // A separate-mode mount opened the picture without its audio track.
        // Remount the same selection so there is an audio track to select
        // instead of unmuting a nonexistent one.
        _set(_current.copyWith(soundMode: mode, mountedAudio: false));
        await _mountNow(
          current.copyWith(sameSource: true),
          _mountGeneration,
          startAt: _currentPlayhead,
        );
        return;
      }
    } else {
      _mountedAudio = false;
    }

    _set(_current.copyWith(soundMode: _soundMode, mountedAudio: _mountedAudio));
    _applySoundMode();
  }

  /// Re-mounts the current upload at [height]. Uses the already-resolved
  /// bundle, so switching quality never re-runs the ranked search or changes
  /// the song.
  Future<void> applyQuality(int height) async {
    final bundle = _bundle;
    final current = _selection;
    if (bundle == null || current == null) return;
    if (_current.status != VideoSessionStatus.ready) return;

    final next = defaultSelection(
      bundle,
      sameSource: _soundMode == VideoSoundMode.sameSource,
      maxHeight: _capMaxHeight(height),
    );
    if (next == null) return;
    if (next.video.url == current.video.url &&
        next.sameSource == current.sameSource) {
      return;
    }

    _selection = next;
    final resumeAt = _currentPlayhead;
    _set(_current.copyWith(
      status: VideoSessionStatus.loading,
      stage: VideoStage.mounting,
      clearError: true,
    ));
    await _mountNow(next, _mountGeneration, startAt: resumeAt);
  }

  Future<void> setVolume(double volume) async {
    final value = volume.clamp(0, 1).toDouble();
    _muted = false;
    if (value > 0) _savedPictureVolume = value;
    await _host.setVolume(value * 100);
  }

  Future<void> toggleMute() async {
    if (_muted || _host.volume <= 0) {
      _muted = false;
      await _host.setVolume(_savedPictureVolume * 100);
      return;
    }
    _muted = true;
    await _host.setVolume(0);
  }

  Future<void> setSurfaceMuted(bool muted) async {
    _surfaceMuted = muted;
    await _host.setVolume(
      muted || _muted ? 0 : _savedPictureVolume * 100,
    );
  }

  Future<void> _handleOpenFailure(
    Object error,
    String failedVideoId,
    int generation,
  ) async {
    if (!_isCurrent(generation)) return;

    if (isAudioOnlyFailure(error)) {
      await _handleAudioTrackFailure(error);
      return;
    }

    final kind = classifyVideoError(
      error,
      currentVideoToken: _mountedVideoToken,
      currentAudioToken: _mountedAudioToken,
      mountedVideoToken: _mountedVideoToken,
      mountedAudioToken: _mountedAudioToken,
    );

    // Transport chatter only means "keep showing what is already on screen".
    // On an initial open/mount there is no picture yet, so it must not swallow
    // the failure and strand the session on `loading`.
    if (kind == VideoErrorKind.transport &&
        _current.status == VideoSessionStatus.ready) {
      return;
    }

    // An undecodable source cannot be fixed by a row swap or a refetch.
    if (kind == VideoErrorKind.unsupported) {
      _failedVideoIds.add(failedVideoId);
      await _endWithoutPicture(error.toString(), failedVideoId);
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final recoveryCount = (_lastRecoveryByVideoId[failedVideoId] ?? 0);
    // Wall-clock cap on top of the count caps: each remount can cost a full
    // manifest round-trip, so `count` alone lets a slow video stay "loading"
    // for minutes.
    final recoverySince = _recoverySinceMs[failedVideoId] ??= now;
    final recoveryExpired =
        now - recoverySince > _kRecoveryBudget.inMilliseconds;

    // Bounded same-upload row swap then bounded refresh. Never changes song.
    if (!recoveryExpired && recoveryCount < _kMaxRowSwap) {
      final swapped = _remountRow(failedVideoId);
      if (swapped != null) {
        _lastRecoveryByVideoId[failedVideoId] = recoveryCount + 1;
        if (!_isCurrent(generation)) return;
        await _mountNow(
          swapped,
          _mountGeneration,
          startAt: _currentPlayhead,
        );
        return;
      }
    }

    if (!recoveryExpired && recoveryCount < _kMaxRowSwap + _kMaxRefresh) {
      _lastRecoveryByVideoId[failedVideoId] = recoveryCount + 1;
      _bundle = null;
      // bounded signed-URL refresh via resolver invalidation
      ref.read(playbackBundleResolverProvider).invalidate(failedVideoId);
      final track = _currentTrack;
      if (track != null && !_disposed) {
        await _prefetch(track, _currentVideoId);
        return;
      }
    }

    _failedVideoIds.add(failedVideoId);
    await _failWith(error.toString(), failedVideoId);
  }

  Future<void> _handleAudioTrackFailure(Object error) async {
    // Audio-only failure: sound back to music; picture stays. No remount/refresh.
    _mountedAudio = false;
    _mountedAudioToken = null;
    _soundMode = VideoSoundMode.separate;
    await _releaseAudioOwnership();
    unawaited(
      ref
          .read(videoSoundModeProvider.notifier)
          .setMode(VideoSoundMode.separate),
    );
    _set(_current.copyWith(
        mountedAudio: false, soundMode: VideoSoundMode.separate));
  }

  VideoPlaybackSelection? _remountRow(String videoId) {
    final bundle = _bundle;
    final current = _selection;
    if (bundle == null || current == null) return null;
    final alternates = bundle.alternateVideoRows(
      current.video,
      maxHeight: _effectiveMaxHeight,
    );
    if (alternates.isEmpty) return null;
    final next = alternates.first;
    final audio = _soundMode == VideoSoundMode.sameSource
        ? (bundle
            .alternateAudioRows(current.audio ?? current.video)
            .followedBy(bundle.audioRows)
            .firstOrNull)
        : current.audio;
    _selection = current.copyWith(video: next, audio: audio);
    return _selection;
  }

  Future<void> recoverStalledPicture() => _recoverStalledPicture();

  Future<void> _recoverStalledPicture() async {
    final current = _selection;
    final videoId = _lastSourceId ?? _currentVideoId;
    if (current == null) return;
    final swapped = _remountRow(videoId);
    if (swapped != null) {
      await _mountNow(swapped, _mountGeneration, startAt: _currentPlayhead);
      return;
    }
    await _handleOpenFailure(
        StateError('stalled picture'), videoId, _mountGeneration);
  }

  Future<void> _endWithoutPicture(String reason, String videoId) async {
    AppLogger.logEvent(
      '[video] no picture: $reason (track=$_currentTrackId, video=$videoId)',
    );
    _selection = null;
    _mountedAudio = false;
    await _releaseAudioOwnership();
    await _host.stop();
    _scheduleIdleDispose();
    _set(_current.copyWith(
      videoId: videoId,
      status: VideoSessionStatus.unsupported,
      clearSelection: true,
      clearHeldFrame: true,
      pictureActive: false,
      mountedAudio: false,
      error: reason,
      stage: VideoStage.none,
    ));
  }

  Future<void> _failWith(String error, String videoId) async {
    AppLogger.logEvent(
      '[video] failed: $error (track=$_currentTrackId, video=$videoId)',
    );
    _selection = null;
    _mountedAudio = false;
    await _releaseAudioOwnership();
    await _host.stop();
    _scheduleIdleDispose();
    _set(_current.copyWith(
      videoId: videoId,
      status: VideoSessionStatus.failed,
      clearSelection: true,
      clearHeldFrame: true,
      pictureActive: false,
      mountedAudio: false,
      error: error,
      stage: VideoStage.none,
    ));
  }

  /// The picture-height ceiling this session may pick: the user's quality
  /// preference, lowered by the theme's `layout.player.videoMaxHeight` when
  /// the surface asked for one (0 means "auto").
  int get _effectiveMaxHeight => _capMaxHeight(ref.read(videoQualityProvider));

  int _capMaxHeight(int requested) {
    final cap = _requestedMaxHeight;
    if (cap == null || cap <= 0) return requested;
    if (requested <= 0) return cap;
    return math.min(requested, cap);
  }

  bool get _surfaceWantsVideo {
    if (!ref.read(videoSurfaceVisibleProvider)) return false;
    final theme = ref.read(effectiveThemeDefinitionProvider);
    return theme?.layout.player.showVideo ?? true;
  }

  bool get _holdsMountedMedia =>
      _selection != null ||
      _mountInFlight ||
      _prefetchInflight ||
      _requestedPrefetch != null ||
      _pendingMount != null ||
      _validationInflight;

  void _scheduleIdleDispose() {
    _idleTimer?.cancel();
    if (_disposed) return;
    _idleTimer = Timer(videoIdleDisposeDelay, _releaseIdlePlayer);
  }

  void _cancelIdleDispose() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  Future<void> _releaseIdlePlayer() async {
    if (_disposed) return;
    if (_holdsMountedMedia) {
      _scheduleIdleDispose();
      return;
    }
    await _host.releaseIdlePlayer();
  }

  Future<void> releaseIdlePlayer() => _releaseIdlePlayer();

  void _clearPerSessionMaps() {
    _failedVideoIds.clear();
    _lastRecoveryByVideoId.clear();
    _recoverySinceMs.clear();
    _lastSourceId = null;
  }

  void _resetSessionState({required String keepVideoId}) {
    _mountGeneration++;
    _mountedAudio = false;
    _mountedVideoToken = null;
    _mountedAudioToken = null;
    _failedVideoIds.clear();
    _lastRecoveryByVideoId.clear();
    _recoverySinceMs.clear();
    _lastSourceId = null;
    _selection = null;
    _bundle = null;
    _muted = false;
    _surfaceMuted = false;
  }

  void _set(VideoSessionState s) {
    state = AsyncValue.data(s);
  }
}

final videoPlaybackProvider =
    AsyncNotifierProvider<VideoSessionNotifier, VideoSessionState>(
  VideoSessionNotifier.new,
);

/// One lookup request. [raw] opens a real YouTube id without the ranked
/// remap; [force] is an explicit user action that must work even when the
/// inline surface preference is off.
class _PrefetchRequest {
  final SpotubeTrackObject? track;
  final String videoId;
  final bool raw;
  final bool force;

  const _PrefetchRequest(
    this.track,
    this.videoId, {
    this.raw = false,
    this.force = false,
  });
}

class _PendingMount {
  final VideoPlaybackSelection selection;
  final int generation;
  final Duration? startAt;

  const _PendingMount(this.selection, this.generation, this.startAt);
}

/// Control flow: a newer request replaced the attempt that threw this.
class _PrefetchSuperseded implements Exception {
  const _PrefetchSuperseded();
}

/// The ranked lookup finished honestly with no provable same-song video.
class _NoPlayableVideo implements Exception {
  final String reason;

  const _NoPlayableVideo(this.reason);

  @override
  String toString() => reason;
}

extension _FirstOrNullExt<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
