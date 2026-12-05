import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotube/services/kv_store/kv_store.dart';

class VideoSurfaceVisibleNotifier extends Notifier<bool> {
  @override
  bool build() => KVStoreService.videoSurfaceVisible;

  Future<void> set(bool value) async {
    state = value;
    await KVStoreService.setVideoSurfaceVisible(value);
  }
}

final videoSurfaceVisibleProvider =
    NotifierProvider<VideoSurfaceVisibleNotifier, bool>(
  VideoSurfaceVisibleNotifier.new,
);
