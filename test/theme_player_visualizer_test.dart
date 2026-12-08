// `layout.player.visualizer` makes the bottom-player visualizer
// theme-editable: style/color/track/opacity/glow/fill. Honesty + host
// capture gating + linear-only are NOT theme-overridable; unknown->bars;
// opacity clamped; applies only when user `playerVisualizer` is on.
import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/models/visualizer_style.dart';
import 'package:spotube/services/metadata/theme_sanitizer.dart';

ThemeDefinition _theme(Map<String, dynamic> layoutPlayer) {
  return ThemeDefinition.fromJson({
    'specVersion': 4,
    'name': 't',
    'author': 'a',
    'light': _colors,
    'dark': _colors,
    'layout': {'player': layoutPlayer},
  });
}

const _colors = {
  'background': '#ffffff',
  'foreground': '#000000',
  'card': '#ffffff',
  'cardForeground': '#000000',
  'primary': '#000000',
  'primaryForeground': '#ffffff',
  'secondary': '#eeeeee',
  'secondaryForeground': '#000000',
  'accent': '#eeeeee',
  'accentForeground': '#000000',
  'muted': '#eeeeee',
  'mutedForeground': '#888888',
  'border': '#dddddd',
  'input': '#dddddd',
  'ring': '#000000',
  'destructive': '#ff0000',
  'destructiveForeground': '#ffffff',
};

void main() {
  test('defaults when theme omits visualizer', () {
    const v = ThemePlayerVisualizer();
    expect(v.style, VisualizerStyle.bars);
    expect(v.color, isNull);
    expect(v.trackColor, isNull);
    expect(v.opacity, kDefaultVisualizerOpacity);
    expect(kDefaultVisualizerOpacity, 0.85);
    expect(v.glow, isTrue);
    expect(v.fill, isTrue);
  });

  test('parses layout.player.visualizer', () {
    final d = ThemePlayerLayout.fromJson({
      'visualizer': {
        'style': 'area',
        'color': '@primary',
        'trackColor': '#00000000',
        'opacity': 0.6,
        'glow': false,
        'fill': false,
      },
    });
    final v = d.visualizer;
    expect(v.style, VisualizerStyle.area);
    expect(v.color, '@primary');
    expect(v.trackColor, '#00000000');
    expect(v.opacity, 0.6);
    expect(v.glow, isFalse);
    expect(v.fill, isFalse);
  });

  test('unknown style -> bars; linear only', () {
    expect(
      ThemePlayerVisualizer.fromJson({'style': 'circular'}).style,
      VisualizerStyle.bars,
    );
    expect(
      ThemePlayerVisualizer.fromJson({'style': 'radial'}).style,
      VisualizerStyle.bars,
    );
    expect(
      ThemePlayerVisualizer.fromJson({'style': 'nope'}).style,
      VisualizerStyle.bars,
    );
  });

  test('every shipped style round-trips', () {
    for (final style in VisualizerStyle.values) {
      final v = ThemePlayerVisualizer.fromJson({'style': style.name});
      expect(v.style, style);
    }
  });

  test('sanitizer clamps opacity; keeps rest', () {
    final def = _theme({
      'visualizer': {'style': 'wave', 'opacity': 9.0},
    });
    final out = sanitizeThemeDefinition(def).layout.player.visualizer;
    expect(out.opacity, 1.0);
    expect(out.style, VisualizerStyle.wave);

    final neg = sanitizeThemeDefinition(_theme({
      'visualizer': {'opacity': -1.0},
    })).layout.player.visualizer;
    expect(neg.opacity, 0.0);
  });

  test('theme cannot enable synthetic/circular/force-capture', () {
    final v = ThemePlayerVisualizer.fromJson({
      'synthetic': true,
      'circular': true,
      'forceCapture': true,
      'forceOn': true,
      'style': 'radial',
    });
    expect(v.style, VisualizerStyle.bars);
    // no extra fields exposed
  });

  test('videoMaxHeight parses and is clamped by the sanitizer', () {
    final parsed = ThemePlayerLayout.fromJson({'videoMaxHeight': 480});
    expect(parsed.videoMaxHeight, 480);
    expect(const ThemePlayerLayout().videoMaxHeight, isNull);

    expect(
      sanitizeThemeDefinition(_theme({'videoMaxHeight': 480}))
          .layout
          .player
          .videoMaxHeight,
      480,
    );
    expect(
      sanitizeThemeDefinition(_theme({'videoMaxHeight': 50}))
          .layout
          .player
          .videoMaxHeight,
      144,
    );
    expect(
      sanitizeThemeDefinition(_theme({'videoMaxHeight': 99999}))
          .layout
          .player
          .videoMaxHeight,
      2160,
    );
    expect(
      sanitizeThemeDefinition(_theme({'videoMaxHeight': 0}))
          .layout
          .player
          .videoMaxHeight,
      isNull,
    );
  });
}
