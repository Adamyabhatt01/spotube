import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';
import 'package:spotube/services/youtube_engine/engine_factory.dart';
import 'package:spotube/services/youtube_engine/youtube_explode_engine.dart';

final youtubeEngineProvider = Provider((ref) {
  final engineMode = ref.watch(
    userPreferencesProvider.select((value) => value.youtubeClientEngine),
  );

  // A persisted engine can be unavailable on this platform (iOS has no
  // yt-dlp, web has no yt-extract): fall back to the one engine every
  // platform can run instead of handing out a backend that cannot start.
  if (engineMode.isAvailableForPlatform()) {
    return buildYouTubeEngine(engineMode);
  }
  return YouTubeExplodeEngine();
});
