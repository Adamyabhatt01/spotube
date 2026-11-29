// Regression test: the bottom bar renders identically in both player docks.
//
// `PlayerDock.fullWidth` and `PlayerDock.docked` are both laid out IN FLOW on
// the same ground; the only difference is bar width. A translucent bar reads
// `card@opacity` over whatever is painted behind it, so this asserts the
// bar's own rendered pixels are identical in the two shapes, not merely that
// framing differs. (Before, full width floated a scaffold footer over live
// page content, which showed through the translucent bar.)
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

const _ground = Color(0xFF141416);
const _panel = Color(0xFF121215);
const _side = Color(0xFF202024);
const _barFill = Color(0xFF2E2E33);
const _barKey = ValueKey('bar');

/// Captures the PNG flutter_test hands the golden comparator instead of
/// comparing it to a file on disk.
class _CaptureComparator extends GoldenFileComparator {
  Uint8List? lastPng;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    lastPng = imageBytes;
    return true;
  }

  @override
  Future<void> update(Uri golden, Uint8List imageBytes) async {}

  @override
  Uri getTestUri(Uri key, int? version) => key;
}

Widget _scaffold({required bool docked, required Widget bar}) {
  const sidebar = SizedBox(width: 180, child: ColoredBox(color: _side));
  const content = ColoredBox(color: _panel, child: SizedBox.expand());
  return ShadcnApp(
    home: Scaffold(
      backgroundColor: _ground,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: _panel,
            child: docked
                // Docked: sidebar runs full height; bar under content only.
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      sidebar,
                      const VerticalDivider(),
                      Expanded(
                        child: Column(
                          children: [const Expanded(child: content), bar],
                        ),
                      ),
                    ],
                  )
                // Full width: bar in flow under sidebar + content, on the
                // same panel ground, spanning the whole shell.
                : Column(
                    children: [
                      const Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            sidebar,
                            VerticalDivider(),
                            Expanded(child: content),
                          ],
                        ),
                      ),
                      bar,
                    ],
                  ),
          ),
        ),
      ),
    ),
  );
}

Widget _bar() => const SurfaceCard(
      key: _barKey,
      borderRadius: BorderRadius.zero,
      filled: true,
      fillColor: _barFill,
      surfaceOpacity: 0.8,
      surfaceBlur: 10,
      child: SizedBox(height: 64, width: double.infinity),
    );

/// Renders [scaffold], captures the full scene, and samples the pixel at the
/// centre of the bar (never its border, never the framing around it).
Future<List<int>> _sampleBarCenter(
  WidgetTester tester,
  _CaptureComparator comparator,
  Widget scaffold,
) async {
  await tester.pumpWidget(scaffold);
  await tester.pump(const Duration(seconds: 1));
  comparator.lastPng = null;
  await expectLater(
    find.byType(Scaffold),
    matchesGoldenFile('unused_capture.png'),
  );
  final png = comparator.lastPng;
  expect(png, isNotNull);

  final rect = tester.getRect(find.byKey(_barKey));
  final center = rect.center;
  late List<int> sample;
  await tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(png!);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final byteData =
        await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final px = byteData!.buffer.asUint8List();
    final offset = ((center.dy.floor() * image.width) + center.dx.floor()) * 4;
    sample = [px[offset], px[offset + 1], px[offset + 2], px[offset + 3]];
    image.dispose();
  });
  return sample;
}

void main() {
  testWidgets('bar pixels are identical in full-width and docked docks',
      (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final comparator = _CaptureComparator();
    final previous = goldenFileComparator;
    goldenFileComparator = comparator;
    addTearDown(() => goldenFileComparator = previous);

    final fullWidth = await _sampleBarCenter(
      tester,
      comparator,
      _scaffold(docked: false, bar: _bar()),
    );
    final docked = await _sampleBarCenter(
      tester,
      comparator,
      _scaffold(docked: true, bar: _bar()),
    );

    expect(fullWidth, docked);
    // And the bar actually reads as its fill over `panel`, not the ground.
    expect(fullWidth, isNot([0x14, 0x14, 0x16, 0xFF]));
    expect(tester.takeException(), isNull);
  });
}
