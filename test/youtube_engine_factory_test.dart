// `yt-extract` as a selectable engine: the enum, its platform availability
// and the one factory every construction path goes through.

import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/services/youtube_engine/engine_factory.dart';
import 'package:spotube/services/youtube_engine/newpipe_engine.dart';
import 'package:spotube/services/youtube_engine/youtube_explode_engine.dart';
import 'package:spotube/services/youtube_engine/yt_dlp_engine.dart';
import 'package:spotube/services/youtube_engine/yt_extract_engine.dart';
import 'package:spotube/services/youtube_engine/yt_extract_native_engine.dart';

void main() {
  test('yt-extract is one engine option with a stable label', () {
    expect(YoutubeClientEngine.ytExtract.label, 'yt-extract');
    // The label is the persisted identifier in sourcePriority, so it must be
    // unique across engines.
    expect(
      YoutubeClientEngine.values.where((e) => e.label == 'yt-extract'),
      hasLength(1),
    );
  });

  test('availability mirrors the engines that can actually start', () {
    expect(
      YoutubeClientEngine.ytExtract.isAvailableForPlatform(),
      YtExtractNativeEngine.isSupported ||
          YtExtractEngine.isAvailableForPlatform,
    );
  });

  test('every engine mode maps to its backend', () {
    expect(
      buildYouTubeEngine(YoutubeClientEngine.newPipe),
      isA<NewPipeEngine>(),
    );
    expect(
      buildYouTubeEngine(YoutubeClientEngine.ytDlp),
      isA<YtDlpEngine>(),
    );
    expect(
      buildYouTubeEngine(YoutubeClientEngine.youtubeExplode),
      isA<YouTubeExplodeEngine>(),
    );

    final extract = buildYouTubeEngine(YoutubeClientEngine.ytExtract);
    if (YtExtractNativeEngine.isSupported) {
      expect(extract, isA<YtExtractNativeEngine>());
    } else {
      expect(extract, isA<YtExtractEngine>());
    }
  });
}
