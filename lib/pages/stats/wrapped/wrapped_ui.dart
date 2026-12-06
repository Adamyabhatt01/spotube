import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:spotube/collections/assets.gen.dart';
import 'package:spotube/collections/formatters.dart';
import 'package:spotube/components/image/universal_image.dart';
import 'package:spotube/utils/theme_converter.dart';

/// Shared building blocks for the local Wrapped recap pages.
///
/// Everything is token-driven: fills come from the active shadcn scheme or
/// [ThemeConverter], so light/dark and third-party themes keep working.
/// The layout is a single vertical scroll with responsive card grids; no
/// horizontal carousels, so it stays usable on phones, tablets and desktop.

/// Readable ink for text drawn on [background] (used only for the gradient
/// hero, where the theme's own `primaryForeground` may not match the blend).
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

/// Bold Spotify-Wrapped-style header card: gradient surface, one dominant
/// number, then compact chips for the supporting counts.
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
    this.estimated = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Categorical palette instead of raw primary/secondary: neutral or
    // monochrome themes still get a vivid Wrapped gradient, while the hues
    // stay derived from the active theme.
    final palette = ThemeConverter.chartPalette(
      primary: scheme.primary,
      secondary: scheme.secondary,
      accent: scheme.accent,
      destructive: scheme.destructive,
      brightness: scheme.brightness,
    );
    final start = palette[0];
    final end = palette[2];
    final ink = _inkOn(Color.lerp(start, end, 0.5)!);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [start, end],
        ),
        borderRadius: context.theme.borderRadiusLg,
      ),
      child: Stack(
        children: [
          Positioned(
            right: -24,
            bottom: -32,
            child: Icon(
              icon,
              size: 160,
              color: ink.withValues(alpha: 0.10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: ink),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final headlineWidget = headlineCount == null
                      ? Text(estimated ? '~$headline' : headline)
                          .x5Large()
                          .bold
                          .call(height: 1.05)
                          .ellipsis
                      : AnimatedWrappedCount(
                          value: headlineCount!,
                          format: wrappedCount,
                          duration: const Duration(milliseconds: 1200),
                          builder: (text) => Text(estimated ? '~$text' : text)
                              .x5Large()
                              .bold
                              .call(height: 1.05)
                              .ellipsis,
                        );
                  final textColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.auto_awesome, size: 14, color: ink),
                          const Gap(6),
                          Expanded(
                            child: Text(eyebrow)
                                .xSmall()
                                .semiBold
                                .call(letterSpacing: 1.4)
                                .ellipsis,
                          ),
                          const Text('LOCAL STATS').xSmall().semiBold.call(
                                color: ink.withValues(alpha: 0.75),
                                letterSpacing: 1.2,
                              ),
                        ],
                      ),
                      const Gap(18),
                      Text(year)
                          .xLarge()
                          .semiBold
                          .call(color: ink.withValues(alpha: 0.85)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: headlineWidget,
                      ),
                      Text(headlineUnit)
                          .small
                          .call(color: ink.withValues(alpha: 0.85)),
                      if (chips.isNotEmpty) ...[
                        const Gap(16),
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
                  if (coverImageUrl == null && coverFallbackIcon == null) {
                    return textColumn;
                  }
                  if (constraints.maxWidth < 640) return textColumn;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: textColumn),
                      const Gap(20),
                      RepaintBoundary(
                        child: Container(
                          width: 180,
                          height: 180,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: ink.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF000000)
                                    .withValues(alpha: 0.18),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: coverImageUrl != null
                              ? UniversalImage(
                                  path: coverImageUrl!,
                                  width: 180,
                                  height: 180,
                                  fit: BoxFit.cover,
                                  placeholder:
                                      Assets.images.albumPlaceholder.path,
                                )
                              : Icon(
                                  coverFallbackIcon,
                                  size: 64,
                                  color: ink.withValues(alpha: 0.8),
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: ink.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(chip.icon, size: 13, color: ink),
          const Gap(6),
          if (chip.countValue != null)
            AnimatedWrappedCount(
              value: chip.countValue!,
              format: wrappedCount,
              duration: const Duration(milliseconds: 700),
              builder: (text) => Text(text).small().semiBold.call(color: ink),
            )
          else
            Text(chip.value).small().semiBold.call(color: ink),
          const Gap(4),
          Text(chip.label).xSmall.call(color: ink.withValues(alpha: 0.8)),
        ],
      ),
    );
  }
}

/// Compact KPI tile. Colors cycle through the live chart palette so the grid
/// stays legible in every theme instead of hardcoding Spotify green.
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
    final brightness = Theme.of(context).brightness;
    final fill = ThemeConverter.chartCardFill(accent, brightness);
    final ink = ThemeConverter.chartCardText(accent);

    return WrappedReveal(
      delayMs: revealDelayMs,
      offset: 12,
      child: Card(
        filled: true,
        fillColor: fill,
        borderColor: accent.withValues(alpha: 0.45),
        borderRadius: context.theme.borderRadiusLg,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 16, color: accent),
            const Spacer(),
            if (countValue != null)
              AnimatedWrappedCount(
                value: countValue!,
                format: wrappedCount,
                builder: (text) =>
                    Text(text).large().semiBold.call(color: ink).ellipsis,
              )
            else
              Text(value).large().semiBold.call(color: ink).ellipsis,
            Text(label)
                .xSmall
                .call(color: ink.withValues(alpha: 0.72))
                .ellipsis,
          ],
        ),
      ),
    );
  }
}

/// Section heading with an optional accent bar and trailing hint.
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
      children: [
        if (accent != null) ...[
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Gap(8),
        ],
        Expanded(child: Text(title).large().semiBold),
        if (trailing != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: scheme.muted,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(trailing!).xSmall().muted(),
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
        Card(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          borderRadius: context.theme.borderRadiusLg,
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
                        if (i > 0) const Gap(10),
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
                        const Gap(4),
                        Button.ghost(
                          onPressed: () => expanded.value = !expanded.value,
                          child: Text(
                            expanded.value
                                ? 'Show less'
                                : 'Show all (${items.length})',
                          ).xSmall().muted(),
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
    final brightness = Theme.of(context).brightness;
    final top = rank <= 3;
    final badgeFill =
        top ? ThemeConverter.chartCardFill(accent, brightness) : scheme.muted;
    final badgeInk =
        top ? ThemeConverter.chartCardText(accent) : scheme.mutedForeground;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: badgeFill,
            shape: BoxShape.circle,
            border:
                top ? Border.all(color: accent.withValues(alpha: 0.45)) : null,
          ),
          child: Text('$rank').xSmall().semiBold.call(color: badgeInk),
        ),
        const Gap(8),
        _RankArtwork(
          item: item,
          accent: accent,
          size: rank == 1 ? 52 : 40,
        ),
        const Gap(10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: rank == 1
                        ? Text(item.title).large().semiBold.ellipsis
                        : Text(item.title).small().semiBold.ellipsis,
                  ),
                  const Gap(8),
                  Text(item.metric).xSmall().semiBold,
                ],
              ),
              if (item.subtitle != null && item.subtitle!.isNotEmpty) ...[
                const Gap(1),
                Text(item.subtitle!).xSmall().muted().ellipsis,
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
                builder: (context, value, _) => LinearProgressIndicator(
                  value: value,
                  minHeight: rank == 1 ? 4 : 3,
                  color: accent,
                  backgroundColor: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
        if (item.secondaryMetric != null) ...[
          const Gap(10),
          Text(item.secondaryMetric!).xSmall().muted(),
        ],
      ],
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
    final brightness = Theme.of(context).brightness;
    final fill = ThemeConverter.chartCardFill(accent, brightness);
    final ink = ThemeConverter.chartCardText(accent);

    return RepaintBoundary(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(
            item.circularImage ? size / 2 : 8,
          ),
        ),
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
            : Center(
                child: item.imageLabel != null
                    ? Text(item.imageLabel!).small().semiBold.call(color: ink)
                    : Icon(
                        item.fallbackIcon ?? Icons.music_note,
                        size: 18,
                        color: ink,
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

    return Card(
      padding: const EdgeInsets.all(14),
      borderRadius: context.theme.borderRadiusLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(detail).xSmall().muted()),
              Semantics(
                label: 'Previous hour',
                button: true,
                child: IconButton.ghost(
                  enabled: peakHour != null,
                  icon: const Icon(Icons.chevron_left, size: 20),
                  onPressed: () => selected.value = (selected.value + 23) % 24,
                ),
              ),
              Semantics(
                label: 'Next hour',
                button: true,
                child: IconButton.ghost(
                  enabled: peakHour != null,
                  icon: const Icon(Icons.chevron_right, size: 20),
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
                                  : Duration(
                                      milliseconds: 650 + h * 25,
                                    ),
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
                                    borderRadius: BorderRadius.circular(2),
                                    border: h == selected.value
                                        ? Border.all(
                                            color: base.withValues(
                                              alpha: 0.55,
                                            ),
                                            width: 1.5,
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final h in const [0, 6, 12, 18, 23])
                Text('${h}h').xSmall().muted(),
            ],
          ),
        ],
      ),
    );
  }
}

/// Single big highlight (best month, peak day, …) in the Wrapped palette.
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
    final brightness = Theme.of(context).brightness;
    final fill = ThemeConverter.chartCardFill(accent, brightness);
    final ink = ThemeConverter.chartCardText(accent);

    return Card(
      filled: true,
      fillColor: fill,
      borderColor: accent.withValues(alpha: 0.45),
      borderRadius: context.theme.borderRadiusLg,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: accent),
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label).xSmall.call(color: ink.withValues(alpha: 0.72)),
                Text(value).large().semiBold.call(color: ink).ellipsis,
                Text(detail).xSmall.call(color: ink.withValues(alpha: 0.72)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Big #1 spotlight card for the recap: gradient surface (two palette
/// colours), large cover, and the headline fact under it. Stacked on
/// narrow widths, cover-right on wide ones.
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
    final ink = wrappedInkOn(Color.lerp(from, to, 0.5)!);
    final cover = Transform.rotate(
      angle: -0.03,
      child: RepaintBoundary(
        child: Container(
          width: circularImage ? 132 : 148,
          height: circularImage ? 132 : 148,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(circularImage ? 66 : 16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF000000).withValues(alpha: 0.20),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: imageUrl != null
              ? UniversalImage(
                  path: imageUrl!,
                  width: circularImage ? 132 : 148,
                  height: circularImage ? 132 : 148,
                  fit: BoxFit.cover,
                  placeholder: circularImage
                      ? Assets.images.userPlaceholder.path
                      : Assets.images.albumPlaceholder.path,
                )
              : Center(
                  child: imageLabel != null
                      ? Text(imageLabel!).xLarge().bold.call(color: ink)
                      : Icon(fallbackIcon, size: 56, color: ink),
                ),
        ),
      ),
    );

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [from, to],
        ),
        borderRadius: context.theme.borderRadiusLg,
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final text = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(eyebrow).small.call(
                      color: ink,
                      fontStyle: FontStyle.italic,
                      height: 1.3,
                    ),
                const Gap(8),
                Text(title)
                    .xLarge()
                    .bold
                    .call(color: ink, height: 1.1)
                    .ellipsis,
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const Gap(4),
                  Text(subtitle!)
                      .large
                      .call(color: ink.withValues(alpha: 0.85))
                      .ellipsis,
                ],
                const Gap(10),
                Text(detail)
                    .small()
                    .semiBold
                    .call(color: ink.withValues(alpha: 0.9)),
              ],
            );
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
                const Gap(20),
                cover,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Finished-vs-skipped habit card. The share is derived only from the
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
    final brightness = Theme.of(context).brightness;
    final fill = ThemeConverter.chartCardFill(accent, brightness);
    final ink = ThemeConverter.chartCardText(accent);
    final scheme = Theme.of(context).colorScheme;
    final total = completed + skippedEarly;
    final share = total <= 0 ? 0.0 : completed / total;

    return Card(
      filled: true,
      fillColor: fill,
      borderColor: accent.withValues(alpha: 0.45),
      borderRadius: context.theme.borderRadiusLg,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.fact_check, size: 20, color: accent),
              ),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('LISTENING HABIT')
                        .xSmall
                        .call(color: ink.withValues(alpha: 0.72)),
                    if (total > 0)
                      Text('${(share * 100).round()}% finished')
                          .large()
                          .semiBold
                          .call(color: ink)
                          .ellipsis
                    else
                      const Text('No finished/skipped plays yet')
                          .large()
                          .semiBold
                          .call(color: ink)
                          .ellipsis,
                    Text(
                      total > 0
                          ? '$completed finished · $skippedEarly skipped early'
                          : 'Plays are classified as they end',
                    ).xSmall.call(color: ink.withValues(alpha: 0.72)),
                  ],
                ),
              ),
            ],
          ),
          const Gap(12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Stack(
              children: [
                Container(
                  height: 8,
                  color: scheme.mutedForeground.withValues(alpha: 0.25),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: share),
                  duration: _animationsDisabled(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 800),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: value.clamp(0, 1),
                    child: Container(height: 8, color: accent),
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.muted.withValues(alpha: 0.5),
        borderRadius: context.theme.borderRadiusLg,
        border: Border.all(color: scheme.border.withValues(alpha: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 15, color: scheme.mutedForeground),
          const Gap(8),
          Expanded(child: Text(text).xSmall().muted()),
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
