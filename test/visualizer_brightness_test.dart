// Brightness resolution + accent vividness for the bottom-player spectrum.
//
// The user slider overrides the theme only when explicitly set; both inputs
// are clamped. The accent lift must keep a Slate (low-chroma) accent readable
// over the dark player ground without changing its hue.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/components/audio_visualizer.dart';
import 'package:spotube/services/audio_visualizer/visualizer_brightness.dart';

void main() {
  group('resolveVisualizerBrightness', () {
    test('null override follows the theme', () {
      expect(
        resolveVisualizerBrightness(userOverride: null, themeOpacity: 0.42),
        0.42,
      );
    });

    test('explicit override wins, including zero (fully hidden)', () {
      expect(
        resolveVisualizerBrightness(userOverride: 0, themeOpacity: 0.85),
        0.0,
      );
      expect(
        resolveVisualizerBrightness(userOverride: 0.3, themeOpacity: 0.85),
        0.3,
      );
    });

    test('clamps out-of-range and NaN values', () {
      expect(
        resolveVisualizerBrightness(userOverride: 9, themeOpacity: 0.85),
        1.0,
      );
      expect(
        resolveVisualizerBrightness(userOverride: -1, themeOpacity: 0.85),
        0.0,
      );
      expect(
        resolveVisualizerBrightness(
          userOverride: double.nan,
          themeOpacity: 0.85,
        ),
        0.0,
      );
    });
  });

  group('vividVisualizerColor', () {
    test('lifts low-chroma accents without shifting hue', () {
      const slate = Color(0xff64748b);
      final slateHsl = HSLColor.fromColor(slate);
      final vivid = HSLColor.fromColor(vividVisualizerColor(slate));
      expect(vivid.saturation, greaterThanOrEqualTo(0.59));
      // 8-bit round-trip lands a hair under the requested 0.56 floor.
      expect(vivid.lightness, greaterThanOrEqualTo(0.55));
      expect(vivid.lightness, greaterThan(slateHsl.lightness + 0.07));
      expect(vivid.hue, closeTo(slateHsl.hue, 1.0));
    });

    test('leaves already-saturated accents alone', () {
      const accent = Color(0xffff0088);
      expect(vividVisualizerColor(accent), accent);
    });
  });
}
