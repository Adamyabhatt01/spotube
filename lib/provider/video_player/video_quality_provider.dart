import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotube/services/kv_store/kv_store.dart';

/// Requested picture height for the fullscreen video. `0` = Auto.
///
/// The session listens to this and re-mounts the already-resolved upload at the
/// chosen row; it never re-runs the ranked search.
class VideoQualityNotifier extends Notifier<int> {
  @override
  int build() => KVStoreService.videoQuality;

  Future<void> setQuality(int height) async {
    final value = height <= 0 ? 0 : height.clamp(144, 2160);
    state = value;
    await KVStoreService.setVideoQuality(value);
  }
}

final videoQualityProvider =
    NotifierProvider<VideoQualityNotifier, int>(VideoQualityNotifier.new);
