// Bottom-bar spectrum fade: typed 0..1 value in 0.1 steps.
//
// 1.0 is the historic mask (0.20 / ~0.55 / 1.0 alpha); 0.0 is a uniform
// mask with no black gradient, like the unmasked Equalizer preview. The
// gradient itself is checked through BottomBarVisualizer.barSpectrumFadeFor.
import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/modules/root/bottom_player.dart';
import 'package:spotube/services/audio_visualizer/visualizer_fade.dart';

void main() {
  group('resolveVisualizerFade', () {
    test('null and malformed values keep the default fade', () {
      expect(resolveVisualizerFade(null), defaultVisualizerFade);
      expect(resolveVisualizerFade(double.nan), defaultVisualizerFade);
      expect(
        resolveVisualizerFade(double.infinity),
        defaultVisualizerFade,
      );
    });

    test('explicit values win, including zero', () {
      expect(resolveVisualizerFade(0), 0.0);
      expect(resolveVisualizerFade(0.4), 0.4);
    });

    test('clamps out-of-range values', () {
      expect(resolveVisualizerFade(9), 1.0);
      expect(resolveVisualizerFade(-1), 0.0);
    });
  });

  group('snapVisualizerFade', () {
    test('snaps to the nearest 0.1 step', () {
      expect(snapVisualizerFade(0), 0.0);
      expect(snapVisualizerFade(0.24), closeTo(0.2, 1e-9));
      expect(snapVisualizerFade(0.26), closeTo(0.3, 1e-9));
      expect(snapVisualizerFade(0.99), 1.0);
      expect(snapVisualizerFade(1), 1.0);
    });

    test('clamps before snapping', () {
      expect(snapVisualizerFade(42), 1.0);
      expect(snapVisualizerFade(-3), 0.0);
    });
  });

  group('parseVisualizerFade', () {
    test('accepts typed decimals in range and snaps them', () {
      expect(parseVisualizerFade('0'), 0.0);
      expect(parseVisualizerFade(' 0.5 '), closeTo(0.5, 1e-9));
      expect(parseVisualizerFade('.7'), closeTo(0.7, 1e-9));
      expect(parseVisualizerFade('0.24'), closeTo(0.2, 1e-9));
      expect(parseVisualizerFade('1'), 1.0);
    });

    test('rejects empty, non-numeric and out-of-range input', () {
      expect(parseVisualizerFade(''), isNull);
      expect(parseVisualizerFade('abc'), isNull);
      expect(parseVisualizerFade('-0.1'), isNull);
      expect(parseVisualizerFade('1.1'), isNull);
      expect(parseVisualizerFade('2'), isNull);
    });
  });

  group('scaledVisualizerFadeAlphas', () {
    test('1.0 reproduces the historic stops exactly', () {
      expect(scaledVisualizerFadeAlphas(1.0), [0x33, 0x8C, 0xFF]);
    });

    test('0.0 is a uniform mask (no black gradient)', () {
      expect(scaledVisualizerFadeAlphas(0.0), [255, 255, 255]);
    });

    test('0.5 sits halfway between uniform and the historic stops', () {
      expect(scaledVisualizerFadeAlphas(0.5), [153, 198, 255]);
    });
  });

  group('barSpectrumFadeFor', () {
    test('null and 1.0 are the default gradient', () {
      expect(
        BottomBarVisualizer.barSpectrumFadeFor(null).colors,
        BottomBarVisualizer.barSpectrumFade.colors,
      );
      expect(
        BottomBarVisualizer.barSpectrumFadeFor(1.0).colors,
        BottomBarVisualizer.barSpectrumFade.colors,
      );
    });

    test('0.0 removes the gradient entirely', () {
      final gradient = BottomBarVisualizer.barSpectrumFadeFor(0.0);
      expect(
        gradient.colors.map((c) => (c.a * 255).round()),
        everyElement(255),
      );
    });
  });

  test('formatVisualizerFade shows one decimal', () {
    expect(formatVisualizerFade(0), '0.0');
    expect(formatVisualizerFade(0.4), '0.4');
    expect(formatVisualizerFade(1), '1.0');
    expect(formatVisualizerFade(0.26), '0.3');
  });
}
