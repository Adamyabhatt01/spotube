import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotube/provider/video_player/video_session_state.dart';
import 'package:spotube/services/kv_store/kv_store.dart';

class VideoSoundModeNotifier extends Notifier<VideoSoundMode> {
  @override
  VideoSoundMode build() {
    return KVStoreService.videoSoundMode == 'sameSource'
        ? VideoSoundMode.sameSource
        : VideoSoundMode.separate;
  }

  Future<void> setMode(VideoSoundMode mode) async {
    state = mode;
    await KVStoreService.setVideoSoundMode(
      mode == VideoSoundMode.sameSource ? 'sameSource' : 'separate',
    );
  }
}

final videoSoundModeProvider =
    NotifierProvider<VideoSoundModeNotifier, VideoSoundMode>(
  VideoSoundModeNotifier.new,
);
