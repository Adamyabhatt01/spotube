// The sidebar pins its footer to the bottom of the window and reserves space
// there. The bottom player is laid out IN FLOW in both dock modes, so it
// never overlays the sidebar: with a visible bar the reservation is a small
// pad, and only the `PlayerOverlay` fallback (narrow layouts, no in-flow bar)
// needs the historic estimate. The `PlayerOverlay` case is built from
// paddings, icons and text that all follow `theme.scaling` — the old
// `Gap(130)` / `Gap(65)` literals did not, so a scaled-up theme slid the
// profile row underneath the player. The scaling-1.5 case is the one that used
// to fail.
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/l10n/generated/app_localizations.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/modules/root/sidebar/sidebar.dart';

const probeKey = ValueKey('pinned');

/// Pumps the shell at [width] with a footer of [footerHeight] and reports what
/// the sidebar derives: the reservation itself, and where a row pinned above it
/// ends up, as a distance from the window's bottom edge. The scaffold footer
/// stands in for the sliding `PlayerOverlay`, which the clearance no longer
/// depends on; it is kept so `fromBottom` can be checked against it.
Future<({double clearance, double fromBottom})> _measureShell(
  WidgetTester tester, {
  required double width,
  required double footerHeight,
  double scaling = 1,
  bool playerVisible = true,
  ThemeLayout layout = const ThemeLayout(),
}) async {
  const windowHeight = 1000.0;
  tester.view.physicalSize = Size(width, windowHeight);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  var clearance = 0.0;
  await tester.pumpWidget(
    ShadcnApp(
      scaling: AdaptiveScaling(scaling),
      localizationsDelegates: const [AppLocalizations.delegate],
      home: Scaffold(
        floatingFooter: true,
        footers: [
          SizedBox(height: footerHeight, width: double.infinity),
        ],
        child: AppLayout(
          layout: layout,
          child: Builder(
            builder: (context) {
              clearance = sidebarBottomClearanceOf(context,
                  playerVisible: playerVisible);
              return Column(
                children: [
                  const Expanded(child: SizedBox.shrink()),
                  const SizedBox(key: probeKey, width: 1, height: 1),
                  Gap(clearance),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
  // The app theme is animated, so the scaled theme is only in place once the
  // transition has run; reading earlier sees scaling 1.
  await tester.pump(const Duration(seconds: 1));

  return (
    clearance: clearance,
    fromBottom: windowHeight - tester.getRect(find.byKey(probeKey)).bottom,
  );
}

void main() {
  group('sidebarBottomClearanceOf', () {
    testWidgets('is a small pad whenever the in-flow bar is shown',
        (tester) async {
      for (final width in [700.0, 1800.0]) {
        for (final scaling in [1.0, 1.5]) {
          final seen = await _measureShell(
            tester,
            width: width,
            footerHeight: 130,
            scaling: scaling,
          );

          expect(seen.clearance, 12 * scaling,
              reason: '$width at $scaling');
          expect(seen.fromBottom, greaterThanOrEqualTo(seen.clearance),
              reason: '$width at $scaling');
          expect(tester.takeException(), isNull, reason: '$width at $scaling');
        }
      }
    });

    testWidgets('scales the overlay case when no bar is shown',
        (tester) async {
      for (final (scaling, expected) in [
        (1.0, 65.0),
        (1.5, 97.5),
        (2.0, 130.0)
      ]) {
        final seen = await _measureShell(
          tester,
          width: 700,
          footerHeight: 0,
          scaling: scaling,
          playerVisible: false,
        );

        expect(seen.clearance, expected, reason: 'scaling $scaling');
        expect(seen.fromBottom, greaterThanOrEqualTo(expected),
            reason: 'scaling $scaling');
        expect(tester.takeException(), isNull, reason: 'scaling $scaling');
      }
    });

    testWidgets('is the same for a labelled nav and an icon-only rail',
        (tester) async {
      // The settings row has to stay reachable in a rail-width sidebar exactly
      // as much as in a wide one. Tying the reservation to the nav shape is how
      // the button ended up under the player once already.
      for (final width in [908.0, 1400.0]) {
        for (final scaling in [1.0, 1.5]) {
          final labels = await _measureShell(
            tester,
            width: width,
            footerHeight: 130,
            scaling: scaling,
          );
          final rail = await _measureShell(
            tester,
            width: width,
            footerHeight: 130,
            scaling: scaling,
            layout: const ThemeLayout(nav: ThemeNav.rail),
          );

          expect(rail.clearance, labels.clearance,
              reason: '$width at $scaling');
          expect(tester.takeException(), isNull, reason: '$width at $scaling');
        }
      }
    });
  });

  group('sidebarClearance', () {
    test('in-flow bar collapses to a small pad', () {
      for (final lgAndUp in [true, false]) {
        for (final progressBelow in [true, false]) {
          expect(
            sidebarClearance(
              lgAndUp: lgAndUp,
              playerVisible: true,
              progressBelow: progressBelow,
              scaling: 1,
            ),
            12,
          );
        }
      }
      // The pad follows `theme.scaling`.
      expect(
        sidebarClearance(
          lgAndUp: true,
          playerVisible: true,
          progressBelow: false,
          scaling: 1.5,
        ),
        18,
      );
    });

    test('no bar keeps the historic reservation', () {
      // Narrow/overlay.
      expect(
        sidebarClearance(
          lgAndUp: false,
          playerVisible: false,
          progressBelow: false,
          scaling: 1,
        ),
        65,
      );
      // lgAndUp desktop.
      expect(
        sidebarClearance(
          lgAndUp: true,
          playerVisible: false,
          progressBelow: false,
          scaling: 1,
        ),
        130,
      );
      // Scaling multiplies.
      expect(
        sidebarClearance(
          lgAndUp: true,
          playerVisible: false,
          progressBelow: false,
          scaling: 2,
        ),
        260,
      );
    });

    test('`progress: below` adds a seek line only without an in-flow bar', () {
      // With a visible in-flow bar the seek line is inside it; nothing grows.
      expect(
        sidebarClearance(
          lgAndUp: true,
          playerVisible: true,
          progressBelow: true,
          scaling: 1,
        ),
        12,
      );
      // `progress: below` only adds a line when there is a bar to hang it on;
      // the narrow layouts get a floating overlay that takes no space at all.
      expect(
        sidebarClearance(
          lgAndUp: true,
          playerVisible: false,
          progressBelow: true,
          scaling: 1,
        ),
        130 + 12,
      );
      expect(
        sidebarClearance(
          lgAndUp: false,
          playerVisible: false,
          progressBelow: true,
          scaling: 1,
        ),
        65 + 12,
      );
    });
  });
}
