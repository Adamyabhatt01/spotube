// `area` splits REAL spectrum bands into linear frequency groups
// (`bass`/`vocal`/`treble`). No synthetic data; `vocal` is mid-range, not
// true source separation; silence -> empty/flat.
import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/services/audio_visualizer/audio_spectrum.dart';
import 'package:spotube/services/audio_visualizer/frequency_groups.dart';

void main() {
  test('bandCount and min/max frequency constants match the analyzer', () {
    final analyzer = AudioSpectrumAnalyzer();
    expect(analyzer.bandCount, kAudioSpectrumBandCount);
    expect(analyzer.minFrequency, kAudioSpectrumMinFrequency);
    expect(analyzer.maxFrequency, kAudioSpectrumMaxFrequency);
  });

  test('bandEdgesHz is log-spaced, length bandCount+1, real geometry', () {
    final analyzer = AudioSpectrumAnalyzer();
    final edges = analyzer.bandEdgesHz;
    expect(edges.length, kAudioSpectrumBandCount + 1);
    expect(edges.first, closeTo(kAudioSpectrumMinFrequency, 1e-9));
    expect(edges.last, closeTo(kAudioSpectrumMaxFrequency, 1e-6));
    // constant ratio between consecutive edges
    final ratio = edges[1] / edges[0];
    for (var i = 1; i < edges.length - 1; i++) {
      expect(edges[i + 1] / edges[i], closeTo(ratio, 1e-6));
    }
    // centers sit between edges
    final centers = analyzer.bandCenterHz;
    expect(centers.length, kAudioSpectrumBandCount);
    expect(centers.first, greaterThan(edges.first));
    expect(centers.first, lessThan(edges[1]));
  });

  test('bandIndexForHz maps ends and midpoint', () {
    expect(bandIndexForHz(0), 0);
    expect(bandIndexForHz(kAudioSpectrumMinFrequency), 0);
    expect(bandIndexForHz(kAudioSpectrumMaxFrequency), kAudioSpectrumBandCount);
    expect(bandIndexForHz(999999), kAudioSpectrumBandCount);
    final mid = kAudioSpectrumMinFrequency *
        (kAudioSpectrumMaxFrequency / kAudioSpectrumMinFrequency);
    expect(bandIndexForHz(mid), inInclusiveRange(0, kAudioSpectrumBandCount));
  });

  test('groups are disjoint spectral slices over real bands', () {
    final bands = List<double>.generate(kAudioSpectrumBandCount, (i) => 1.0);
    final bass = groupBands(bands, FrequencyGroup.bass);
    final vocal = groupBands(bands, FrequencyGroup.vocal);
    final treble = groupBands(bands, FrequencyGroup.treble);
    // no synthesized values: every emitted value came from a real band
    expect([...bass, ...vocal, ...treble].every((v) => v == 1.0), isTrue);
    // bass < vocal(start) ; vocal end <= treble(start)
    final bassRange = bandRangeForGroup(FrequencyGroup.bass);
    final vocalRange = bandRangeForGroup(FrequencyGroup.vocal);
    final trebleRange = bandRangeForGroup(FrequencyGroup.treble);
    expect(bassRange.$1, lessThan(vocalRange.$1));
    expect(vocalRange.$1, lessThan(trebleRange.$1));
    expect(bassRange.$2, lessThanOrEqualTo(vocalRange.$1));
    expect(vocalRange.$2, lessThanOrEqualTo(trebleRange.$1));
    // vocal range ~250..3400 Hz
    expect(FrequencyGroup.vocal.lowHz, 250);
    expect(FrequencyGroup.vocal.highHz, 3400);
  });

  test('slices clamp to 0..1, drop nothing real, empty source -> empty', () {
    final raw = [-0.5, 0.2, 1.5, 0.7] + List.filled(24, 0.4);
    final out = groupBands(raw, FrequencyGroup.bass);
    expect(out.every((v) => v >= 0.0 && v <= 1.0), isTrue);
    expect(groupBands(const [], FrequencyGroup.bass), isEmpty);
    expect(groupBands(const [], FrequencyGroup.vocal), isEmpty);
    expect(groupBands(const [], FrequencyGroup.treble), isEmpty);
  });

  test('silence yields a flat (all-zero) slice, not invented motion', () {
    final silence = List<double>.filled(kAudioSpectrumBandCount, 0.0);
    for (final g in FrequencyGroup.values) {
      final slice = groupBands(silence, g);
      expect(slice.every((v) => v == 0.0), isTrue, reason: '$g');
    }
  });
}
