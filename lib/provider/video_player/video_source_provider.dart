import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotube/services/video_player/playback_bundle_resolver.dart';
import 'package:spotube/services/video_player/video_source_resolver.dart';

final videoSourceCacheProvider =
    Provider<VideoSourceCache>((ref) => VideoSourceCache());

final videoSourceResolverProvider = Provider<VideoSourceResolver>(
  (ref) => VideoSourceResolver(cache: ref.watch(videoSourceCacheProvider)),
);

final playbackBundleResolverProvider =
    Provider<PlaybackBundleResolver>((ref) => PlaybackBundleResolver());
