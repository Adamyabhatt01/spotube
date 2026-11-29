// `playerVisualizer` renders a live spectrum BEHIND the bar's controls, only
// when real FFT frames are arriving; off/unavailable renders nothing and
// never listens, so no capture runs. Controls sit on top (`Stack` order in
// `BottomPlayer`), which this checks structurally for the visualizer layer.
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/components/audio_visualizer.dart';
import 'package:spotube/models/visualizer_style.dart';
import 'package:spotube/modules/root/bottom_player.dart';
import 'package:spotube/provider/audio_visualizer/audio_spectrum_provider.dart';

Widget _wrap(Widget child, List<Override> overrides) {
  return ProviderScope(
    overrides: overrides,
    child: ShadcnApp(home: Scaffold(child: child)),
  );
}

void main() {
  _styleRendering();
  testWidgets('renders nothing when spectrum is unavailable', (tester) async {
    await tester.pumpWidget(_wrap(
      const SizedBox(height: 64, child: BottomBarVisualizer()),
      [
        audioSpectrumProvider.overrideWith(
          (ref) => Stream.value(
            const AudioSpectrumState(status: AudioSpectrumStatus.unavailable),
          ),
        ),
      ],
    ));
    await tester.pump();
    expect(find.byType(AudioVisualizer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders the shared visualizer when live with bands',
      (tester) async {
    await tester.pumpWidget(_wrap(
      const SizedBox(height: 64, child: BottomBarVisualizer()),
      [
        audioSpectrumProvider.overrideWith(
          (ref) => Stream.value(
            const AudioSpectrumState(
              status: AudioSpectrumStatus.live,
              bands: [0.1, 0.5, 1.0, 0.25],
            ),
          ),
        ),
      ],
    ));
    await tester.pump();
    expect(find.byType(AudioVisualizer), findsOneWidget);
    expect(find.byType(IgnorePointer), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders nothing when live but no bands', (tester) async {
    await tester.pumpWidget(_wrap(
      const SizedBox(height: 64, child: BottomBarVisualizer()),
      [
        audioSpectrumProvider.overrideWith(
          (ref) => Stream.value(
            const AudioSpectrumState(status: AudioSpectrumStatus.live),
          ),
        ),
      ],
    ));
    await tester.pump();
    expect(find.byType(AudioVisualizer), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

void _styleRendering() {
  testWidgets('every linear style renders without throwing', (tester) async {
    for (final style in VisualizerStyle.values) {
      await tester.pumpWidget(
        ShadcnApp(
          home: Scaffold(
            child: SizedBox(
              height: 64,
              width: 600,
              child: AudioVisualizer(
                bands: const [0.1, 0.4, 0.9, 0.5, 0.2, 0.7, 0.3, 0.6],
                color: const Color(0xFF8A5CF6),
                track: const Color(0x00000000),
                style: style,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull, reason: 'style $style');
    }
  });
}
