// `playerVisualizer` renders a live spectrum BEHIND the bar's controls, only
// when real FFT frames are arriving; off/unavailable renders nothing and
// never listens, so no capture runs. Controls sit on top (`Stack` order in
// `BottomPlayer`), which this checks structurally for the visualizer layer.
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/components/audio_visualizer.dart';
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
    // Bar-local contrast guard: a paint-only vertical fade, not hit-testing.
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ShaderMask),
        matching: find.byType(AudioVisualizer),
      ),
      findsOneWidget,
    );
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
    expect(find.byType(ShaderMask), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

void _styleRendering() {
  testWidgets('every linear style renders at any surface size', (tester) async {
    const sizes = [
      // Docked bar (small), real full-width bar, wide bar (wide) and Equalizer
      // preview (tall); the cell-grid styles size their columns/rows from the
      // surface.
      Size(600, 64),
      Size(908, 88),
      Size(1600, 72),
      Size(1200, 128),
    ];
    const bands = [0.1, 0.4, 0.9, 0.5, 0.2, 0.7, 0.3, 0.6];
    for (final style in VisualizerStyle.values) {
      for (final size in sizes) {
        for (final values in [bands, const <double>[]]) {
          await tester.pumpWidget(
            ShadcnApp(
              home: Scaffold(
                child: SizedBox(
                  height: size.height,
                  width: size.width,
                  child: AudioVisualizer(
                    bands: values,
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
          expect(
            tester.takeException(),
            isNull,
            reason: 'style $style at $size (silent: ${values.isEmpty})',
          );
        }
      }
    }
  });
}
