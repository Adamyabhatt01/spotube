import 'package:audio_service/audio_service.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/env.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/services/audio_player/audio_player_port.dart';
import 'package:spotube/services/audio_services/car_browse.dart';
import 'package:spotube/services/audio_services/car_queue_window.dart';
import 'package:spotube/services/audio_services/mobile_audio_service.dart';
import 'package:spotube/services/audio_services/track_media_item.dart';
import 'package:spotube/services/audio_services/windows_audio_service.dart';
import 'package:spotube/utils/platform.dart';

class AudioServices with WidgetsBindingObserver {
  final MobileAudioService? mobile;
  final WindowsAudioService? smtc;
  final AudioPlayerPort player;

  AudioServices(this.mobile, this.smtc, this.player) {
    WidgetsBinding.instance.addObserver(this);
  }

  /// [onStop] clears the queue and stops playback; the providers own that
  /// state, so the service layer receives it as a callback. [player] is the
  /// same port the providers use, injected instead of read from a global.
  /// [carBrowse] is the Android Auto media-browser adapter, implemented in
  /// the provider layer (see `CarBrowseDelegate`).
  static Future<AudioServices> create(
    Future<void> Function() onStop,
    AudioPlayerPort player, {
    CarBrowseDelegate? carBrowse,
  }) async {
    final mobile = kIsMobile || kIsMacOS || kIsLinux
        ? await AudioService.init(
            builder: () =>
                MobileAudioService(onStop, player, carBrowse: carBrowse),
            config: AudioServiceConfig(
              androidNotificationChannelId: switch ((
                kIsLinux,
                Env.releaseChannel
              )) {
                (true, _) => "spotube",
                (_, ReleaseChannel.stable) => "oss.krtirtho.spotube",
                (_, ReleaseChannel.nightly) => "oss.krtirtho.spotube.nightly",
              },
              androidNotificationChannelName: 'Spotube',
              androidNotificationOngoing: false,
              androidStopForegroundOnPause: false,
              androidNotificationChannelDescription: "Spotube Media Controls",
            ),
          )
        : null;
    final smtc = kIsWindows ? WindowsAudioService(onStop, player) : null;

    return AudioServices(mobile, smtc, player);
  }

  Future<void> addTrack(SpotubeTrackObject track) async {
    await smtc?.addTrack(track);
    mobile?.addItem(trackToMediaItem(track));
  }

  /// Publish the queue window to the platform media session.
  Future<void> syncCarQueue({
    required List<MediaItem> window,
    required CarQueueWindow queueWindow,
    required int currentIndex,
  }) async {
    await mobile?.syncCarQueue(
      window: window,
      queueWindow: queueWindow,
      currentIndex: currentIndex,
    );
  }

  /// Update `PlaybackState.queueIndex` without rebuilding the window.
  Future<void> syncCarQueueIndex(int currentIndex) async {
    await mobile?.syncCarQueueIndex(currentIndex);
  }

  void activateSession() {
    mobile?.session?.setActive(true);
  }

  void deactivateSession() {
    mobile?.session?.setActive(false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.detached:
        deactivateSession();
        player.pause();
        break;
      default:
        break;
    }
  }

  void dispose() {
    smtc?.dispose();
    WidgetsBinding.instance.removeObserver(this);
  }
}
