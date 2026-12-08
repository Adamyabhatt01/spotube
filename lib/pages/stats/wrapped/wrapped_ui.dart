import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:spotube/collections/assets.gen.dart';
import 'package:spotube/collections/formatters.dart';
import 'package:spotube/components/image/universal_image.dart';
import 'package:spotube/pages/stats/wrapped/wrapped_art.dart';
import 'package:spotube/utils/theme_converter.dart';

/// Shared building blocks for the local Wrapped recap pages.
///
/// The recap and the story share one print-shop language: paper, ink,
/// oversized display type, mono captions and cover-sampled colour. Everything
/// still routes through the active shadcn scheme or [ThemeConverter], so
/// light/dark and third-party themes keep working.

/// Readable ink for text drawn on [background] (used for flat colour plates,
/// where the theme's own `primaryForeground` may not match the blend).
Color _inkOn(Color background) => background.computeLuminance() > 0.45
    ? const Color(0xFF000000)
    : const Color(0xFFFFFFFF);

/// Public alias for the story surfaces, which draw text on the same
/// theme-derived gradients as the hero.
Color wrappedInkOn(Color background) => _inkOn(background);

bool _animationsDisabled(BuildContext context) =>
    MediaQuery.of(context).disableAnimations;

/// Counts [value] up from zero and renders each step through [builder]
/// (so callers keep their shadcn text styles). Reduced-motion users get
/// the final value immediately.
class AnimatedWrappedCount extends StatelessWidget {
  final int value;
  final String Function(int) format;
  final Widget Function(String) builder;
  final Duration duration;

  const AnimatedWrappedCount({
    super.key,
    required this.value,
    required this.format,
    required this.builder,
    this.duration = const Duration(milliseconds: 900),
  });

  @override
  Widget build(BuildContext context) {
    final target = math.max(0, value);
    if (_animationsDisabled(context)) return builder(format(target));
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: 0, end: target),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, animated, _) => builder(format(animated)),
    );
  }
}

/// Fade + slight rise entrance. The delay is folded into the tween's
/// interval curve so no controller/lifecycle bookkeeping is needed;
/// mounting far below the fold simply completes before it is seen,
/// which is harmless — the resting state is the final state.
class WrappedReveal extends StatelessWidget {
  final Widget child;
  final int delayMs;
  final double offset;

  const WrappedReveal({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.offset = 20,
  });

  @override
  Widget build(BuildContext context) {
    if (_animationsDisabled(context)) return child;
    const baseMs = 500;
    final totalMs = baseMs + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(delayMs / totalMs, 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(0, (1 - t) * offset),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

class WrappedHeroChip {
  final IconData icon;
  final String value;
  final String label;

  /// Raw count to animate up to; [value] is its resting formatted form.
  final int? countValue;

  const WrappedHeroChip({
    required this.icon,
    required this.value,
    required this.label,
    this.countValue,
  });
}

/// The recap's cover story: one loud poster panel with the year, the big
/// minutes figure and the year's covers as a contact strip. Colours are the
/// live chart palette; type is display + mono, never a dashboard card.
class WrappedHero extends StatelessWidget {
  final String eyebrow;
  final String year;
  final String headline;
  final String headlineUnit;
  final List<WrappedHeroChip> chips;
  final IconData icon;

  /// Raw headline number to count up to (e.g. minutes). When set, it is
  /// formatted with [wrappedCount] at rest instead of [headline].
  final int? headlineCount;

  /// Cover shown beside the headline on wide layouts (desktop split).
  final String? coverImageUrl;
  final IconData? coverFallbackIcon;

  /// A strip of covers from the year. When present it is used instead of
  /// the single [coverImageUrl], so the hero reads as a contact sheet.
  final List<String?> coverUrls;

  /// True when the headline number includes listens estimated from track
  /// length; the value is prefixed with `~` so the number stays honest.
  final bool estimated;

  const WrappedHero({
    super.key,
    required this.eyebrow,
    required this.year,
    required this.headline,
    required this.headlineUnit,
    this.chips = const [],
    this.icon = Icons.auto_awesome,
    this.headlineCount,
    this.coverImageUrl,
    this.coverFallbackIcon,
    this.coverUrls = const [],
    this.estimated = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = ThemeConverter.chartPalette(
      primary: scheme.primary,
      secondary: scheme.secondary,
      accent: scheme.accent,
      destructive: scheme.destructive,
      brightness: scheme.brightness,
    );
    final start = palette[0];
    final end = palette[2];
    final ink = wrappedInkOnPair(start, end);

    final headlineWidget = headlineCount == null
        ? Text(estimated ? '~$headline' : headline)
        : AnimatedWrappedCount(
            value: headlineCount!,
            format: wrappedCount,
            duration: const Duration(milliseconds: 1200),
            builder: (text) => Text(estimated ? '~$text' : text),
          );

    final textColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                border: Border.all(color: ink.withValues(alpha: 0.7)),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Text(eyebrow, style: wrappedMono(size: 9, color: ink)),
            ),
            const Spacer(),
            Text(
              'LOCAL STATS',
              style: wrappedMono(
                size: 9,
                color: ink.withValues(alpha: 0.75),
                letterSpacing: 1.3,
              ),
            ),
          ],
        ),
        const Gap(20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              year,
              style: wrappedDisplay(
                size: 54,
                color: ink.withValues(alpha: 0.92),
                height: 0.9,
                letterSpacing: -2,
              ),
            ),
            const Gap(10),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'THE YEAR\nIN SOUND',
                style: wrappedMono(
                  size: 8,
                  color: ink.withValues(alpha: 0.7),
                  letterSpacing: 1.5,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
        const Gap(10),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: DefaultTextStyle.merge(
            style: wrappedDisplay(
              size: 76,
              color: ink,
              height: 0.9,
              letterSpacing: -3,
            ),
            child: headlineWidget,
          ),
        ),
        const Gap(2),
        Text(
          headlineUnit.toUpperCase(),
          style: wrappedMono(
            size: 10,
            color: ink.withValues(alpha: 0.82),
            letterSpacing: 1.6,
          ),
        ),
        if (chips.isNotEmpty) ...[
          const Gap(18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < chips.length; i++)
                WrappedReveal(
                  delayMs: i * 90,
                  offset: 8,
                  child: _HeroChip(chip: chips[i], ink: ink),
                ),
            ],
          ),
        ],
      ],
    );

    final covers = coverUrls.whereType<String>().toList();
    final hasPlate = covers.isNotEmpty ||
        coverImageUrl != null ||
        coverFallbackIcon != null;

    return ClipRRect(
      borderRadius: context.theme.borderRadiusLg,
      child: Stack(
        children: [
          Positioned.fill(
            child: WrappedScene(
              kind: WrappedSceneKind.bloom,
              from: start,
              to: end,
              ink: ink,
              seed: 13,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (!hasPlate) return textColumn;
                final wide = constraints.maxWidth >= 680;
                final plate = _HeroPlate(
                  ink: ink,
                  coverUrls: covers,
                  coverImageUrl: coverImageUrl,
                  fallbackIcon: coverFallbackIcon ?? icon,
                );
                if (!wide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      textColumn,
                      const Gap(20),
                      Align(alignment: Alignment.centerLeft, child: plate),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: textColumn),
                    const Gap(24),
                    plate,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPlate extends StatelessWidget {
  final Color ink;
  final List<String> coverUrls;
  final String? coverImageUrl;
  final IconData fallbackIcon;

  const _HeroPlate({
    required this.ink,
    required this.coverUrls,
    this.coverImageUrl,
    required this.fallbackIcon,
  });

  @override
  Widget build(BuildContext context) {
    if (coverUrls.isNotEmpty) {
      return Transform.rotate(
        angle: 0.02,
        child: WrappedContactSheet(
          urls: coverUrls,
          ink: ink,
          size: 54,
          maxItems: 4,
        ),
      );
    }
    if (coverImageUrl != null) {
      return Transform.rotate(
        angle: -0.025,
        child: RepaintBoundary(
          child: Container(
            width: 150,
            height: 150,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: ink.withValues(alpha: 0.92),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF000000).withValues(alpha: 0.24),
                  blurRadius: 18,
                  offset: const Offset(0, 9),
                ),
              ],
            ),
            child: UniversalImage(
              path: coverImageUrl!,
              width: 140,
              height: 140,
              fit: BoxFit.cover,
              placeholder: Assets.images.albumPlaceholder.path,
            ),
          ),
        ),
      );
    }
    return Container(
      width: 96,
      height: 96,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ink.withValues(alpha: 0.5), width: 1.4),
      ),
      child: Icon(fallbackIcon, size: 40, color: ink.withValues(alpha: 0.8)),
    );
  }
}

class _HeroChip extends StatelessWidget {
  final WrappedHeroChip chip;
  final Color ink;

  const _HeroChip({required this.chip, required this.ink});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(2),
        border: Border.all(color: ink.withValues(alpha: 0.42), width: 1.1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(chip.icon, size: 12, color: ink),
          const Gap(6),
          if (chip.countValue != null)
            AnimatedWrappedCount(
              value: chip.countValue!,
              format: wrappedCount,
              duration: const Duration(milliseconds: 700),
              builder: (text) => Text(
                text,
                style: wrappedMono(size: 12, color: ink, letterSpacing: 0.4),
              ),
            )
          else
            Text(
              chip.value,
              style: wrappedMono(size: 12, color: ink, letterSpacing: 0.4),
            ),
          const Gap(5),
          Text(
            chip.label.toUpperCase(),
            style: wrappedMono(
              size: 8,
              color: ink.withValues(alpha: 0.78),
              letterSpacing: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Scoreboard stamp for the primary numbers. Paper fill, heavy top rule and
/// a display-face value instead of a rounded pastel dashboard card.
class WrappedStatTile extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color accent;

  /// Raw count to animate up to; [value] is its resting formatted form.
  final int? countValue;

  /// Entrance stagger offset in the KPI grid.
  final int revealDelayMs;

  const WrappedStatTile({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    required this.accent,
    this.countValue,
    this.revealDelayMs = 0,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.foreground;

    return WrappedReveal(
      delayMs: revealDelayMs,
      offset: 12,
      child: RepaintBoundary(
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              accent.withValues(alpha: 0.10),
              scheme.background,
            ),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: scheme.border.withValues(alpha: 0.8)),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: WrappedGrainPainter(
                      ink: ink,
                      seed: label.hashCode & 0x7fffffff,
                      specks: 60,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 4,
                child: ColoredBox(color: accent),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 12, 11, 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            label.toUpperCase(),
                            style: wrappedMono(
                              size: 8,
                              color: ink.withValues(alpha: 0.62),
                              letterSpacing: 1.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Icon(icon, size: 13, color: accent),
                      ],
                    ),
                    const Spacer(),
                    if (countValue != null)
                      AnimatedWrappedCount(
                        value: countValue!,
                        format: wrappedCount,
                        builder: (text) => Text(
                          text,
                          style: wrappedDisplay(
                            size: 25,
                            color: ink,
                            height: 1,
                            letterSpacing: -0.8,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    else
                      Text(
                        value,
                        style: wrappedDisplay(
                          size: 25,
                          color: ink,
                          height: 1,
                          letterSpacing: -0.8,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const Gap(4),
                    Container(
                      width: 18,
                      height: 2,
                      color: accent.withValues(alpha: 0.7),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Section heading set like a zine chapter: display title, mono note.
class WrappedSectionHeader extends StatelessWidget {
  final String title;
  final String? trailing;
  final Color? accent;

  const WrappedSectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (accent != null) ...[
          Container(
            width: 14,
            height: 3,
            margin: const EdgeInsets.only(bottom: 4),
            color: accent,
          ),
          const Gap(8),
        ],
        Expanded(
          child: Text(
            title,
            style: wrappedDisplay(
              size: 21,
              color: scheme.foreground,
              height: 1.05,
              letterSpacing: -0.6,
            ),
          ),
        ),
        if (trailing != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              border: Border.all(color: scheme.border),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Text(
              trailing!,
              style: wrappedMono(
                size: 9,
                color: scheme.mutedForeground,
                letterSpacing: 1,
              ),
            ),
          ),
      ],
    );
  }
}

class WrappedRankItem {
  final String title;
  final String? subtitle;
  final String metric;
  final String? secondaryMetric;

  /// 0..1, relative to the strongest item in the list.
  final double progress;

  /// Cover URL when one is available locally (album art from the listen
  /// snapshot) or from the metadata provider (artist images).
  final String? imageUrl;

  /// Fallback shown in place of the cover: initials for artists, nothing for
  /// tracks/albums (the icon is used then).
  final String? imageLabel;
  final IconData? fallbackIcon;
  final bool circularImage;

  const WrappedRankItem({
    required this.title,
    this.subtitle,
    required this.metric,
    this.secondaryMetric,
    required this.progress,
    this.imageUrl,
    this.imageLabel,
    this.fallbackIcon,
    this.circularImage = false,
  });
}

/// Ranked list card (top songs/artists/albums/stations). Shows the first
/// [collapsedCount] rows with a "Show all" toggle so the recap stays
/// scannable without dropping data.
class WrappedRankedSection extends HookWidget {
  final String title;
  final String emptyLabel;
  final List<WrappedRankItem> items;
  final Color accent;
  final int collapsedCount;

  const WrappedRankedSection({
    super.key,
    required this.title,
    required this.emptyLabel,
    required this.items,
    required this.accent,
    this.collapsedCount = 5,
  });

  @override
  Widget build(BuildContext context) {
    final expanded = useState(false);
    final scheme = Theme.of(context).colorScheme;
    final visible =
        expanded.value ? items : items.take(collapsedCount).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WrappedSectionHeader(
          title: title,
          trailing: items.isEmpty ? null : '${items.length}',
          accent: accent,
        ),
        const Gap(8),
        Container(
          padding: const EdgeInsets.fromLTRB(11, 4, 11, 8),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              scheme.foreground.withValues(alpha: 0.025),
              scheme.background,
            ),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: scheme.border.withValues(alpha: 0.85)),
          ),
          child: items.isEmpty
              ? WrappedEmptyState(message: emptyLabel)
              : AnimatedSize(
                  duration: _animationsDisabled(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Column(
                    children: [
                      for (var i = 0; i < visible.length; i++) ...[
                        if (i > 0)
                          WrappedDashedRule(
                            color: scheme.border.withValues(alpha: 0.65),
                            height: 1,
                            dash: 4,
                            gap: 5,
                          ),
                        WrappedReveal(
                          // Rows mounted by "Show all" animate in on
                          // expand; the collapsed five animate on mount.
                          delayMs: (expanded.value ? i - collapsedCount : i)
                                  .clamp(0, 8) *
                              60,
                          offset: 10,
                          child: _RankedRow(
                            rank: i + 1,
                            item: visible[i],
                            accent: accent,
                          ),
                        ),
                      ],
                      if (items.length > collapsedCount) ...[
                        const Gap(2),
                        Button.ghost(
                          onPressed: () => expanded.value = !expanded.value,
                          child: Text(
                            expanded.value
                                ? 'Show less'
                                : 'Show all (${items.length})',
                            style: wrappedMono(
                              size: 10,
                              color: scheme.mutedForeground,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _RankedRow extends StatelessWidget {
  final int rank;
  final WrappedRankItem item;
  final Color accent;

  const _RankedRow({
    required this.rank,
    required this.item,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final top = rank == 1;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 30,
            child: Text(
              rank.toString().padLeft(2, '0'),
              style: wrappedDisplay(
                size: top ? 24 : 17,
                color: top ? accent : scheme.mutedForeground,
                height: 1,
                letterSpacing: -0.5,
              ),
            ),
          ),
          const Gap(6),
          _RankArtwork(
            item: item,
            accent: accent,
            size: top ? 56 : 44,
          ),
          const Gap(11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        style: top
                            ? wrappedDisplay(
                                size: 16,
                                color: scheme.foreground,
                                height: 1.1,
                                letterSpacing: -0.3,
                              )
                            : TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: scheme.foreground,
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Gap(8),
                    Text(
                      item.metric.toUpperCase(),
                      style: wrappedMono(
                        size: 8,
                        color: top ? accent : scheme.mutedForeground,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
                if (item.subtitle != null && item.subtitle!.isNotEmpty) ...[
                  const Gap(1),
                  Text(
                    item.subtitle!,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.mutedForeground,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const Gap(5),
                TweenAnimationBuilder<double>(
                  tween: Tween(
                    begin: 0,
                    end: item.progress.clamp(0.0, 1.0).toDouble(),
                  ),
                  duration: _animationsDisabled(context)
                      ? Duration.zero
                      : Duration(milliseconds: 650 + (rank - 1) * 70),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => Container(
                    height: top ? 4 : 3,
                    alignment: Alignment.centerLeft,
                    color: scheme.foreground.withValues(alpha: 0.09),
                    child: FractionallySizedBox(
                      widthFactor: value.clamp(0, 1),
                      heightFactor: 1,
                      child: ColoredBox(color: accent),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (item.secondaryMetric != null) ...[
            const Gap(9),
            Text(
              item.secondaryMetric!,
              style: wrappedMono(
                size: 9,
                color: scheme.mutedForeground,
                letterSpacing: 0.6,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RankArtwork extends StatelessWidget {
  final WrappedRankItem item;
  final Color accent;
  final double size;

  const _RankArtwork({
    required this.item,
    required this.accent,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return RepaintBoundary(
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: scheme.foreground.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(item.circularImage ? size : 2),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(item.circularImage ? size : 1),
          child: item.imageUrl != null
              ? UniversalImage(
                  path: item.imageUrl!,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  placeholder: item.circularImage
                      ? Assets.images.userPlaceholder.path
                      : Assets.images.albumPlaceholder.path,
                )
              : ColoredBox(
                  color: Color.alphaBlend(
                    accent.withValues(alpha: 0.16),
                    scheme.background,
                  ),
                  child: Center(
                    child: item.imageLabel != null
                        ? Text(
                            item.imageLabel!,
                            style: wrappedDisplay(
                              size: size * 0.28,
                              color: scheme.foreground,
                              height: 1,
                            ),
                          )
                        : Icon(
                            item.fallbackIcon ?? Icons.music_note,
                            size: size * 0.42,
                            color: accent,
                          ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// 24-bar listening clock. Bars grow in with a per-hour stagger; the
/// selected hour (peak by default) is readable as text — colour is never
/// the only indicator — and every bar carries a semantic label. Tap or
/// hover selects an hour; the ‹ › steppers give mobile users a >=48px
/// target next to the readout, since 24 slim bars are far too thin.
class WrappedListeningClock extends HookWidget {
  /// Plays per local hour, 0..23.
  final List<int> playsByHour;

  /// Measured listening ms per local hour, 0..23, when available.
  final List<int>? listenedMsByHour;

  /// Bar hue; the theme primary is used when omitted.
  final Color? accent;

  const WrappedListeningClock({
    super.key,
    required this.playsByHour,
    this.listenedMsByHour,
    this.accent,
  });

  static String hourLabel(int hour) => '${hour.toString().padLeft(2, '0')}:00';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final plays = List<int>.generate(
      24,
      (h) => h < playsByHour.length ? playsByHour[h] : 0,
    );
    final listened = List<int>.generate(
      24,
      (h) => listenedMsByHour != null && h < listenedMsByHour!.length
          ? listenedMsByHour![h]
          : 0,
    );
    final maxPlays = plays.fold<int>(0, (m, v) => math.max(m, v));
    final peakHour = maxPlays == 0 ? null : plays.indexOf(maxPlays);
    final base = accent ?? scheme.primary;
    final selected = useState<int>(peakHour ?? 0);
    final disabled = _animationsDisabled(context);

    // A new data window (year switch) re-seeds the selection at its peak.
    useEffect(() {
      selected.value = peakHour ?? 0;
      return null;
    }, [plays.join(','), peakHour]);

    final selectedMs = listened[selected.value];
    final detail = peakHour == null
        ? 'No hour data recorded yet.'
        : '${hourLabel(selected.value)} · ${plays[selected.value]} plays'
            '${selectedMs > 0 ? ' · ${wrappedMinutes(selectedMs)}m' : ''}'
            '${selected.value == peakHour ? ' · peak' : ''}';

    return Container(
      padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          scheme.foreground.withValues(alpha: 0.025),
          scheme.background,
        ),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: scheme.border.withValues(alpha: 0.85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'BY THE HOUR',
                style: wrappedMono(
                  size: 8,
                  color: scheme.mutedForeground,
                  letterSpacing: 1.2,
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  detail,
                  style: wrappedMono(
                    size: 9,
                    color: scheme.foreground,
                    letterSpacing: 0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                ),
              ),
              const Gap(2),
              Semantics(
                label: 'Previous hour',
                button: true,
                child: IconButton.ghost(
                  enabled: peakHour != null,
                  icon: const Icon(Icons.chevron_left, size: 18),
                  onPressed: () => selected.value = (selected.value + 23) % 24,
                ),
              ),
              Semantics(
                label: 'Next hour',
                button: true,
                child: IconButton.ghost(
                  enabled: peakHour != null,
                  icon: const Icon(Icons.chevron_right, size: 18),
                  onPressed: () => selected.value = (selected.value + 1) % 24,
                ),
              ),
            ],
          ),
          const Gap(8),
          SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var h = 0; h < 24; h++)
                  Expanded(
                    child: Semantics(
                      label: '${hourLabel(h)}, ${plays[h]} plays',
                      selected: h == selected.value,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onEnter: (_) => selected.value = h,
                        child: GestureDetector(
                          onTap: () => selected.value = h,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: disabled
                                  ? Duration.zero
                                  : Duration(milliseconds: 650 + h * 25),
                              curve: Curves.easeOutCubic,
                              builder: (context, t, _) {
                                final fraction =
                                    maxPlays == 0 ? 0.0 : plays[h] / maxPlays;
                                return Container(
                                  height:
                                      maxPlays == 0 ? 2 : 4 + 88 * fraction * t,
                                  decoration: BoxDecoration(
                                    color: h == selected.value
                                        ? base
                                        : Color.lerp(
                                            base.withValues(alpha: 0.16),
                                            base.withValues(alpha: 0.7),
                                            fraction,
                                          ),
                                    borderRadius: BorderRadius.circular(1),
                                    border: h == selected.value
                                        ? Border.all(
                                            color: scheme.foreground
                                                .withValues(alpha: 0.5),
                                            width: 1,
                                          )
                                        : null,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Gap(6),
          WrappedDashedRule(
            color: scheme.border.withValues(alpha: 0.7),
            height: 1,
            dash: 4,
            gap: 5,
          ),
          const Gap(5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final h in const [0, 6, 12, 18, 23])
                Text(
                  h.toString().padLeft(2, '0'),
                  style: wrappedMono(
                    size: 8,
                    color: scheme.mutedForeground,
                    letterSpacing: 0.6,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Single big highlight (best month, peak day, …) in the Wrapped palette.
/// A printed slip with a heavy accent edge, not a filled pastel card.
class WrappedHighlightCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final Color accent;

  const WrappedHighlightCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: 0.055),
          scheme.background,
        ),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: scheme.border.withValues(alpha: 0.85)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: accent,
              child: SizedBox(
                width: 5,
                child: Center(
                  child: Icon(icon, size: 15, color: Colors.transparent),
                ),
              ),
            ),
            const Gap(11),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 13, color: accent),
                        const Gap(5),
                        Text(
                          label.toUpperCase(),
                          style: wrappedMono(
                            size: 8,
                            color: scheme.mutedForeground,
                            letterSpacing: 1.15,
                          ),
                        ),
                      ],
                    ),
                    const Gap(3),
                    Text(
                      value,
                      style: wrappedDisplay(
                        size: 18,
                        color: scheme.foreground,
                        height: 1.08,
                        letterSpacing: -0.4,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const Gap(2),
                    Text(
                      detail,
                      style: wrappedMono(
                        size: 9,
                        color: scheme.mutedForeground,
                        letterSpacing: 0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Big #1 spotlight card for the recap: a printed cover plate over the
/// cover-derived palette, with the headline fact underneath.
class WrappedTopSpotlight extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String? subtitle;
  final String detail;
  final String? imageUrl;
  final String? imageLabel;
  final IconData fallbackIcon;
  final bool circularImage;
  final Color from;
  final Color to;

  const WrappedTopSpotlight({
    super.key,
    required this.eyebrow,
    required this.title,
    this.subtitle,
    required this.detail,
    this.imageUrl,
    this.imageLabel,
    this.fallbackIcon = Icons.music_note,
    this.circularImage = false,
    required this.from,
    required this.to,
  });

  @override
  Widget build(BuildContext context) {
    final ink = wrappedInkOnPair(from, to);
    const coverSize = 158.0;
    final cover = Transform.rotate(
      angle: -0.025,
      child: RepaintBoundary(
        child: Container(
          width: coverSize,
          height: coverSize,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 0.94),
            borderRadius:
                BorderRadius.circular(circularImage ? coverSize : 2),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF000000).withValues(alpha: 0.24),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius:
                BorderRadius.circular(circularImage ? coverSize : 1),
            child: imageUrl != null
                ? UniversalImage(
                    path: imageUrl!,
                    width: coverSize,
                    height: coverSize,
                    fit: BoxFit.cover,
                    placeholder: circularImage
                        ? Assets.images.userPlaceholder.path
                        : Assets.images.albumPlaceholder.path,
                  )
                : ColoredBox(
                    color: ink.withValues(alpha: 0.12),
                    child: Center(
                      child: imageLabel != null
                          ? Text(
                              imageLabel!,
                              style: wrappedDisplay(
                                size: 40,
                                color: ink,
                                height: 1,
                              ),
                            )
                          : Icon(fallbackIcon, size: 50, color: ink),
                    ),
                  ),
          ),
        ),
      ),
    );

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: wrappedScript(size: 25, color: ink.withValues(alpha: 0.92)),
        ),
        const Gap(4),
        Text(
          title,
          style: wrappedDisplay(
            size: 32,
            color: ink,
            height: 0.98,
            letterSpacing: -1.1,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const Gap(6),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 15,
              color: ink.withValues(alpha: 0.86),
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        const Gap(12),
        WrappedDashedRule(color: ink.withValues(alpha: 0.35)),
        const Gap(8),
        Text(
          detail.toUpperCase(),
          style: wrappedMono(
            size: 10,
            color: ink.withValues(alpha: 0.92),
            letterSpacing: 1.2,
          ),
        ),
      ],
    );

    return ClipRRect(
      borderRadius: context.theme.borderRadiusLg,
      child: Stack(
        children: [
          Positioned.fill(
            child: WrappedScene(
              kind: WrappedSceneKind.duotone,
              from: from,
              to: to,
              ink: ink,
              imageUrl: imageUrl,
              circularImage: circularImage,
              seed: 21,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 560) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [cover, const Gap(16), text],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: text),
                    const Gap(24),
                    cover,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Finished-vs-skipped habit slip. The share is derived only from the
/// two classified outcomes the provider reports; the label says so.
class WrappedHabitCard extends StatelessWidget {
  final int completed;
  final int skippedEarly;
  final Color accent;

  const WrappedHabitCard({
    super.key,
    required this.completed,
    required this.skippedEarly,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = completed + skippedEarly;
    final share = total <= 0 ? 0.0 : completed / total;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: 0.06),
          scheme.background,
        ),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: scheme.border.withValues(alpha: 0.85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(height: 4, color: accent),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.fact_check, size: 14, color: accent),
                    const Gap(6),
                    Text(
                      'LISTENING HABIT',
                      style: wrappedMono(
                        size: 8,
                        color: scheme.mutedForeground,
                        letterSpacing: 1.15,
                      ),
                    ),
                  ],
                ),
                const Gap(6),
                if (total > 0)
                  Text(
                    '${(share * 100).round()}% finished',
                    style: wrappedDisplay(
                      size: 26,
                      color: scheme.foreground,
                      height: 1,
                      letterSpacing: -0.9,
                    ),
                  )
                else
                  Text(
                    'No finished/skipped plays yet',
                    style: wrappedDisplay(
                      size: 17,
                      color: scheme.foreground,
                      height: 1.1,
                      letterSpacing: -0.3,
                    ),
                  ),
                const Gap(4),
                Text(
                  total > 0
                      ? '$completed finished · $skippedEarly skipped early'
                      : 'Plays are classified as they end',
                  style: wrappedMono(
                    size: 9,
                    color: scheme.mutedForeground,
                    letterSpacing: 0.2,
                  ),
                ),
                const Gap(11),
                Container(
                  height: 8,
                  color: scheme.foreground.withValues(alpha: 0.1),
                  alignment: Alignment.centerLeft,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: share),
                    duration: _animationsDisabled(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 800),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) => FractionallySizedBox(
                      widthFactor: value.clamp(0, 1),
                      heightFactor: 1,
                      child: ColoredBox(color: accent),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class WrappedEmptyState extends StatelessWidget {
  final String message;

  const WrappedEmptyState({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Icon(Icons.music_off, size: 24, color: scheme.mutedForeground),
          const Gap(8),
          Text(message).small().muted().textCenter,
        ],
      ),
    );
  }
}

/// The honest-scope note every Wrapped page must keep: local-only data,
/// provider-dependent fields only when available, nothing invented.
class WrappedLocalOnlyNote extends StatelessWidget {
  final String text;

  const WrappedLocalOnlyNote({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: scheme.muted.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: scheme.border.withValues(alpha: 0.7)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 13, color: scheme.mutedForeground),
          const Gap(8),
          Expanded(
            child: Text(
              text,
              style: wrappedMono(
                size: 9,
                color: scheme.mutedForeground,
                letterSpacing: 0.1,
                height: 1.45,
                weight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact number for KPI values (1.2K rather than 1234).
String wrappedCount(int value) => compactNumberFormatter.format(value);

/// Minutes from milliseconds, rounded, never negative.
String wrappedMinutes(int ms) => math.max(0, (ms / 60000).round()).toString();

/// Compact duration from milliseconds: `47m`, `3h`, `3h 12m`.
String wrappedDuration(int ms) {
  final minutes = math.max(0, (ms / 60000).round());
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (hours <= 0) return '${rest}m';
  if (rest == 0) return '${hours}h';
  return '${hours}h ${rest}m';
}

/// Longest run of consecutive ISO `YYYY-MM-DD` days (duplicates ignored).
int wrappedLongestStreak(Iterable<String> isoDates) {
  final days = <DateTime>[];
  for (final raw in isoDates) {
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) {
      days.add(DateTime(parsed.year, parsed.month, parsed.day));
    }
  }
  if (days.isEmpty) return 0;
  days.sort();
  var longest = 1;
  var run = 1;
  for (var i = 1; i < days.length; i++) {
    final diff = days[i].difference(days[i - 1]).inDays;
    if (diff == 1) {
      run++;
    } else if (diff > 1) {
      run = 1;
    }
    longest = math.max(longest, run);
  }
  return longest;
}

const _wrappedMonthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// `2026-03` -> `March 2026`; returns the input when it is not `yyyy-MM`.
String wrappedMonthLabel(String yyyyMm) {
  final parts = yyyyMm.split('-');
  if (parts.length < 2) return yyyyMm;
  final month = int.tryParse(parts[1]);
  if (month == null || month < 1 || month > 12) return yyyyMm;
  return '${_wrappedMonthNames[month - 1]} ${parts[0]}';
}

/// Local `Month YYYY` for an epoch-ms instant.
String wrappedMonthYear(int epochMs) {
  final local = DateTime.fromMillisecondsSinceEpoch(epochMs).toLocal();
  final month = local.month.toString().padLeft(2, '0');
  return wrappedMonthLabel('${local.year}-$month');
}

/// Largest value in [values], 0 when empty.
int wrappedMax(Iterable<int> values) =>
    values.fold(0, (m, v) => math.max(m, v));

/// 0..1 share of [value] in [max], safe for empty lists.
double wrappedRatio(int value, int max) => max <= 0 ? 0 : value / max;

/// Human-readable artist list from the stored JSON array snapshot
/// (`["A","B"]` -> `A, B`). Falls back to the raw string when it is not JSON.
String wrappedArtistNames(String? rawJson) {
  if (rawJson == null || rawJson.isEmpty) return '';
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is List) {
      return decoded
          .whereType<String>()
          .where((name) => name.isNotEmpty)
          .join(', ');
    }
  } catch (_) {
    // Not JSON: legacy rows may store a plain string.
  }
  return rawJson;
}

/// Initials for the artist avatar fallback ("Arpit Bala" -> "AB").
String wrappedInitials(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  final first = parts.first.substring(0, 1);
  final last = parts.length > 1 ? parts.last.substring(0, 1) : '';
  return (first + last).toUpperCase();
}
