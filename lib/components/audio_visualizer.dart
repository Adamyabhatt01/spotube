import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:shadcn_flutter/shadcn_flutter.dart';

import 'package:spotube/models/visualizer_style.dart';
import 'package:spotube/services/audio_visualizer/audio_spectrum.dart';
import 'package:spotube/services/audio_visualizer/frequency_groups.dart';

export 'package:spotube/models/visualizer_style.dart';

/// Rows kept for [VisualizerStyle.ridgelines] / `area` history echo.
const int kVisualizerHistoryCap = 24;

/// Stacked translucent layers in [VisualizerStyle.area].
const int kAreaWaveLayers = 3;

/// Lifts a low-chroma theme accent into a colour that reads as a spectrum
/// over the dark player ground. Hue is kept; only saturation/lightness are
/// floored. High-chroma accents are left untouched.
Color vividVisualizerColor(Color color) {
  final hsl = HSLColor.fromColor(color);
  if (hsl.saturation >= 0.35) return color;
  return hsl
      .withSaturation(0.60)
      .withLightness(hsl.lightness.clamp(0.56, 0.74))
      .toColor();
}

/// Real-time FFT spectrum visualizer.
///
/// Bars are driven entirely by captured PCM spectrum bands; when nothing is
/// playing they fall back to a flat baseline instead of animating on their
/// own. All [VisualizerStyle]s are LINEAR (no circular/radial rendering) and
/// none fabricates motion — layering/smoothing/history are derived only from
/// real frames. `bars` is the original look.
class AudioVisualizer extends StatefulWidget {
  final List<double> bands;
  final Color color;
  final Color track;
  final VisualizerStyle style;

  /// Edge glow / bloom. Theme `player.visualizer.glow`; default on.
  final bool glow;

  /// Area fills for `wave`/`area`. Theme `player.visualizer.fill`; default on.
  final bool fill;

  const AudioVisualizer({
    required this.bands,
    required this.color,
    required this.track,
    this.style = VisualizerStyle.bars,
    this.glow = true,
    this.fill = true,
    super.key,
  });

  @override
  State<AudioVisualizer> createState() => _AudioVisualizerState();
}

class _AudioVisualizerState extends State<AudioVisualizer> {
  /// Scrolling spectrum snapshots (real frames only), newest last. Used by
  /// [VisualizerStyle.ridgelines]. Seeded on [initState] and appended when a
  /// real frame changes; the current frame is already the newest entry.
  final List<List<double>> _history = [];

  /// Falling peak caps for [VisualizerStyle.peakLadder], one per source band.
  /// Decays per received frame (the spectrum provider pushes ~every 23 ms, so
  /// 0.006/frame ≈ 0.25 level per second) and never drops below the level.
  final List<double> _peaks = [];

  @override
  void initState() {
    super.initState();
    _recordHistory(widget.bands);
    _updatePeaks(widget.bands);
  }

  @override
  void didUpdateWidget(covariant AudioVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.bands.isEmpty) {
      _peaks.clear();
      return;
    }
    if (listEquals(widget.bands, oldWidget.bands)) return;
    _recordHistory(widget.bands);
    _updatePeaks(widget.bands);
  }

  void _recordHistory(List<double> bands) {
    if (bands.isEmpty) return;
    _history.add(List<double>.unmodifiable(bands));
    while (_history.length > kVisualizerHistoryCap) {
      _history.removeAt(0);
    }
  }

  void _updatePeaks(List<double> bands) {
    if (bands.isEmpty) {
      _peaks.clear();
      return;
    }
    if (_peaks.length != bands.length) {
      _peaks
        ..clear()
        ..addAll(List<double>.filled(bands.length, 0));
    }
    for (var i = 0; i < bands.length; i++) {
      final level = bands[i].clamp(0.0, 1.0).toDouble();
      _peaks[i] = math.max(_peaks[i] - 0.006, level);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _AudioVisualizerPainter(
        bands: widget.bands,
        color: widget.color,
        track: widget.track,
        style: widget.style,
        glow: widget.glow,
        fill: widget.fill,
        history: List<List<double>>.unmodifiable(_history),
        peaks: List<double>.unmodifiable(_peaks),
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _AudioVisualizerPainter extends CustomPainter {
  final List<double> bands;
  final Color color;
  final Color track;
  final VisualizerStyle style;
  final bool glow;
  final bool fill;
  final List<List<double>> history;
  final List<double> peaks;

  const _AudioVisualizerPainter({
    required this.bands,
    required this.color,
    required this.track,
    required this.style,
    required this.glow,
    required this.fill,
    required this.history,
    required this.peaks,
  });

  // ---- colour helpers -----------------------------------------------------

  /// Slightly saturated variant of the theme colour; see
  /// [vividVisualizerColor] for the policy.
  Color _vivid(Color color) => vividVisualizerColor(color);

  /// Extra saturation so the colour pops, hue/lightness unchanged.
  Color _pop(Color base) {
    final hsl = HSLColor.fromColor(base);
    return hsl
        .withSaturation((hsl.saturation + 0.15).clamp(0.0, 1.0))
        .toColor();
  }

  Color _hue(Color base, double degrees) {
    final hsl = HSLColor.fromColor(base);
    return hsl.withHue((hsl.hue + degrees) % 360).toColor();
  }

  /// Same colour, different shade: HSL lightness shifted, hue/saturation
  /// unchanged. Used to layer `area` back(darker)->front(lighter).
  Color _shade(Color base, double amount) {
    final hsl = HSLColor.fromColor(base);
    return hsl
        .withLightness((hsl.lightness + amount).clamp(0.0, 1.0))
        .toColor();
  }

  /// Shared level ramp for the cell-grid styles: bottom (0) keeps the accent,
  /// top (1) drifts ~22 degrees and lightens slightly, in the same family as
  /// `bars`' peak cap.
  Color _levelColor(Color accent, double t) {
    final p = t.clamp(0.0, 1.0).toDouble();
    return _shade(_hue(accent, 22 * p), -0.02 + 0.12 * p);
  }

  /// One column per [pitch] logical px (interpolated from the real bands,
  /// like `bars`), clamped to [min]..[max] so batched paths stay bounded.
  int _gridColumns(
    Size size,
    double pitch, {
    required int max,
    int min = kAudioSpectrumBandCount,
  }) {
    return (size.width / pitch).round().clamp(min, max);
  }

  /// Level of [value] in whole cells plus the fractional leading cell, so the
  /// top edge moves smoothly instead of stepping between rows.
  ({int full, double fraction}) _cellLevel(double value, int rows) {
    final exact =
        (value.clamp(0.0, 1.0).toDouble() * rows).clamp(0.0, rows.toDouble());
    final full = exact.floor();
    return (full: full, fraction: exact - full);
  }

  // ---- band sampling ------------------------------------------------------

  /// Samples [bands] at [index] of [count] sticks (interpolated; the source
  /// has only [kAudioSpectrumBandCount] bands). Real data, clamped 0..1.
  double _bandValue(List<double> bands, int index, int count) {
    if (bands.isEmpty) return 0;
    if (count <= 1) return bands.first.clamp(0.0, 1.0).toDouble();
    final position = index * (bands.length - 1) / (count - 1);
    final lower = position.floor();
    final upper = position.ceil();
    final t = position - lower;
    final a = bands[lower].clamp(0.0, 1.0).toDouble();
    final b = bands[upper].clamp(0.0, 1.0).toDouble();
    return a + (b - a) * t;
  }

  List<double> _values(int count, [List<double>? source]) {
    final src = source ?? bands;
    return List<double>.generate(count, (i) => _bandValue(src, i, count));
  }

  /// Spatial smoothing across REAL bands (moving average); never invents
  /// motion, just softens. Returns same length.
  List<double> _smooth(List<double> v, [int radius = 1]) {
    if (v.length < 3 || radius <= 0) return v;
    final out = List<double>.filled(v.length, 0);
    for (var i = 0; i < v.length; i++) {
      var sum = 0.0;
      var n = 0;
      for (var k = i - radius; k <= i + radius; k++) {
        if (k < 0 || k >= v.length) continue;
        sum += v[k];
        n++;
      }
      out[i] = n == 0 ? v[i] : sum / n;
    }
    return out;
  }

  // ---- smooth spectrum path (Catmull-Rom -> cubic) ------------------------

  Path _spectrumPath(
    List<double> values,
    Size size,
    double baseY,
    double maxHeight,
  ) {
    final n = values.length;
    final path = Path();
    if (n == 0) return path;
    if (n == 1) {
      final y = baseY - values.first.clamp(0.0, 1.0) * maxHeight;
      return path
        ..moveTo(0, y)
        ..lineTo(size.width, y);
    }
    final pts = <Offset>[
      for (var i = 0; i < n; i++)
        Offset(
          i * size.width / (n - 1),
          baseY - values[i].clamp(0.0, 1.0) * maxHeight,
        ),
    ];
    path.moveTo(pts[0].dx, pts[0].dy);
    for (var i = 0; i < n - 1; i++) {
      final p0 = pts[i == 0 ? 0 : i - 1];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = pts[i + 2 < n ? i + 2 : n - 1];
      final c1 =
          Offset(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6);
      final c2 =
          Offset(p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6);
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return path;
  }

  // ---- shared paints ------------------------------------------------------

  /// Bar gradient, shaded across the bars' actual span (`span`) rather than
  /// the full widget height: with a 0.72-height cap the old shader meant even
  /// the tallest bar only reached ~80% of the accent and read as a dark wash.
  Paint _barPaint(Size size, double baseline, Color accent, double span) {
    return Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          accent.withValues(alpha: 0.45),
          accent,
          _hue(accent, 32),
        ],
      ).createShader(
        Rect.fromLTRB(0, baseline - span, size.width, baseline),
      );
  }

  void _trackLine(Canvas canvas, Size size, double y) {
    if (track.a == 0) return;
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width, y),
      Paint()
        ..color = track.withValues(alpha: track.a * 0.4)
        ..strokeWidth = 1,
    );
  }

  // ---- dispatch -----------------------------------------------------------

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    switch (style) {
      case VisualizerStyle.bars:
        _paintBars(canvas, size, mirrored: false);
      case VisualizerStyle.mirrored:
        _paintBars(canvas, size, mirrored: true);
      case VisualizerStyle.glow:
        _paintGlow(canvas, size);
      case VisualizerStyle.capsules:
        _paintCapsules(canvas, size);
      case VisualizerStyle.blocks:
        _paintBlocks(canvas, size);
      case VisualizerStyle.dots:
        _paintDots(canvas, size);
      case VisualizerStyle.peakLadder:
        _paintPeakLadder(canvas, size);
      case VisualizerStyle.wave:
        _paintWave(canvas, size);
      case VisualizerStyle.area:
        _paintArea(canvas, size);
      case VisualizerStyle.ridgelines:
        _paintRidgelines(canvas, size);
      case VisualizerStyle.ribbon:
        _paintRibbon(canvas, size);
      case VisualizerStyle.skyline:
        _paintSkyline(canvas, size);
      case VisualizerStyle.strings:
        _paintStrings(canvas, size);
      case VisualizerStyle.aurora:
        _paintAurora(canvas, size);
      case VisualizerStyle.spectrogram:
        _paintSpectrogram(canvas, size);
      case VisualizerStyle.meters:
        _paintMeters(canvas, size);
      case VisualizerStyle.diamonds:
        _paintDiamonds(canvas, size);
    }
  }

  // ---- bars / mirrored ----------------------------------------------------

  void _paintBars(Canvas canvas, Size size, {required bool mirrored}) {
    final count = (size.width / 10).round().clamp(kAudioSpectrumBandCount, 320);
    final slot = size.width / count;
    final barWidth = math.min(slot * 0.52, 8.0);
    final accent = _vivid(color);
    final radius = Radius.circular(barWidth / 2);

    if (mirrored) {
      final centerY = size.height * 0.5;
      final maxHeight = size.height * 0.46;
      final barPaint = _barPaint(size, size.height, accent, size.height);
      // Soft centre glow line.
      canvas.drawLine(
        Offset(0, centerY + 0.5),
        Offset(size.width, centerY + 0.5),
        Paint()
          ..color = track.withValues(alpha: 0.4)
          ..strokeWidth = 1,
      );
      for (var i = 0; i < count; i++) {
        final value = _bandValue(bands, i, count);
        final height = value * maxHeight + 1;
        final x = i * slot + (slot - barWidth) / 2;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(x, centerY - height, x + barWidth, centerY + height),
            radius,
          ),
          barPaint,
        );
      }
      return;
    }

    final baseline = size.height;
    final maxHeight = size.height * 0.72;
    final barPaint = _barPaint(size, baseline, accent, maxHeight);
    final peakPaint = Paint()..color = _hue(accent, 32);

    // `bars` honours the theme's `glow` too: a soft lit ground plus one
    // blurred skyline pass behind the sharp sticks (one path, not one filter
    // per bar). All of it is derived from the current REAL band values.
    if (glow) {
      final glowTop = baseline - size.height * 0.32;
      final glowRect = Rect.fromLTRB(0, glowTop, size.width, baseline);
      canvas.drawRect(
        glowRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              accent.withValues(alpha: 0.18),
              accent.withValues(alpha: 0.0),
            ],
          ).createShader(glowRect),
      );
      final halo = Path()..moveTo(0, baseline);
      for (var i = 0; i < count; i++) {
        final h = _bandValue(bands, i, count) * maxHeight + 2;
        final x = i * slot + (slot - barWidth) / 2;
        halo
          ..lineTo(x, baseline - h)
          ..lineTo(x + barWidth, baseline - h);
      }
      halo
        ..lineTo(size.width, baseline)
        ..close();
      canvas.drawPath(
        halo,
        Paint()
          ..color = accent.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }

    for (var i = 0; i < count; i++) {
      final value = _bandValue(bands, i, count);
      final height = value * maxHeight + 2;
      final x = i * slot + (slot - barWidth) / 2;
      final top = baseline - height;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, top, x + barWidth, baseline),
          radius,
        ),
        barPaint,
      );
      // Bright peak cap.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, top, x + barWidth, math.min(baseline, top + 2)),
          radius,
        ),
        peakPaint,
      );
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- glow ---------------------------------------------------------------

  void _paintGlow(Canvas canvas, Size size) {
    final count = (size.width / 10).round().clamp(kAudioSpectrumBandCount, 320);
    final slot = size.width / count;
    final barWidth = math.min(slot * 0.52, 8.0);
    final baseline = size.height;
    final maxHeight = size.height * 0.78;
    final accent = _vivid(color);
    final radius = Radius.circular(barWidth / 2);
    final barPaint = _barPaint(size, baseline, accent, maxHeight);
    final haloPaint = Paint()
      ..color = accent.withValues(alpha: 0.45)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    final bloomPaint = Paint()
      ..color = _hue(accent, 32).withValues(alpha: 0.30)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2)
      ..blendMode = BlendMode.plus;

    for (var i = 0; i < count; i++) {
      final value = _bandValue(bands, i, count);
      final height = value * maxHeight + 2;
      final x = i * slot + (slot - barWidth) / 2;
      final rect = Rect.fromLTRB(x, baseline - height, x + barWidth, baseline);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), haloPaint);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), barPaint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(0.5), radius),
        bloomPaint,
      );
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- capsules -----------------------------------------------------------

  void _paintCapsules(Canvas canvas, Size size) {
    // Width-aware like `bars`: one capsule per ~16 px, 28..160 columns
    // (interpolated from the real bands).
    final count = _gridColumns(size, 16, max: 160);
    final slot = size.width / count;
    final barWidth = math.min(slot * 0.62, 10.0);
    final baseline = size.height;
    final maxHeight = size.height * 0.8;
    final accent = _vivid(color);
    final paint = _barPaint(size, baseline, accent, maxHeight);
    final radius = Radius.circular(barWidth / 2);
    // Subtle top highlight.
    final highlight = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1);

    for (var i = 0; i < count; i++) {
      final value = _bandValue(bands, i, count);
      final height = (value * maxHeight).clamp(0.0, maxHeight) + barWidth;
      final x = i * slot + (slot - barWidth) / 2;
      final rect = Rect.fromLTRB(x, baseline - height, x + barWidth, baseline);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x + barWidth * 0.25, rect.top + 1, x + barWidth * 0.75,
              rect.top + barWidth * 0.4),
          radius,
        ),
        highlight,
      );
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- blocks (dense segmented LCD / LED ladder) --------------------------
  //
  // Width-aware like `bars` (interpolated from the 28 real bands) and rounded
  // like the rest of the family. Chunky cells: ~30 px column pitch (28-column
  // floor), ~18 px row pitch, with separation kept. Only lit cells are painted
  // (no unlit matrix), so the ladder grows out of the baseline with the music.
  // The fractional top segment and its bright cap come from the current REAL
  // level, so the ladder never animates on its own.

  void _paintBlocks(Canvas canvas, Size size) {
    final accent = _vivid(color);
    final baseline = size.height;
    final maxHeight = size.height * 0.86;
    // Column pitch scales with block width so separation is kept; never fewer
    // than 28 columns (one per real source band) at narrow widths.
    final columns = _gridColumns(size, 30, max: 160);
    final cell = size.width / columns;
    final blockWidth = math.max(1.0, cell * 0.75);
    // length x1.5: ~1/3 fewer lines, ~18 px row pitch, separation kept.
    final rows = (maxHeight / 18).round().clamp(2, 9);
    final pitch = maxHeight / rows;
    final gap = (pitch * 0.18).clamp(1.5, 2.5);
    final segHeight = math.max(1.5, pitch - gap);
    final radius = Radius.circular(math.min(blockWidth, segHeight) * 0.28);
    final values = _values(columns);

    final litPaths = List<Path>.generate(rows, (_) => Path());
    final partialPaths = List<Path>.generate(rows, (_) => Path());
    final capPath = Path();
    final glowPath = Path();

    double topOf(int row) => baseline - (row + 1) * pitch + gap;

    for (var i = 0; i < columns; i++) {
      final left = i * cell + (cell - blockWidth) / 2;
      final right = left + blockWidth;

      final level = _cellLevel(values[i], rows);
      for (var r = 0; r < level.full; r++) {
        final top = topOf(r);
        final rect = Rect.fromLTRB(left, top, right, top + segHeight);
        final rrect = RRect.fromRectAndRadius(rect, radius);
        litPaths[r].addRRect(rrect);
        if (glow) glowPath.addRRect(rrect);
      }

      // Leading edge: a fractional segment growing out of the next row's
      // floor, plus a thin bright cap that marks the exact level (both the
      // fractional and the fully lit top get one).
      var capTop = topOf(level.full - 1);
      var hasCap = level.full > 0;
      if (level.fraction > 0.02 && level.full < rows) {
        final height = math.max(1.2, segHeight * level.fraction);
        final top = baseline - level.full * pitch - height;
        final rrect = RRect.fromRectAndRadius(
          Rect.fromLTRB(left, top, right, top + height),
          Radius.circular(math.min(radius.x, height / 2)),
        );
        partialPaths[level.full].addRRect(rrect);
        if (glow) glowPath.addRRect(rrect);
        capTop = top;
        hasCap = true;
      }
      if (hasCap) {
        capPath.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              left + blockWidth * 0.15,
              capTop,
              right - blockWidth * 0.15,
              capTop + 1.4,
            ),
            const Radius.circular(0.7),
          ),
        );
      }
    }

    if (glow) {
      canvas.drawPath(
        glowPath,
        Paint()
          ..color = accent.withValues(alpha: 0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }

    final paint = Paint()..style = PaintingStyle.fill;
    for (var r = 0; r < rows; r++) {
      paint.color = _levelColor(accent, rows <= 1 ? 0 : r / (rows - 1))
          .withValues(alpha: 0.92);
      canvas.drawPath(litPaths[r], paint);
      paint.color = _levelColor(accent, rows <= 1 ? 0 : r / (rows - 1));
      canvas.drawPath(partialPaths[r], paint);
    }
    canvas.drawPath(
      capPath,
      Paint()
        ..color = Color.lerp(_levelColor(accent, 1), Colors.white, 0.24)!
            .withValues(alpha: 0.92),
    );
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- dots (dense dot-matrix) -------------------------------------------
  //
  // Same width-aware grid as `blocks`, but with round cells small enough to
  // leave breathing room between them. Only lit dots are painted (no unlit
  // matrix), so the matrix grows with the music; lit rows use the shared level
  // ramp, the leading dot is bright, and a fractional leading dot keeps the top
  // edge smooth. Batched into one path per row instead of a Paint per dot.

  void _paintDots(Canvas canvas, Size size) {
    final accent = _vivid(color);
    final baseline = size.height;
    final maxHeight = size.height * 0.86;
    final columns = _gridColumns(size, 9, max: 220);
    final cell = size.width / columns;
    final rows = (maxHeight / cell).floor().clamp(5, 12);
    final radius = cell * 0.30;
    final values = _values(columns);

    final litPaths = List<Path>.generate(rows, (_) => Path());
    final capPath = Path();
    final glowPath = Path();
    double cy(int row) => baseline - (row + 0.5) * cell;

    for (var i = 0; i < columns; i++) {
      final cx = (i + 0.5) * cell;
      final level = _cellLevel(values[i], rows);
      final hasPartial = level.fraction > 0.02 && level.full < rows;
      // The leading dot is the top full dot, or a rising partial dot when a
      // fraction is in progress.
      final litCount =
          !hasPartial && level.full > 0 ? level.full - 1 : level.full;

      for (var r = 0; r < litCount; r++) {
        final oval = Rect.fromCircle(center: Offset(cx, cy(r)), radius: radius);
        litPaths[r].addOval(oval);
        if (glow) glowPath.addOval(oval);
      }

      if (hasPartial) {
        // Leading dot rises continuously between rows; radius grows as it
        // fills. Center sits `(full + fraction - 0.5)` cells above baseline.
        final centerY = baseline - (level.full + level.fraction - 0.5) * cell;
        final leadingRadius = radius * (0.4 + 0.6 * level.fraction);
        final oval = Rect.fromCircle(
          center: Offset(cx, centerY),
          radius: leadingRadius,
        );
        capPath.addOval(oval);
        if (glow) glowPath.addOval(oval);
      } else if (level.full > 0) {
        final oval = Rect.fromCircle(
          center: Offset(cx, cy(level.full - 1)),
          radius: radius,
        );
        capPath.addOval(oval);
        if (glow) glowPath.addOval(oval);
      }
    }

    if (glow) {
      canvas.drawPath(
        glowPath,
        Paint()
          ..color = accent.withValues(alpha: 0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }

    final paint = Paint()..style = PaintingStyle.fill;
    for (var r = 0; r < rows; r++) {
      paint.color = _levelColor(accent, rows <= 1 ? 0 : r / (rows - 1));
      canvas.drawPath(litPaths[r], paint);
    }
    canvas.drawPath(
      capPath,
      Paint()
        ..color = Color.lerp(_levelColor(accent, 1), Colors.white, 0.16)!
            .withValues(alpha: 0.92),
    );
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- peak ladder (rack meter bridge) ------------------------------------
  //
  // Segmented ladder columns, one per ~18 px (interpolated from the real
  // bands). Whole segments light from the baseline in the shared level ramp,
  // and a bright cap holds each column's recent peak, falling back at a fixed
  // rate (`_peaks` in the widget state) instead of dropping with the level.

  void _paintPeakLadder(Canvas canvas, Size size) {
    final accent = _vivid(color);
    final baseline = size.height;
    final maxHeight = size.height * 0.85;
    final columns = _gridColumns(size, 18, max: 96);
    final cell = size.width / columns;
    final barWidth = math.max(1.0, cell * 0.62);
    final rows = (maxHeight / math.max(4.0, size.height / 24)).floor().clamp(
          4,
          24,
        );
    final pitch = maxHeight / rows;
    final gap = (pitch * 0.18).clamp(1.0, 2.0);
    final segHeight = math.max(1.5, pitch - gap);
    final values = _values(columns);

    final litPaths = List<Path>.generate(rows, (_) => Path());
    final capPath = Path();
    final glowPath = Path();

    for (var i = 0; i < columns; i++) {
      final left = i * cell + (cell - barWidth) / 2;
      final right = left + barWidth;
      final level = _cellLevel(values[i], rows);
      for (var r = 0; r < level.full; r++) {
        final top = baseline - (r + 1) * pitch + gap;
        final rrect = RRect.fromRectAndRadius(
          Rect.fromLTRB(left, top, right, top + segHeight),
          const Radius.circular(1),
        );
        litPaths[r].addRRect(rrect);
        if (glow) glowPath.addRRect(rrect);
      }

      final peak = _bandValue(peaks, i, columns).clamp(0.0, 1.0).toDouble();
      if (peak > 0) {
        final y = baseline - peak * maxHeight;
        capPath.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(left, y - 1.4, right, y + 1.4),
            const Radius.circular(1),
          ),
        );
      }
    }

    if (glow) {
      canvas.drawPath(
        glowPath,
        Paint()
          ..color = accent.withValues(alpha: 0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }

    final paint = Paint()..style = PaintingStyle.fill;
    for (var r = 0; r < rows; r++) {
      paint.color = _levelColor(accent, rows <= 1 ? 0 : r / (rows - 1))
          .withValues(alpha: 0.9);
      canvas.drawPath(litPaths[r], paint);
    }
    canvas.drawPath(
      capPath,
      Paint()
        ..color = Color.lerp(_levelColor(accent, 1), Colors.white, 0.35)!
            .withValues(alpha: 0.95),
    );
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- wave (single smooth spectrum wave) --------------------------------

  void _paintWave(Canvas canvas, Size size) {
    final count = _gridColumns(size, 16, max: 320);
    final baseY = size.height;
    final maxHeight = size.height * 0.78;
    final accent = _vivid(color);
    final values = _smooth(_values(count));
    final path = _spectrumPath(values, size, baseY, maxHeight);

    // Light fill.
    if (fill) {
      final fillPath = Path.from(path)
        ..lineTo(size.width, baseY)
        ..lineTo(0, baseY)
        ..close();
      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              accent.withValues(alpha: 0.36),
              accent.withValues(alpha: 0.10)
            ],
          ).createShader(Rect.fromLTRB(0, 0, size.width, baseY)),
      );
    }
    // Glowing edge.
    if (glow) {
      canvas.drawPath(
        path,
        Paint()
          ..color = accent.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- area (multi-wave: one linear spectrum wave per FREQUENCY GROUP) ----
  //
  // `bass` + `vocal`(mid-range) + `treble`, stacked back->front with
  // per-layer translucency/hue/offset/gradient. FRONT WAVE IS MOST
  // PROMINENT. REAL data only (sliced real bands); no fabricated splitting;
  // no synthetic motion; silence->all flat; NOT time-domain oscilloscope;
  // NOT true vocal/source separation. Linear; no circular.

  void _paintArea(Canvas canvas, Size size) {
    final count = _gridColumns(size, 16, max: 320);
    final baseY = size.height;
    final maxHeight = size.height * 0.78;
    // ONE base colour; layers differ by SHADE (lightness), not hue.
    final baseVivid = _pop(_vivid(color));

    // Back -> front. Vocal in front, bass behind, treble between.
    const groups = [
      FrequencyGroup.bass,
      FrequencyGroup.treble,
      FrequencyGroup.vocal,
    ];
    // Per-layer translucency; front (last) most prominent.
    const alphas = [0.22, 0.32, 0.55];
    // SAME colour, different shade: darker in back, lighter in front.
    const shades = [-0.16, 0.0, 0.14];
    const edgeWidths = [1.0, 1.0, 1.5];
    // Visible per-layer offset so bass / treble / vocal read as three waves,
    // not one shape. Front (vocal) stays on the baseline.
    final offsetStep = size.height * 0.08;
    final layers = groups.length;
    // `baseY=size.height`; keep back layers on-screen by shifting up.
    final anchorPad = (layers - 1) * offsetStep;

    for (var li = 0; li < layers; li++) {
      final group = groups[li];
      // Real slice of real bands for this frequency region, smoothed.
      final raw = groupBands(bands, group);
      final groupValues = _smooth(_values(count, raw.isEmpty ? bands : raw));
      final yBase = baseY - anchorPad + li * offsetStep;
      // Same hue/saturation, different lightness shade.
      final layerColor = _shade(baseVivid, shades[li]);
      final path = _spectrumPath(groupValues, size, yBase, maxHeight);

      if (fill) {
        final fillPath = Path.from(path)
          ..lineTo(size.width, yBase)
          ..lineTo(0, yBase)
          ..close();
        canvas.drawPath(
          fillPath,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                layerColor.withValues(alpha: alphas[li] + 0.10),
                layerColor.withValues(alpha: 0.10),
              ],
            ).createShader(Rect.fromLTRB(0, 0, size.width, yBase)),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color =
              layerColor.withValues(alpha: (alphas[li] + 0.2).clamp(0.0, 1.0))
          ..style = PaintingStyle.stroke
          ..strokeWidth = edgeWidths[li]
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Front wave is most prominent: lighter shade, highest alpha, thicker
    // edge, glowing edge on top; glow tints toward white.
    final frontY = baseY;
    if (glow) {
      final frontGroup = groups.last;
      final frontRaw = groupBands(bands, frontGroup);
      final frontValues =
          _smooth(_values(count, frontRaw.isEmpty ? bands : frontRaw));
      final front = _spectrumPath(frontValues, size, frontY, maxHeight);
      final frontColor = _shade(baseVivid, shades.last);
      canvas.drawPath(
        front,
        Paint()
          ..color = Color.lerp(frontColor, Colors.white, 0.15)!
              .withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- ridgelines (linear waterfall; real history) -----------------------

  void _paintRidgelines(Canvas canvas, Size size) {
    final accent = _vivid(color);
    // `_AudioVisualizerState` already holds the newest real frame last; no
    // duplicate current row is appended here.
    final rows = history;
    if (rows.isEmpty) {
      _trackLine(canvas, size, size.height - 1);
      return;
    }
    final rowCount = rows.length;
    final rowStep = (size.height * 0.8) / kVisualizerHistoryCap;
    // Keep ridges distinct: amplitude no greater than the row pitch instead
    // of ~5x overlap; never larger than `height * 0.18`.
    final amp = math.min(rowStep * 0.9, size.height * 0.18);
    final count = _gridColumns(size, 16, max: 320);
    final baselineBottom = size.height;

    for (var r = 0; r < rowCount; r++) {
      final row = _smooth(_values(count, rows[r]));
      final age = rowCount - 1 - r;
      final yBase = baselineBottom - age * rowStep;
      // Newest row always full strength; oldest fades toward 0.15.
      final t = rowCount <= 1 ? 1.0 : r / (rowCount - 1);
      final alpha = (0.15 + 0.85 * t).clamp(0.05, 0.9);
      final color = _hue(accent, age * 1.5);
      final path = Path();
      for (var i = 0; i < count; i++) {
        final x = count <= 1 ? 0.0 : i * size.width / (count - 1);
        final v = _bandValue(row, i, count).clamp(0.0, 1.0);
        final y = yBase - v * amp;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..isAntiAlias = true
          ..strokeJoin = StrokeJoin.round,
      );
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- ribbon (layered spectrum ridge) ------------------------------------
  //
  // Three filled spectrum sheets stacked back to front, each shorter and
  // more transparent than the one behind it, so the silhouette reads like a
  // mountain ridge. Shape comes only from the real bands.

  void _paintRibbon(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final accent = _vivid(color);
    final count = _gridColumns(size, 16, max: 160);
    final values = _smooth(_values(count));
    final baseY = size.height;

    for (var layer = 2; layer >= 0; layer--) {
      final scale = 0.9 - layer * 0.22;
      final maxHeight = size.height * 0.82 * scale;
      final path = _spectrumPath(values, size, baseY, maxHeight)
        ..lineTo(size.width, baseY)
        ..lineTo(0, baseY)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = _levelColor(accent, 1 - layer / 3)
              .withValues(alpha: 0.35 + layer * 0.15),
      );
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- skyline (wide blocks with lit windows) -----------------------------
  //
  // One wide block per frequency region: a translucent body, a bright roof
  // line and window rows that follow the level. Width-aware column count.

  void _paintSkyline(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final accent = _vivid(color);
    final baseline = size.height;
    final maxHeight = size.height * 0.8;
    final columns = _gridColumns(size, 28, max: 40);
    final cell = size.width / columns;
    final values = _smooth(_values(columns));
    final window = math.max(2.0, cell * 0.1);

    for (var i = 0; i < columns; i++) {
      final v = values[i].clamp(0.0, 1.0).toDouble();
      final height = v * maxHeight;
      final left = i * cell + 2;
      final width = math.max(1.0, cell - 4);
      final tone = _levelColor(accent, i / math.max(1, columns - 1));

      canvas.drawRect(
        Rect.fromLTRB(left, baseline - height, left + width, baseline),
        Paint()..color = tone.withValues(alpha: 0.28),
      );
      canvas.drawRect(
        Rect.fromLTRB(
            left, baseline - height, left + width, baseline - height + 2),
        Paint()..color = tone,
      );

      // Windows: two per row, every third row, while the block is tall enough.
      final rows = (height / (window * 3)).floor();
      for (var r = 0; r < rows; r += 2) {
        final y = baseline - height + window * 2 + r * window * 3;
        if (y + window > baseline) break;
        canvas.drawRect(
          Rect.fromLTWH(left + width * 0.22, y, window, window),
          Paint()..color = tone.withValues(alpha: 0.5),
        );
        canvas.drawRect(
          Rect.fromLTWH(left + width * 0.6, y, window, window),
          Paint()..color = tone.withValues(alpha: 0.5),
        );
      }
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- strings (vertical plucked strings) --------------------------------
  //
  // One string per column, bowed sideways by its band: a sine-shaped
  // displacement peaking mid-height, alternating direction per string. No
  // waveform source is needed (the app exposes spectrum bands only).

  void _paintStrings(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final accent = _vivid(color);
    final columns = _gridColumns(size, 11, max: 48);
    final values = _values(columns);
    final cell = size.width / columns;
    const steps = 24;

    for (var i = 0; i < columns; i++) {
      final v = values[i].clamp(0.0, 1.0).toDouble();
      final x = (i + 0.5) * cell;
      final bow = cell * 1.8 * v * (i.isEven ? 1 : -1);
      final path = Path();
      for (var s = 0; s <= steps; s++) {
        final l = s / steps;
        final envelope = math.sin(l * math.pi);
        final dx = x + bow * envelope * math.sin(l * math.pi * 2);
        final y = l * size.height;
        if (s == 0) {
          path.moveTo(dx, y);
        } else {
          path.lineTo(dx, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = _levelColor(accent, i / math.max(1, columns - 1))
              .withValues(alpha: 0.55 + 0.45 * v)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, cell * 0.16)
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  // ---- aurora (translucent curtains) -------------------------------------
  //
  // Five curtains, each a filled band whose fold phase and amplitude come
  // from the mids and the band under it. Static per frame: the shape changes
  // only when the music does.

  void _paintAurora(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final accent = _vivid(color);
    final count = _gridColumns(size, 8, max: 120);
    final values = _smooth(_values(count));
    final mid = _bandValue(bands, bands.length ~/ 2, bands.length);

    for (var layer = 0; layer < 5; layer++) {
      final t = layer / 4;
      final baseY = size.height * (0.35 + t * 0.35);
      final amp = size.height * (0.06 + mid * 0.22) * (1 - t * 0.4);
      final path = Path()..moveTo(0, size.height);
      for (var i = 0; i < count; i++) {
        final x = i * size.width / math.max(1, count - 1);
        final v = values[i].clamp(0.0, 1.0).toDouble();
        final y = baseY +
            math.sin(i / count * math.pi * 5 + layer * 1.7) * amp +
            math.sin(i / count * math.pi * 13 - layer) * amp * 0.35 -
            v * size.height * 0.12;
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = _levelColor(accent, 0.25 + t * 0.6)
              .withValues(alpha: 0.10 + mid * 0.12),
      );
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- spectrogram (scrolling heatmap) ------------------------------------
  //
  // One horizontal strip per real frame in `history`, frequency across,
  // newest at the bottom. Intensity is bucketed into a few alpha steps per
  // row so a frame is a handful of batched paths, not thousands of rects.

  void _paintSpectrogram(Canvas canvas, Size size) {
    if (bands.isEmpty || history.isEmpty) return;
    final accent = _vivid(color);
    final columns = _gridColumns(size, 6, max: 160);
    final rowHeight = math.max(2.0, size.height / kVisualizerHistoryCap);
    final rows = math.min(
      history.length,
      math.max(1, (size.height / rowHeight).floor()),
    );
    const buckets = 5;

    for (var r = 0; r < rows; r++) {
      final frame = history[history.length - rows + r];
      final y = size.height - (rows - r) * rowHeight;
      final paths = List<Path>.generate(buckets, (_) => Path());
      for (var i = 0; i < columns; i++) {
        final v = _bandValue(frame, i, columns).clamp(0.0, 1.0).toDouble();
        if (v <= 0.02) continue;
        final bucket = (v * buckets).ceil().clamp(1, buckets) - 1;
        final x = i * size.width / columns;
        paths[bucket].addRect(
          Rect.fromLTWH(x, y, size.width / columns + 0.5, rowHeight),
        );
      }
      for (var b = 0; b < buckets; b++) {
        final level = (b + 1) / buckets;
        canvas.drawPath(
          paths[b],
          Paint()
            ..color = _levelColor(accent, level)
                .withValues(alpha: 0.12 + level * 0.78),
        );
      }
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- meters (three horizontal energy meters) ---------------------------
  //
  // Bass, vocal-range and treble energy as stacked horizontal meters, each
  // filled from its real spectrum slice (the group is a frequency region,
  // not a source separation).

  void _paintMeters(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final accent = _vivid(color);
    const groups = [
      FrequencyGroup.bass,
      FrequencyGroup.vocal,
      FrequencyGroup.treble,
    ];
    final rowHeight = size.height * 0.8 / groups.length;
    final barHeight = rowHeight * 0.55;

    for (var g = 0; g < groups.length; g++) {
      final slice = groupBands(bands, groups[g], bandCount: bands.length);
      final level = slice.isEmpty
          ? 0.0
          : (slice.reduce((a, b) => a + b) / slice.length)
              .clamp(0.0, 1.0)
              .toDouble();
      final top =
          size.height - (g + 1) * rowHeight + (rowHeight - barHeight) / 2;
      final radius = Radius.circular(barHeight / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(0, top, size.width, top + barHeight),
          radius,
        ),
        Paint()..color = track.withValues(alpha: 0.18),
      );
      if (level <= 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(0, top, size.width * level, top + barHeight),
          radius,
        ),
        Paint()..color = _levelColor(accent, g / 2).withValues(alpha: 0.92),
      );
    }
    _trackLine(canvas, size, size.height - 1);
  }

  // ---- diamonds (diamond-cell matrix) ------------------------------------
  //
  // Width-aware columns of diamond cells lit from the baseline with the
  // shared level ramp; the leading diamond is bright.

  void _paintDiamonds(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final accent = _vivid(color);
    final baseline = size.height;
    final maxHeight = size.height * 0.86;
    final columns = _gridColumns(size, 12, max: 160);
    final cell = size.width / columns;
    final rows = (maxHeight / cell).floor().clamp(3, 14);
    final radius = cell * 0.32;
    final values = _values(columns);

    final litPaths = List<Path>.generate(rows, (_) => Path());
    final capPath = Path();

    void addDiamond(Path path, double cx, double cy) {
      path
        ..moveTo(cx, cy - radius)
        ..lineTo(cx + radius, cy)
        ..lineTo(cx, cy + radius)
        ..lineTo(cx - radius, cy)
        ..close();
    }

    for (var i = 0; i < columns; i++) {
      final cx = (i + 0.5) * cell;
      final level = _cellLevel(values[i], rows);
      for (var r = 0; r < level.full; r++) {
        addDiamond(litPaths[r], cx, baseline - (r + 0.5) * cell);
      }
      final hasPartial = level.fraction > 0.02 && level.full < rows;
      if (hasPartial) {
        addDiamond(
          capPath,
          cx,
          baseline - (level.full + level.fraction) * cell,
        );
      } else if (level.full > 0) {
        addDiamond(capPath, cx, baseline - (level.full - 0.5) * cell);
      }
    }

    final paint = Paint()..style = PaintingStyle.fill;
    for (var r = 0; r < rows; r++) {
      paint.color = _levelColor(accent, rows <= 1 ? 0 : r / (rows - 1))
          .withValues(alpha: 0.9);
      canvas.drawPath(litPaths[r], paint);
    }
    canvas.drawPath(
      capPath,
      Paint()
        ..color = Color.lerp(_levelColor(accent, 1), Colors.white, 0.3)!
            .withValues(alpha: 0.95),
    );
    _trackLine(canvas, size, size.height - 1);
  }

  @override
  bool shouldRepaint(covariant _AudioVisualizerPainter oldDelegate) {
    return !listEquals(bands, oldDelegate.bands) ||
        color != oldDelegate.color ||
        track != oldDelegate.track ||
        style != oldDelegate.style ||
        glow != oldDelegate.glow ||
        fill != oldDelegate.fill ||
        history.length != oldDelegate.history.length ||
        !listEquals(peaks, oldDelegate.peaks);
  }
}
