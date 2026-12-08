import 'dart:math' as math;
import 'dart:ui' show ColorFilter, ImageFilter;

import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/assets.gen.dart';
import 'package:spotube/components/image/universal_image.dart';

/// Shared art direction for Wrapped: a small print shop inside the app.
///
/// The story and the recap both use this file, so a chapter card and its
/// companion recap section share one language: paper grain, halftone fields,
/// misregistered ink, duotone covers and one loud display face. Colours still
/// arrive from the active cover/theme; nothing here hardcodes a brand.
const wrappedDisplayFamily = 'Archivo Black';

/// Poster display voice. Archivo Black ships one weight, so callers choose
/// scale and letter-spacing instead of weight.
TextStyle wrappedDisplay({
  double size = 48,
  Color? color,
  double height = 0.95,
  double letterSpacing = -1.8,
}) {
  return TextStyle(
    fontFamily: wrappedDisplayFamily,
    fontSize: size,
    height: height,
    letterSpacing: letterSpacing,
    fontWeight: FontWeight.w400,
    color: color,
  );
}

/// Printed-label voice: bundled mono, used for eyebrows, facts and captions.
TextStyle wrappedMono({
  double size = 11,
  Color? color,
  FontWeight weight = FontWeight.w600,
  double letterSpacing = 1.6,
  double height = 1.2,
}) {
  return TextStyle(
    fontFamily: 'Ubuntu Mono',
    fontSize: size,
    fontWeight: weight,
    letterSpacing: letterSpacing,
    height: height,
    color: color,
  );
}

/// Handwritten marginalia: the bundled Cookie script, used sparingly.
TextStyle wrappedScript({
  double size = 32,
  Color? color,
  double height = 1.1,
}) {
  return TextStyle(
    fontFamily: 'Cookie',
    fontSize: size,
    fontWeight: FontWeight.w500,
    height: height,
    color: color,
  );
}

/// Ink for text sitting on a two-stop scene.
///
/// The old midpoint check could land on a colour that is neither clearly
/// light nor clearly dark. Compare the average luminance against both black
/// and white and pick the side with the healthier contrast; scenes add a
/// low scrim on top when a cover palette is unusually flat.
Color wrappedInkOnPair(Color from, Color to) {
  final average = (from.computeLuminance() + to.computeLuminance()) / 2;
  final onWhite = 1.05 / (average + 0.05);
  final onBlack = (average + 0.05) / 0.05;
  return onWhite >= onBlack ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
}

/// Opposite of [ink], used for the scene scrim and print overprints.
Color wrappedScrimColor(Color ink) =>
    ink.computeLuminance() > 0.5 ? const Color(0xFF000000) : const Color(0xFFFFFFFF);

/// A colour filter that maps luminance onto two print inks.
ColorFilter wrappedDuotoneFilter(Color dark, Color light) {
  const lumaR = 0.2126;
  const lumaG = 0.7152;
  const lumaB = 0.0722;
  final dr = light.r - dark.r;
  final dg = light.g - dark.g;
  final db = light.b - dark.b;
  return ColorFilter.matrix(<double>[
    dr * lumaR, dr * lumaG, dr * lumaB, 0, dark.r * 255,
    dg * lumaR, dg * lumaG, dg * lumaB, 0, dark.g * 255,
    db * lumaR, db * lumaG, db * lumaB, 0, dark.b * 255,
    0, 0, 0, 1, 0,
  ]);
}

/// The scene behind a story chapter. One scene is a gradient plus a printed
/// texture; cover chapters additionally show the artwork as a duotone plate
/// so the music stays visible instead of disappearing under a flat wash.
enum WrappedSceneKind {
  bloom,
  stamp,
  ticket,
  contact,
  duotone,
  dial,
  ledger,
  wave,
  poster,
}

class WrappedScene extends StatelessWidget {
  final WrappedSceneKind kind;
  final Color from;
  final Color to;
  final Color ink;
  final String? imageUrl;
  final bool circularImage;
  final int seed;
  final bool showScrim;

  const WrappedScene({
    super.key,
    required this.kind,
    required this.from,
    required this.to,
    required this.ink,
    this.imageUrl,
    this.circularImage = false,
    this.seed = 4,
    this.showScrim = true,
  });

  @override
  Widget build(BuildContext context) {
    final showsPlate = imageUrl != null &&
        (kind == WrappedSceneKind.duotone ||
            kind == WrappedSceneKind.contact ||
            kind == WrappedSceneKind.ticket);
    final dark = Color.lerp(from, const Color(0xFF000000), 0.42)!;
    final light = Color.lerp(to, const Color(0xFFFFFFFF), 0.18)!;

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [from, to],
              ),
            ),
          ),
          if (showsPlate)
            Positioned.fill(
              child: WrappedDuotoneImage(
                url: imageUrl!,
                dark: dark,
                light: light,
                opacity: kind == WrappedSceneKind.ticket ? 0.38 : 0.52,
                blurSigma: kind == WrappedSceneKind.contact ? 18 : 10,
                alignment: kind == WrappedSceneKind.ticket
                    ? Alignment.topCenter
                    : Alignment.center,
                scale: 1.18,
              ),
            ),
          Positioned.fill(
            child: CustomPaint(
              painter: _WrappedScenePainter(kind: kind, ink: ink, seed: seed),
            ),
          ),
          Positioned.fill(
            child: CustomPaint(
              painter: WrappedGrainPainter(ink: ink, seed: seed + 11),
            ),
          ),
          // A whisper of opposite ink over everything keeps text readable
          // on flat/pastel covers without killing the cover colour.
          if (showScrim)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        wrappedScrimColor(ink).withValues(alpha: 0.04),
                        wrappedScrimColor(ink).withValues(alpha: 0.12),
                        wrappedScrimColor(ink).withValues(alpha: 0.24),
                      ],
                      stops: const [0, 0.5, 1],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Cover run as a two-ink print. The optional blur is for backdrops; the
/// crisp version is used by the cover cards themselves.
class WrappedDuotoneImage extends StatelessWidget {
  final String url;
  final Color dark;
  final Color light;
  final double opacity;
  final double blurSigma;
  final double scale;
  final Alignment alignment;

  const WrappedDuotoneImage({
    super.key,
    required this.url,
    required this.dark,
    required this.light,
    this.opacity = 0.6,
    this.blurSigma = 0,
    this.scale = 1,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth ? constraints.maxWidth : null;
        final height =
            constraints.hasBoundedHeight ? constraints.maxHeight : null;
        Widget image = UniversalImage(
          path: url,
          width: width,
          height: height,
          fit: BoxFit.cover,
          placeholder: Assets.images.albumPlaceholder.path,
        );
        if (blurSigma > 0) {
          image = ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: image,
          );
        }
        return ClipRect(
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(
              scale: scale,
              alignment: alignment,
              child: ColorFiltered(
                colorFilter: wrappedDuotoneFilter(dark, light),
                child: image,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A strip of small covers with a contact-sheet print border. This is the
/// connective tissue between chapters: the same covers come back in the
/// intro, the countdown and the poster.
class WrappedContactSheet extends StatelessWidget {
  final List<String?> urls;
  final double size;
  final Color ink;
  final int maxItems;
  final bool circular;

  const WrappedContactSheet({
    super.key,
    required this.urls,
    required this.ink,
    this.size = 46,
    this.maxItems = 6,
    this.circular = false,
  });

  @override
  Widget build(BuildContext context) {
    final visible = urls.take(maxItems).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < visible.length; i++)
          Padding(
            padding: EdgeInsets.only(right: i == visible.length - 1 ? 0 : 6),
            child: Transform.rotate(
              angle: (i.isEven ? -1 : 1) * 0.025,
              child: Container(
                width: size,
                height: size,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: ink.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(circular ? size : 3),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF000000).withValues(alpha: 0.18),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius:
                      BorderRadius.circular(circular ? size : 2),
                  child: visible[i] == null
                      ? Container(
                          color: ink.withValues(alpha: 0.12),
                          child: Icon(
                            Icons.music_note,
                            size: size * 0.4,
                            color: ink.withValues(alpha: 0.8),
                          ),
                        )
                      : UniversalImage(
                          path: visible[i]!,
                          width: size,
                          height: size,
                          fit: BoxFit.cover,
                          placeholder: circular
                              ? Assets.images.userPlaceholder.path
                              : Assets.images.albumPlaceholder.path,
                        ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A piece of translucent tape for posters and hero cards.
class WrappedTape extends StatelessWidget {
  final Color ink;
  final double width;
  final double height;
  final double angle;

  const WrappedTape({
    super.key,
    required this.ink,
    this.width = 120,
    this.height = 20,
    this.angle = -0.04,
  });

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: angle,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: ink.withValues(alpha: 0.16),
          border: Border.symmetric(
            horizontal: BorderSide(color: ink.withValues(alpha: 0.08)),
          ),
        ),
      ),
    );
  }
}

/// A dashed print rule: the perforation between ticket halves, a receipt
/// tear line, the dotted rules inside a ledger. Painted, not a Row of
/// dashes, so it stays crisp at any width.
class WrappedDashedRule extends StatelessWidget {
  final Color color;
  final double height;
  final double dash;
  final double gap;

  const WrappedDashedRule({
    super.key,
    required this.color,
    this.height = 1,
    this.dash = 6,
    this.gap = 4,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _WrappedDashedRulePainter(
          color: color,
          dash: dash,
          gap: gap,
          thickness: height,
        ),
      ),
    );
  }
}

class _WrappedDashedRulePainter extends CustomPainter {
  final Color color;
  final double dash;
  final double gap;
  final double thickness;

  const _WrappedDashedRulePainter({
    required this.color,
    required this.dash,
    required this.gap,
    required this.thickness,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = thickness;
    for (var x = 0.0; x < size.width; x += dash + gap) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + dash, size.width), size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WrappedDashedRulePainter old) =>
      old.color != color ||
      old.dash != dash ||
      old.gap != gap ||
      old.thickness != thickness;
}

/// A print stamp for ranks, labels and small facts.
class WrappedStamp extends StatelessWidget {
  final String text;
  final Color ink;
  final bool filled;
  final double fontSize;

  const WrappedStamp({
    super.key,
    required this.text,
    required this.ink,
    this.filled = false,
    this.fontSize = 11,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? ink : Colors.transparent,
        borderRadius: BorderRadius.circular(2),
        border: Border.all(color: ink.withValues(alpha: 0.55), width: 1.2),
      ),
      child: Text(
        text,
        style: wrappedMono(
          size: fontSize,
          weight: FontWeight.w700,
          letterSpacing: 1.4,
          color: filled
              ? ink.computeLuminance() > 0.5
                  ? const Color(0xFF000000)
                  : const Color(0xFFFFFFFF)
              : ink,
        ),
      ),
    );
  }
}

/// Static paper grain. Painted once per scene under a RepaintBoundary.
class WrappedGrainPainter extends CustomPainter {
  final Color ink;
  final int seed;
  final int specks;

  const WrappedGrainPainter({
    required this.ink,
    this.seed = 7,
    this.specks = 900,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    final paint = Paint();
    for (var i = 0; i < specks; i++) {
      final alpha = 0.02 + random.nextDouble() * 0.045;
      paint.color = (random.nextBool() ? ink : const Color(0xFF000000))
          .withValues(alpha: alpha);
      canvas.drawCircle(
        Offset(random.nextDouble() * size.width, random.nextDouble() * size.height),
        0.6 + random.nextDouble() * 0.9,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(WrappedGrainPainter old) =>
      old.ink != ink || old.seed != seed || old.specks != specks;
}

class _WrappedScenePainter extends CustomPainter {
  final WrappedSceneKind kind;
  final Color ink;
  final int seed;

  const _WrappedScenePainter({
    required this.kind,
    required this.ink,
    required this.seed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    final paint = Paint()..color = ink.withValues(alpha: 0.10);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = ink.withValues(alpha: 0.22);

    switch (kind) {
      case WrappedSceneKind.bloom:
        canvas.drawCircle(
          Offset(size.width * 0.84, size.height * 0.12),
          size.width * 0.34,
          Paint()..color = ink.withValues(alpha: 0.08),
        );
        canvas.drawCircle(
          Offset(size.width * 0.84, size.height * 0.12),
          size.width * 0.235,
          stroke,
        );
        for (var i = 0; i < 14; i++) {
          final angle = (i / 14) * math.pi * 2;
          final start = Offset(size.width * 0.84, size.height * 0.12) +
              Offset(math.cos(angle), math.sin(angle)) * size.width * 0.25;
          final end = Offset(size.width * 0.84, size.height * 0.12) +
              Offset(math.cos(angle), math.sin(angle)) * size.width * 0.46;
          canvas.drawLine(start, end, stroke);
        }
      case WrappedSceneKind.stamp:
        _halftone(canvas, size, ink, Offset(size.width * 0.56, -8),
            size.width * 0.8, size.width * 0.45, 10.5);
        canvas.drawRect(
          Rect.fromLTWH(-12, size.height * 0.76, size.width * 0.7, 28),
          paint,
        );
      case WrappedSceneKind.ticket:
        canvas.drawLine(
          Offset(0, size.height * 0.24),
          Offset(size.width, size.height * 0.24),
          stroke,
        );
        canvas.drawLine(
          Offset(0, size.height * 0.76),
          Offset(size.width, size.height * 0.76),
          stroke,
        );
        _halftone(canvas, size, ink, Offset(size.width * 0.7, size.height * 0.76),
            size.width * 0.42, size.height * 0.3, 14);
      case WrappedSceneKind.contact:
        _halftone(canvas, size, ink, const Offset(-10, -10), size.width * 0.5,
            size.height * 0.42, 12);
        canvas.drawLine(
          Offset(size.width * 0.9, 0),
          Offset(size.width * 0.9, size.height),
          stroke,
        );
      case WrappedSceneKind.duotone:
        canvas.drawRect(
          Rect.fromLTWH(size.width * 0.58, -20, size.width * 0.5,
              size.height * 0.52),
          Paint()..color = ink.withValues(alpha: 0.07),
        );
        canvas.drawLine(
          Offset(size.width * 0.08, size.height * 0.88),
          Offset(size.width * 0.92, size.height * 0.88),
          stroke,
        );
      case WrappedSceneKind.dial:
        final center = Offset(size.width * 0.5, size.height * 0.55);
        final radius = math.min(size.width, size.height) * 0.37;
        canvas.drawCircle(center, radius, stroke);
        canvas.drawCircle(
          center,
          radius * 0.72,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = ink.withValues(alpha: 0.1),
        );
        for (var h = 0; h < 24; h++) {
          final angle = -math.pi / 2 + (h / 24) * math.pi * 2;
          final inner = center + Offset(math.cos(angle), math.sin(angle)) *
              radius * 0.86;
          final outer = center + Offset(math.cos(angle), math.sin(angle)) *
              radius * 0.94;
          canvas.drawLine(inner, outer, stroke);
        }
      case WrappedSceneKind.ledger:
        for (var y = 36.0; y < size.height; y += 34) {
          canvas.drawLine(
            Offset(18, y),
            Offset(size.width - 18, y),
            Paint()
              ..color = ink.withValues(alpha: 0.10)
              ..strokeWidth = 1,
          );
        }
        canvas.drawLine(
          Offset(size.width * 0.16, 0),
          Offset(size.width * 0.16, size.height),
          stroke,
        );
      case WrappedSceneKind.wave:
        for (var layer = 0; layer < 3; layer++) {
          final path = Path()..moveTo(0, size.height * (0.68 + layer * 0.07));
          for (var x = 0.0; x <= size.width; x += 8) {
            final y = size.height * (0.68 + layer * 0.07) +
                math.sin(x / size.width * math.pi * 4 + layer) * 14;
            path.lineTo(x, y);
          }
          canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = ink.withValues(alpha: 0.16 - layer * 0.035),
          );
        }
        canvas.drawPath(
          Path()
            ..addOval(Rect.fromCircle(
              center: Offset(size.width * 0.82, size.height * 0.2),
              radius: size.width * 0.16,
            )),
          Paint()..color = ink.withValues(alpha: 0.07),
        );
      case WrappedSceneKind.poster:
        canvas.drawCircle(
          Offset(size.width * 0.9, size.height * 0.08),
          size.width * 0.42,
          Paint()..color = ink.withValues(alpha: 0.06),
        );
        _halftone(canvas, size, ink, Offset(size.width * 0.48, size.height * 0.72),
            size.width * 0.56, size.height * 0.28, 13);
        canvas.drawLine(
          Offset(size.width * 0.1, size.height * 0.16),
          Offset(size.width * 0.1, size.height * 0.84),
          stroke,
        );
    }

    // One tiny registration mark, like a print sheet would carry.
    final cross = Offset(size.width * 0.92, size.height * 0.92);
    canvas.drawLine(cross - const Offset(5, 0), cross + const Offset(5, 0),
        stroke);
    canvas.drawLine(cross - const Offset(0, 5), cross + const Offset(0, 5),
        stroke);
    if (random.nextBool()) {
      canvas.drawCircle(cross, 2, stroke);
    }
  }

  void _halftone(Canvas canvas, Size size, Color ink, Offset origin,
      double width, double height, double pitch) {
    final paint = Paint()..color = ink.withValues(alpha: 0.10);
    for (var y = origin.dy; y < origin.dy + height; y += pitch) {
      for (var x = origin.dx; x < origin.dx + width; x += pitch) {
        final offset = ((y / pitch).round().isEven) ? pitch / 2 : 0.0;
        canvas.drawCircle(Offset(x + offset, y), 1.05, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_WrappedScenePainter old) =>
      old.kind != kind || old.ink != ink || old.seed != seed;
}
