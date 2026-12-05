import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/modules/player/video/video_controls.dart';

void main() {
  Widget buildBar({
    bool playing = false,
    Duration position = const Duration(seconds: 30),
    Duration duration = const Duration(minutes: 2),
    double volume = 0.5,
    bool videoAudio = false,
    bool canToggleSound = true,
    int quality = 0,
    int? currentHeight = 720,
    List<int> qualityOptions = const <int>[720, 360],
    VoidCallback? onTogglePlayPause,
    ValueChanged<Duration>? onSeek,
    ValueChanged<double>? onVolumeChanged,
    VoidCallback? onToggleMute,
    VoidCallback? onToggleSoundMode,
    ValueChanged<int>? onQualitySelected,
    ValueChanged<bool>? onMenuVisibilityChanged,
  }) {
    return MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Align(
          alignment: Alignment.bottomCenter,
          child: VideoControlsBar(
            playing: playing,
            position: position,
            duration: duration,
            volume: volume,
            videoAudio: videoAudio,
            canToggleSound: canToggleSound,
            quality: quality,
            currentHeight: currentHeight,
            qualityOptions: qualityOptions,
            onTogglePlayPause: onTogglePlayPause ?? () {},
            onSeek: onSeek ?? (_) {},
            onVolumeChanged: onVolumeChanged ?? (_) {},
            onToggleMute: onToggleMute ?? () {},
            onToggleSoundMode: onToggleSoundMode ?? () {},
            onQualitySelected: onQualitySelected ?? (_) {},
            onMenuVisibilityChanged: onMenuVisibilityChanged ?? (_) {},
          ),
        ),
      ),
    );
  }

  testWidgets('shows elapsed time, duration and a play button', (tester) async {
    var toggled = false;
    await tester.pumpWidget(buildBar(onTogglePlayPause: () => toggled = true));

    expect(find.text('00:30'), findsOneWidget);
    expect(find.text('02:00'), findsOneWidget);
    expect(find.byIcon(SpotubeIcons.play), findsOneWidget);

    await tester.tap(find.byIcon(SpotubeIcons.play));
    expect(toggled, isTrue);
  });

  testWidgets('seek and volume sliders report their values', (tester) async {
    Duration? seeked;
    double? changedVolume;
    await tester.pumpWidget(buildBar(
      onSeek: (value) => seeked = value,
      onVolumeChanged: (value) => changedVolume = value,
    ));

    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders, hasLength(2));

    sliders.first.onChanged!(60000);
    await tester.pump();
    sliders.first.onChangeEnd!(60000);
    expect(seeked, const Duration(minutes: 1));

    sliders.last.onChanged!(0.25);
    expect(changedVolume, 0.25);
  });

  testWidgets('audio source toggle reports the current source', (tester) async {
    var toggled = 0;
    await tester.pumpWidget(buildBar(onToggleSoundMode: () => toggled++));

    expect(find.text('Music'), findsOneWidget);
    await tester.tap(find.text('Music'));
    expect(toggled, 1);
  });

  testWidgets('audio source toggle is disabled without a video audio track',
      (tester) async {
    var toggled = 0;
    await tester.pumpWidget(buildBar(
      canToggleSound: false,
      onToggleSoundMode: () => toggled++,
    ));

    await tester.tap(find.text('Music'));
    expect(toggled, 0);
  });

  testWidgets('quality menu lists Auto and the available heights',
      (tester) async {
    int? selected;
    bool? menuOpen;
    await tester.pumpWidget(buildBar(
      onQualitySelected: (value) => selected = value,
      onMenuVisibilityChanged: (value) => menuOpen = value,
    ));

    await tester.tap(find.byIcon(SpotubeIcons.audioQuality));
    await tester.pumpAndSettle();

    expect(menuOpen, isTrue);
    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('720p'), findsOneWidget);
    expect(find.text('360p'), findsOneWidget);

    await tester.tap(find.text('360p'));
    await tester.pumpAndSettle();

    expect(selected, 360);
    expect(menuOpen, isFalse);
  });
}
