/// Resolves how strongly the live spectrum paints over the player ground.
///
/// A `null` user override means "follow the theme": themes keep control of
/// their own look until the user touches the brightness slider. Both inputs
/// are clamped so a malformed theme payload or persisted value cannot produce
/// an invalid layer opacity. This only changes how REAL FFT bars are blended;
/// it never invents motion.
double resolveVisualizerBrightness({
  double? userOverride,
  required double themeOpacity,
}) {
  final value = userOverride ?? themeOpacity;
  if (value.isNaN) return 0.0;
  return value.clamp(0.0, 1.0).toDouble();
}
