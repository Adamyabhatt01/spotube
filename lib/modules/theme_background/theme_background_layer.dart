import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/modules/root/spotube_navigation_bar.dart';
import 'package:spotube/modules/theme_background/palette_transition_scope.dart';
import 'package:spotube/modules/theme_background/real_transparency.dart';
import 'package:spotube/modules/theme_background/theme_background_image_provider.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/utils/theme_converter.dart';

/// Pure presentational background layer for the active [ThemeBackground].
///
/// Renders nothing unless a plugin theme names the shell as its background
/// source AND the shell has a wallpaper to show. Layer order: image, blur,
/// overlay. Intended to sit [Positioned.fill] behind the app content.
///
/// Under real window transparency the image and blur stay off (painting them
/// would cover the desktop; blur would sample nothing) but the veil still
/// paints: it is translucent, so the live desktop shows through tinted with
/// the theme's background colour instead of losing it. No veil declared
/// stays fully clear.
///
/// Everything that changes with the theme — the veil colour, the backdrop
/// opacity and blur, and the wallpaper itself — animates on
/// [PaletteTransitionScope]'s clock. These used to jump in one frame while
/// the palette underneath was still crossfading, which is what made a
/// wallpaper change look like a glitch rather than a transition.
class ThemeBackgroundLayer extends ConsumerWidget {
  const ThemeBackgroundLayer({super.key});

  /// A wallpaper swap is a local visual change, not a palette fade: honour
  /// the user's duration but cap it so a 2s theme transition does not leave
  /// the old desktop wallpaper visible for two seconds.
  static Duration _wallpaperFade(Duration duration) {
    if (duration == Duration.zero) return Duration.zero;
    const cap = Duration(milliseconds: 400);
    return duration > cap ? cap : duration;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The retained active pair. Reading the raw live definition here made the
    // wallpaper vanish for the reload window of every theme switch; the pair
    // holds the previous background until the new theme is whole.
    final background = ref.watch(
      activeThemeDefinitionProvider.select((d) => d?.background),
    );
    // Same quantization rule as the lyrics backdrop: one shared decode per
    // 256px window band instead of a re-decode per pixel of resizing.
    final side = quantizeBackdropSide(MediaQuery.sizeOf(context).longestSide);
    final image = ref.watch(themeBackgroundImageProvider(side));
    final assetFile = ref.watch(themeBackgroundAssetFileProvider);
    // A BackdropFilter re-blurs everything behind it on every frame the
    // content moves; while scrolling the frost is skipped and restored when
    // the content settles. Sigma, overlay and opacity at rest are unchanged.
    final blurFrozen = ref.watch(chromeBlurFrozen);

    // Shared veil resolution: the overlay hex (plugin-declared or
    // shell-derived), brightness-adapted — or null when absent/malformed.
    // Resolved before either branch so real and painted modes share it.
    // Material theme brightness mirrors the app theme mode (both derive
    // from the same setting in main), so this stays in sync with the
    // shadcn scheme without mixing Theme imports.
    Color? overlay;
    if (background?.overlay != null) {
      try {
        overlay = ThemeConverter.adaptOverlayForBrightness(
          ThemeConverter.parseColor(background!.overlay!),
          Theme.of(context).colorScheme.brightness,
        );
      } catch (_) {
        overlay = null;
      }
    }

    final transition = ThemeTransitionScope.maybeOf(context);
    final duration = transition?.duration ?? Duration.zero;
    final curve = transition?.curve ?? kThemeTransitionCurve;

    // Real transparency owns the ground: the compositor shows through, so
    // the wallpaper image (and its blur) would cover the desktop again and
    // stay off. The veil is translucent, so alpha composes and the theme
    // keeps its background colour over the live desktop.
    if (ref.watch(realTransparencyActiveProvider)) {
      return _AnimatedVeil(
        color: overlay ?? const Color(0x00000000),
        duration: duration,
        curve: curve,
      );
    }

    if (background == null) return const SizedBox.shrink();
    final isAsset = background.source == ThemeBackgroundSource.asset;

    if (isAsset) {
      if (assetFile == null) return const SizedBox.shrink();
    } else if (background.source == ThemeBackgroundSource.none ||
        image == null) {
      return const SizedBox.shrink();
    }

    final Widget ground;
    if (isAsset) {
      final provider = FileImage(assetFile!);
      final scale = background.scale.clamp(1, 8);
      if (background.tile) {
        // Pixel-art tiles are magnified by whole integers and repeated, not
        // stretched: a 32px shard stays a 32px shard at 4x instead of
        // becoming a blurry crop. `DecorationImage.scale` is a divisor, so
        // 1/4 turns each source pixel into four logical pixels. Tiling
        // cannot crossfade as a single image, so it stays a direct paint.
        ground = DecoratedBox(
          decoration: BoxDecoration(
            image: DecorationImage(
              image: provider,
              repeat: ImageRepeat.repeat,
              fit: BoxFit.none,
              scale: 1 / scale,
              filterQuality: FilterQuality.none,
            ),
          ),
        );
      } else {
        ground = _WallpaperCrossfade(
          // FileImage is re-created every build; key the switcher by the file
          // and scale so it does not restart unless the asset really changed.
          childKey: ValueKey('${assetFile.path}|$scale'),
          provider: provider,
          duration: _wallpaperFade(duration),
          curve: curve,
        );
      }
    } else {
      ground = _WallpaperCrossfade(
        provider: image!,
        duration: _wallpaperFade(duration),
        curve: curve,
      );
    }

    return Stack(
      children: [
        // A theme asset can be a transparent pixel overlay (the obsidian
        // shard is mostly alpha). Paint the theme's ground beneath it: the
        // Linux window itself has an alpha channel, so leaving this empty
        // would show the desktop wallpaper rather than the theme's black.
        // Real transparency already returned above, where the compositor is
        // the intended ground.
        if (isAsset)
          Positioned.fill(
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface,
            ),
          ),
        Positioned.fill(
          child: _AnimatedBackdrop(
            opacity: background.opacity,
            blur: background.blur,
            // A missing veil animates to fully transparent instead of
            // disappearing between two paints.
            overlay: overlay ?? const Color(0x00000000),
            blurFrozen: blurFrozen,
            duration: duration,
            curve: curve,
            ground: ground,
          ),
        ),
      ],
    );
  }
}

/// Crossfades one wallpaper decode into the next.
///
/// `Image.gaplessPlayback` keeps the old frame until the new one is ready,
/// but the swap itself is a single-frame pop — on a full-screen wallpaper
/// that reads as a flash. The switcher keeps the outgoing decode on screen
/// while the incoming one fades in, and it does not animate at all when the
/// transition is off ([Duration.zero]).
class _WallpaperCrossfade extends StatelessWidget {
  final ImageProvider provider;
  final Duration duration;
  final Curve curve;
  final Key? childKey;

  const _WallpaperCrossfade({
    required this.provider,
    required this.duration,
    required this.curve,
    this.childKey,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: curve,
      switchOutCurve: curve,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        fit: StackFit.expand,
        children: [
          ...previousChildren,
          if (currentChild != null) currentChild,
        ],
      ),
      child: Image(
        key: childKey ?? ValueKey(provider),
        image: provider,
        fit: BoxFit.cover,
        // Keep the previous frame until this decode is ready; the switcher
        // handles the element-to-element crossfade.
        gaplessPlayback: true,
        // The file can vanish between the source stat and the async decode
        // (wallpaper rotation). Degrade to empty; the outgoing child stays
        // visible for the length of the crossfade.
        errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
      ),
    );
  }
}

/// The backdrop's translucent layer, on the palette clock.
///
/// Opacity fades continuously. Blur sigma is quantized to whole pixels: the
/// `BackdropFilter` re-rasterizes whenever its sigma changes, so a 16px sigma
/// change costs 16 rasters over the fade instead of one per frame — the same
/// look for a fraction of the GPU work.
class _AnimatedBackdrop extends ImplicitlyAnimatedWidget {
  final double opacity;
  final double blur;
  final Color overlay;
  final bool blurFrozen;
  final Widget ground;

  const _AnimatedBackdrop({
    required this.opacity,
    required this.blur,
    required this.overlay,
    required this.blurFrozen,
    required this.ground,
    required super.duration,
    super.curve,
  });

  @override
  AnimatedWidgetBaseState<_AnimatedBackdrop> createState() =>
      _AnimatedBackdropState();
}

class _AnimatedBackdropState
    extends AnimatedWidgetBaseState<_AnimatedBackdrop> {
  Tween<double>? _opacity;
  Tween<double>? _blur;
  ColorTween? _overlay;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _opacity = visitor(
      _opacity,
      widget.opacity,
      (value) => Tween<double>(begin: value as double),
    ) as Tween<double>?;
    _blur = visitor(
      _blur,
      widget.blur,
      (value) => Tween<double>(begin: value as double),
    ) as Tween<double>?;
    _overlay = visitor(
      _overlay,
      widget.overlay,
      (value) => ColorTween(begin: value as Color),
    ) as ColorTween?;
  }

  @override
  Widget build(BuildContext context) {
    final opacity = _opacity!.evaluate(animation).clamp(0.0, 1.0);
    final sigma =
        widget.blurFrozen ? 0.0 : _blur!.evaluate(animation).roundToDouble();
    final overlay = _overlay!.evaluate(animation)!;

    return Opacity(
      opacity: opacity,
      child: Stack(
        children: [
          Positioned.fill(child: widget.ground),
          if (sigma > 0)
            Positioned.fill(
              child: BackdropFilter(
                // Frozen while scrolling: sigma 0 draws plain until the
                // content settles, instead of re-blurring every frame.
                // Same convention as the nav-bar/chrome frost.
                filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                // Sized-expand only sizes the filter region; using a
                // Container(color:) here would add a ColoredBox that the
                // overlay below could mistake for one.
                child: const SizedBox.expand(),
              ),
            ),
          if (overlay.a > 0)
            Positioned.fill(child: ColoredBox(color: overlay)),
        ],
      ),
    );
  }
}

/// The real-transparency veil.
///
/// A theme change rewrites the shell's `surface`, which is what the veil is
/// derived from, so this is the largest single colour on screen during a
/// wallpaper-driven refresh. It used to replace itself in one frame while
/// the palette faded; now it fades with it. A fully transparent veil paints
/// nothing at all (the common "theme declares no overlay" case), keeping the
/// layer's contract of a clear window.
class _AnimatedVeil extends ImplicitlyAnimatedWidget {
  final Color color;

  const _AnimatedVeil({
    required this.color,
    required super.duration,
    super.curve,
  });

  @override
  AnimatedWidgetBaseState<_AnimatedVeil> createState() =>
      _AnimatedVeilState();
}

class _AnimatedVeilState extends AnimatedWidgetBaseState<_AnimatedVeil> {
  ColorTween? _color;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _color = visitor(
      _color,
      widget.color,
      (value) => ColorTween(begin: value as Color),
    ) as ColorTween?;
  }

  @override
  Widget build(BuildContext context) {
    final color = _color!.evaluate(animation)!;
    if (color.a == 0) return const SizedBox.shrink();
    return ColoredBox(color: color);
  }
}
