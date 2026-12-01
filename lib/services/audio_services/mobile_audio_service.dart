import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:spotube/services/audio_player/audio_player_port.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:spotube/services/audio_player/playback_state.dart';
import 'package:spotube/services/audio_services/car_browse.dart';
import 'package:spotube/services/audio_services/car_queue_window.dart';
import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/utils/platform.dart';

class MobileAudioService extends BaseAudioHandler {
  AudioSession? session;
  final Future<void> Function() _onStop;
  final AudioPlayerPort _player;

  /// Android Auto / Android Automotive media-browser surface. `null` on
  /// builds/tests without a car: the handler then reports an empty browse
  /// tree, which is what `BaseAudioHandler` did anyway.
  final CarBrowseDelegate? carBrowse;

  /// Currently published queue window (see `car_queue_window.dart`).
  CarQueueWindow _queueWindow = const CarQueueWindow(start: 0, end: 0);

  /// App-queue index currently playing, `-1` when nothing is.
  int _queueCurrentIndex = -1;

  MobileAudioService(this._onStop, this._player, {this.carBrowse}) {
    AudioSession.instance.then((s) {
      session = s;
      session?.configure(const AudioSessionConfiguration.music());

      bool wasPausedByBeginEvent = false;

      s.interruptionEventStream.listen((event) async {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              await _player.setVolume(0.5);
              break;
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              {
                wasPausedByBeginEvent = _player.isPlaying;
                await _player.pause();
                break;
              }
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              await _player.setVolume(1.0);
              break;
            case AudioInterruptionType.pause when wasPausedByBeginEvent:
            case AudioInterruptionType.unknown when wasPausedByBeginEvent:
              await _player.resume();
              wasPausedByBeginEvent = false;
              break;
            default:
              break;
          }
        }
      });

      s.becomingNoisyEventStream.listen((_) {
        _player.pause();
      });
    });
    _player.playerStateStream.listen((state) async {
      if (state == AudioPlaybackState.playing) {
        await session?.setActive(true);
      }
      playbackState.add(await _transformEvent());
    });

    _player.positionTickStream.listen((pos) async {
      // Shared whole-second ticks (see PositionTicker); the state-change
      // handler above stays unthrottled.
      playbackState.add(await _transformEvent());
    });
    _player.bufferedPositionStream
        // Buffer time moves several times a second while streaming; a
        // notification-bar refresh one second later is indistinguishable, and
        // each unthrottled event here is a full platform-channel state object.
        .map((pos) => pos.inSeconds)
        .distinct()
        .listen((pos) async {
      playbackState.add(await _transformEvent());
    });
  }

  void addItem(MediaItem item) {
    session?.setActive(true);
    mediaItem.add(item);
  }

  // ------------------------------------------------------------ car browse

  /// Publish a rebuilt queue window and re-push playback state.
  ///
  /// Called by the provider layer whenever the queue window needs
  /// rebuilding; `queue` is what Android Auto renders as "Up next" and what
  /// `skipToQueueItem` indices refer to.
  Future<void> syncCarQueue({
    required List<MediaItem> window,
    required CarQueueWindow queueWindow,
    required int currentIndex,
  }) async {
    _queueWindow = queueWindow;
    _queueCurrentIndex = currentIndex;
    queue.add(window);
    playbackState.add(await _transformEvent());
  }

  /// Update the playing index without rebuilding the published window.
  Future<void> syncCarQueueIndex(int currentIndex) async {
    if (_queueCurrentIndex == currentIndex) return;
    _queueCurrentIndex = currentIndex;
    playbackState.add(await _transformEvent());
  }

  /// Currently published window (for tests).
  CarQueueWindow get queueWindow => _queueWindow;

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    final carBrowse = this.carBrowse;
    if (carBrowse == null) return const [];
    try {
      return await carBrowse.getChildren(parentMediaId, options);
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.getChildren($parentMediaId)');
      return const [];
    }
  }

  @override
  Future<MediaItem?> getMediaItem(String mediaId) async {
    final carBrowse = this.carBrowse;
    if (carBrowse == null) return null;
    try {
      return await carBrowse.getMediaItem(mediaId);
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.getMediaItem($mediaId)');
      return null;
    }
  }

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final carBrowse = this.carBrowse;
    if (carBrowse == null) return const [];
    try {
      return await carBrowse.search(query, extras);
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.search($query)');
      return const [];
    }
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    final carBrowse = this.carBrowse;
    if (carBrowse == null) return;
    try {
      await carBrowse.playFromMediaId(mediaId, extras);
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.playFromMediaId($mediaId)');
    }
  }

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final carBrowse = this.carBrowse;
    if (carBrowse == null) return;
    try {
      await carBrowse.playFromSearch(query, extras);
    } catch (e, stack) {
      AppLogger.reportError(e, stack, 'car.playFromSearch($query)');
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    final appIndex = _queueWindow.appIndexFor(index);
    if (appIndex == null) return;
    await _player.jumpTo(appIndex);
    await _player.resume();
  }

  // ------------------------------------------------------------- transport

  @override
  Future<void> play() => _player.resume();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    await super.setShuffleMode(shuffleMode);

    _player.setShuffle(shuffleMode == AudioServiceShuffleMode.all);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    super.setRepeatMode(repeatMode);
    _player.setLoopMode(switch (repeatMode) {
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group =>
        PlaylistMode.loop,
      AudioServiceRepeatMode.one => PlaylistMode.single,
      _ => PlaylistMode.none,
    });
  }

  @override
  Future<void> stop() async {
    await _onStop();
  }

  @override
  Future<void> skipToNext() async {
    await _player.skipToNext();
    await super.skipToNext();
  }

  @override
  Future<void> skipToPrevious() async {
    await _player.skipToPrevious();
    await super.skipToPrevious();
  }

  @override
  Future<void> onTaskRemoved() async {
    // A car (or headset, or widget) keeps its media session while the user
    // swipes the app out of recents; killing the process would stop the
    // music and disconnect it. Only release when nothing is playing.
    if (_player.isPlaying) return;
    if (kIsAndroid) exit(0);
  }

  Future<PlaybackState> _transformEvent() async {
    try {
      return PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          _player.isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: {
          MediaAction.seek,
        },
        androidCompactActionIndices: const [0, 1, 2],
        playing: _player.isPlaying,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        shuffleMode: _player.isShuffled == true
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (_player.loopMode) {
          PlaylistMode.loop => AudioServiceRepeatMode.all,
          PlaylistMode.single => AudioServiceRepeatMode.one,
          _ => AudioServiceRepeatMode.none,
        },
        processingState: _player.isBuffering
            ? AudioProcessingState.loading
            : AudioProcessingState.ready,
        queueIndex: _queueWindow.nativeIndexFor(_queueCurrentIndex),
      );
    } catch (e, stack) {
      AppLogger.reportError(e, stack);
      rethrow;
    }
  }
}
