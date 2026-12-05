// Measures where a Positioned.fill visualizer actually lands inside SurfaceCard.
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

void main() {
  testWidgets('visualizer layer vs SurfaceCard bounds', (tester) async {
    final cardKey = GlobalKey();
    final visKey = GlobalKey();
    await tester.pumpWidget(
      ShadcnApp(
        home: Scaffold(
          child: Center(
            child: SizedBox(
              width: 600,
              height: 64,
              child: SurfaceCard(
                key: cardKey,
                padding: EdgeInsets.zero,
                borderRadius: BorderRadius.zero,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                          key: visKey, child: const SizedBox.expand()),
                    ),
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: SizedBox(height: 40, width: double.infinity),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final card = tester.getRect(find.byKey(cardKey));
    final vis = tester.getRect(find.byKey(visKey));
    // ignore: avoid_print
    print(
        'CARD=$card VIS=$vis bottom-gap=${card.bottom - vis.bottom} top-gap=${vis.top - card.top}');
    expect(tester.takeException(), isNull);
  });
}
