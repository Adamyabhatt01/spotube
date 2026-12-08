// `playerVisualizer` renders a live spectrum BEHIND the bar's controls, only
// when real FFT frames are arriving; off/unavailable renders nothing and
// never listens, so no capture runs. Controls sit on top (`Stack` order in
// `BottomPlayer`), which this checks structurally for the visualizer layer.
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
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
  _cellStylesPaintOnlyLitCells();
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

/// Counts painted (non-transparent) pixels for one cell-grid style.
Future<int> _paintedPixels(
  WidgetTester tester,
  VisualizerStyle style,
  List<double> bands,
) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    ShadcnApp(
      home: Scaffold(
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 300,
              height: 80,
              child: AudioVisualizer(
                bands: bands,
                color: const Color(0xFF8A5CF6),
                track: const Color(0x00000000),
                style: style,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await tester.runAsync(() => boundary.toImage());
  final data = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  final bytes = data!.buffer.asUint8List();
  var painted = 0;
  for (var i = 3; i < bytes.length; i += 4) {
    if (bytes[i] != 0) painted++;
  }
  return painted;
}

void _cellStylesPaintOnlyLitCells() {
  // `blocks`/`dots` used to paint a full unlit matrix first, so the panel was
  // already visible at silence and music only changed its colour. Pin the
  // intended behaviour: silence paints nothing, real bands paint cells.
  testWidgets('cell styles grow with the music instead of a dim matrix',
      (tester) async {
    const bands = [0.9, 0.7, 0.9, 0.6, 0.8, 0.5, 0.9, 0.7];
    for (final style in [
      VisualizerStyle.blocks,
      VisualizerStyle.dots,
      VisualizerStyle.peakLadder,
      VisualizerStyle.ribbon,
      VisualizerStyle.skyline,
      VisualizerStyle.strings,
      VisualizerStyle.spectrogram,
      VisualizerStyle.meters,
      VisualizerStyle.diamonds,
      VisualizerStyle.aurora,
    ]) {
      expect(
        await _paintedPixels(tester, style, const []),
        0,
        reason: '$style must be blank at silence',
      );
      expect(
        await _paintedPixels(tester, style, bands),
        greaterThan(0),
        reason: '$style must paint cells for real bands',
      );
    }
  });
}
