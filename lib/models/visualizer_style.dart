/// Default translucency of the bottom-bar visualizer.
///
/// Used when neither the user (visualizer brightness preference) nor the
/// active theme (`layout.player.visualizer.opacity`) specifies a value.
/// Kept high enough that real spectrum peaks read as colour over the dark
/// player ground instead of a muted navy wash.
const double kDefaultVisualizerOpacity = 0.85;

/// Selectable bottom-bar / visualizer rendering style.
///
/// Every style is **linear** (no circular/radial rendering) and reacts to
/// the same real spectrum bands; none animates on its own and none fabricates
/// motion on silence. `bars` is the original look and the default.
enum VisualizerStyle {
  /// Vertical gradient bars + soft reflection + baseline (original).
  bars,

  /// Symmetric bars mirrored top and bottom from a centre line.
  mirrored,

  /// Smooth spectrum-shaped curve through band peaks + fill (not a raw
  /// time-domain oscilloscope; the source is spectrum bands).
  wave,

  /// Filled spectrum area + edge line.
  area,

  /// Thin spectrum line, no fill, no baseline; cleanest.
  line,

  /// Rounded capsule bars, shrinking toward dots when quiet.
  capsules,

  /// Segmented LCD/LED blocks per band (linear; not circular).
  blocks,

  /// Dot-matrix column per band.
  dots,

  /// Linear waterfall: stacked scrolling spectrum history, newest at bottom
  /// (driven only by real frames; silence -> flat rows).
  ridgelines,

  /// Bars with a soft glow/blur; linear, not a ring.
  glow,
}
