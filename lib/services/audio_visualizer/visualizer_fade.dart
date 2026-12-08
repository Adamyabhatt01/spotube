// Strength of the bottom-bar spectrum's black contrast fade.
//
// The bar masks the live spectrum with a vertical paint-only gradient
// (`barSpectrumFade` in `bottom_player.dart`): its alpha is 0.20 at the
// top, ~0.55 in the middle and 1.0 at the bottom. These helpers resolve the
// user setting that blends those stops toward uniform: `1.0` is the
// historic look, `0.0` is a uniform mask (all stops 255) so the bar matches
// the unmasked Equalizer preview. (Scaling the stops toward 0 instead
// would erase the spectrum under `dstIn`, which is not "no fade".) This
// only changes how REAL FFT bars are masked; it never invents motion.

/// The look before this setting existed; also the fallback for a malformed
/// persisted value.
const double defaultVisualizerFade = 1.0;

/// User-facing granularity: `0`, `0.1`, `0.2`, … `1`.
const double visualizerFadeStep = 0.1;

/// Alpha bytes of the historic gradient stops (top → middle → bottom).
const List<int> visualizerFadeAlphaStops = [0x33, 0x8C, 0xFF];

/// Resolves the persisted override: `null` (never set) and malformed values
/// keep the historic fade; anything else is clamped into `0..1`.
double resolveVisualizerFade(double? userOverride) {
  if (userOverride == null || !userOverride.isFinite) {
    return defaultVisualizerFade;
  }
  return userOverride.clamp(0.0, 1.0).toDouble();
}

/// Snaps [value] to the nearest [visualizerFadeStep] inside `0..1`.
/// Non-finite input resolves to [defaultVisualizerFade].
double snapVisualizerFade(double value) {
  if (!value.isFinite) return defaultVisualizerFade;
  final clamped = value.clamp(0.0, 1.0).toDouble();
  return ((clamped / visualizerFadeStep).round() * visualizerFadeStep)
      .clamp(0.0, 1.0)
      .toDouble();
}

/// Parses a typed fade value. Accepts any finite decimal in `0..1`
/// (`0`, `.5`, `0.50` all work) and snaps it to a step; returns `null` for
/// empty, non-numeric or out-of-range input so the field can reject it
/// instead of silently saving something else.
double? parseVisualizerFade(String raw) {
  final value = double.tryParse(raw.trim());
  if (value == null || !value.isFinite) return null;
  if (value < 0.0 || value > 1.0) return null;
  return snapVisualizerFade(value);
}

/// The gradient alpha bytes for [fade]: each historic stop blended toward
/// 255 (uniform) as the resolved value goes `1.0` → `0.0`. `1.0` reproduces
/// the original stops exactly; `0.0` is fully uniform.
List<int> scaledVisualizerFadeAlphas(double fade) {
  final resolved = resolveVisualizerFade(fade);
  return [
    for (final stop in visualizerFadeAlphaStops)
      (stop + (255 - stop) * (1.0 - resolved)).round().clamp(0, 255).toInt(),
  ];
}

/// One-decimal display form (`0.0` … `1.0`) for the settings field.
String formatVisualizerFade(double value) =>
    snapVisualizerFade(value).toStringAsFixed(1);
