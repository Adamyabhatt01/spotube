import 'dart:math' as math;

import 'package:spotube/services/audio_visualizer/audio_spectrum.dart';

/// A linear spectrum region. Slices real spectrum bands by frequency.
///
/// HONESTY: [FrequencyGroup.vocal] is mid-range energy where human voice
/// sits (~[vocalLowHz]..[vocalHighHz]); it is NOT true vocal/source
/// separation. `bass`/`treble` are spectral energy, not "instrument X".
enum FrequencyGroup {
  /// Low-frequency energy.
  bass(40, 250),

  /// Mid-range energy incl. human voice. NOT true vocal separation.
  vocal(250, 3400),

  /// High-frequency energy.
  treble(3400, kAudioSpectrumMaxFrequency);

  const FrequencyGroup(this.lowHz, this.highHz);

  /// Inclusive-ish low edge (Hz).
  final double lowHz;

  /// Exclusive-ish high edge (Hz).
  final double highHz;
}

/// Vocal-range edges, exposed for honesty/docs.
const double kVocalRangeLowHz = 250;
const double kVocalRangeHighHz = 3400;

/// Maps a frequency to a log-spaced band index in `0..bandCount`.
int bandIndexForHz(
  double hz, {
  int bandCount = kAudioSpectrumBandCount,
  double minFrequency = kAudioSpectrumMinFrequency,
  double maxFrequency = kAudioSpectrumMaxFrequency,
}) {
  if (bandCount <= 0) return 0;
  if (hz <= minFrequency) return 0;
  if (hz >= maxFrequency) return bandCount;
  final ratio = maxFrequency / minFrequency;
  final pos = math.log(hz / minFrequency) / math.log(ratio) * bandCount;
  return pos.clamp(0, bandCount.toDouble()).round();
}

/// `[start, end)` band indices for [group]. Always a non-empty slice.
(int start, int end) bandRangeForGroup(
  FrequencyGroup group, {
  int bandCount = kAudioSpectrumBandCount,
  double minFrequency = kAudioSpectrumMinFrequency,
  double maxFrequency = kAudioSpectrumMaxFrequency,
}) {
  var start = bandIndexForHz(group.lowHz,
      bandCount: bandCount,
      minFrequency: minFrequency,
      maxFrequency: maxFrequency);
  var end = bandIndexForHz(group.highHz,
      bandCount: bandCount,
      minFrequency: minFrequency,
      maxFrequency: maxFrequency);
  start = start.clamp(0, bandCount - 1);
  end = end.clamp(start + 1, bandCount);
  return (start, end);
}

/// Real spectrum slice for [group], clamped 0..1. Empty source -> empty.
List<double> groupBands(
  List<double> bands,
  FrequencyGroup group, {
  int? bandCount,
}) {
  if (bands.isEmpty) return const [];
  final count = bandCount ?? bands.length;
  final (start, end) = bandRangeForGroup(group, bandCount: count);
  if (start >= bands.length) return const [];
  final lo = start.clamp(0, bands.length - 1);
  final hi = end.clamp(lo + 1, bands.length);
  return bands
      .sublist(lo, hi)
      .map((v) => v.clamp(0.0, 1.0).toDouble())
      .toList(growable: false);
}
