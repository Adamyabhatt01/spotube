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

  /// Rounded capsule bars, shrinking toward dots when quiet.
  capsules,

  /// Dense segmented LCD/LED ladder: rounded segments, one column per ~30 px
  /// (28-column floor, interpolated from the real bands), fractional leading
  /// segment + cap.
  blocks,

  /// Dense dot-matrix panel: one round cell per ~9 px grid cell, dim matrix at
  /// silence and a bright leading dot.
  dots,

  /// Rack meter bridge: segmented ladder columns with a bright cap that falls
  /// back down after each peak instead of dropping with the level.
  peakLadder,

  /// Linear waterfall: stacked scrolling spectrum history, newest at bottom
  /// (driven only by real frames; silence -> flat rows).
  ridgelines,

  /// Bars with a soft glow/blur; linear, not a ring.
  glow,

  /// Layered filled spectrum curves, drawn like a mountain ridge: three
  /// translucent sheets stacked back to front.
  ribbon,

  /// Wide frequency blocks stacked like a night skyline, with lit windows.
  skyline,

  /// Vertical strings, each bowed by the band it listens to.
  strings,

  /// Translucent curtains of light whose folds and height follow the bands.
  aurora,

  /// Scrolling spectrogram heatmap built from real frame history, newest at
  /// the bottom (intensity-bucketed cells, batched per row).
  spectrogram,

  /// Three stacked horizontal meters: bass, vocal-range and treble energy,
  /// each filled from the real spectrum slice.
  meters,

  /// Diamond-cell matrix: one rotated cell per grid cell, lit from the
  /// baseline by the shared level ramp.
  diamonds,
}
