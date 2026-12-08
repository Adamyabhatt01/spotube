import 'package:auto_route/auto_route.dart';
import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';

import 'package:spotube/collections/assets.gen.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/components/audio_visualizer.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/modules/player/player_actions.dart';
import 'package:spotube/modules/player/player_overlay.dart';
import 'package:spotube/modules/player/player_progress.dart';
import 'package:spotube/modules/player/player_track_details.dart';
import 'package:spotube/modules/player/player_controls.dart';
import 'package:spotube/modules/player/volume_slider.dart';
import 'package:spotube/extensions/constrains.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_visualizer/audio_spectrum_provider.dart';
import 'package:spotube/services/audio_visualizer/visualizer_brightness.dart';
import 'package:spotube/services/audio_visualizer/visualizer_fade.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';
import 'package:spotube/utils/theme_converter.dart';

import 'package:spotube/provider/video_player/video_session.dart';
import 'package:spotube/provider/volume_provider.dart';
import 'package:spotube/provider/radio/radio_playback.dart';
import 'package:spotube/modules/player/radio/radio_player_bar.dart';
import 'package:spotube/modules/player/radio/radio_player_overlay.dart';
import 'package:spotube/modules/theme_background/real_transparency.dart';
import 'package:spotube/modules/theme_ui/theme_ui_host.dart';

class BottomPlayer extends HookConsumerWidget {
  /// Draws the in-flow bar even where the host would normally swap in the
  /// sliding [PlayerOverlay].
  ///
  /// A shell layout that placed a `player` region has already decided the bar
  /// belongs in flow at that size; the overlay needs the full-window footer
  /// slot and cannot be positioned inside a 72px region.
  final bool forceBar;

  const BottomPlayer({this.forceBar = false, super.key});

  @override
  Widget build(BuildContext context, ref) {
    final activeTrack =
        ref.watch(audioPlayerProvider.select((s) => s.activeTrack));
    final layoutMode =
        ref.watch(userPreferencesProvider.select((s) => s.layoutMode));
    // Context-aware source: while a radio station owns audio focus, the bar
    // swaps to radio content. Everything below stays the untouched music tree.
    final isRadio =
        ref.watch(radioPlaybackControllerProvider.select((s) => s.isRadio));
    // The responsive expression of the player layout, resolved in main.dart.
    final playerLayout = context.layout.player;
    final userVolumeMode =
        ref.watch(userPreferencesProvider.select((s) => s.volumeControlMode));
    // The theme can hide the control; otherwise the user's preference stands.
    final volumeOverride = context.volumeOverride;
    final hasThemeLeading = themeUiSlotExists(ref, 'player.leading');
    final hasThemeControls = themeUiSlotExists(ref, 'player.controls');
    final hasThemeTrailing = themeUiSlotExists(ref, 'player.trailing');
    final hasThemeProgress = themeUiSlotExists(ref, 'player.progress');

    // A theme may give the footer its own surface (Spotify's player is black
    // against a #121212 page). No component means the host surface stands.
    final themeDefinition = ref.watch(effectiveThemeDefinitionProvider);
    final rawPlayerStyle = themeDefinition?.components['player'];
    final playerStyle = rawPlayerStyle is Map
        ? rawPlayerStyle.cast<String, dynamic>()
        : const <String, dynamic>{};
    final playerBackground =
        _themePlayerColor(context, playerStyle['background']);
    final playerBorderColor =
        _themePlayerColor(context, playerStyle['borderColor']);
    final rawBorderWidth = playerStyle['borderWidth'];
    final playerBorderWidth = rawBorderWidth is num
        ? rawBorderWidth.toDouble().clamp(0.0, 8.0).toDouble()
        : null;

    // The window breakpoint is not the player's breakpoint: a docked player
    // can be only ~700px wide at a 900px window. Volume is the widest optional
    // control, so drop it before the row has to overflow. The full-width bar
    // has no `PlayerSeekWidth` scope and falls back to the window width.
    final playerWidth =
        PlayerSeekWidth.maybeOf(context) ?? MediaQuery.sizeOf(context).width;
    final showVolume =
        (volumeOverride ?? userVolumeMode != VolumeControlMode.hidden) &&
            playerWidth >= 800;

    String albumArt = useMemoized(
      () => activeTrack?.album.images.isNotEmpty == true
          ? (activeTrack?.album.images).asUrlString(
              index: (activeTrack?.album.images.length ?? 1) - 1,
              placeholder: ImagePlaceholder.albumArt,
            )
          : Assets.images.albumPlaceholder.path,
      [activeTrack?.album.images],
    );

    // returning an empty non spacious Container as the overlay will take
    // place in the global overlay stack aka [_entries]
    if (!forceBar && !bottomPlayerVisibleOf(context, layoutMode)) {
      return isRadio
          ? const RadioPlayerOverlay()
          : PlayerOverlay(albumArt: albumArt);
    }

    // Radio owns audio focus: swap the docked bar to radio content. This is
    // placed before `progressBelow` is read, so the radio bar never touches the
    // music seek-line layout. When `isRadio` is false, the tree below is
    // byte-identical to the original music player.
    if (isRadio) return const RadioBottomPlayer();

    // `progress: below` pulls the seek bar out of the transport column and
    // stretches it across the whole player. The extra wrapper only appears with
    // that switch, so a theme that asks for nothing gets the tree it always had.
    final progressBelow = context.progressBelow;
    final bar = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: hasThemeLeading
              ? const ThemeSlot('player.leading')
              : playerLayout.showTrackDetails
                  ? PlayerTrackDetails(track: activeTrack)
                  : const SizedBox.shrink(),
        ),
        // controls
        Flexible(
          flex: 3,
          child: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: hasThemeControls
                ? Align(
                    alignment: Alignment.center,
                    // The transport column is wider than its controls: the
                    // theme's seek line would otherwise span the window. A
                    // max width keeps the centre block Spotify-sized while
                    // still shrinking on a narrow window.
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: const ThemeSlot(
                        'player.controls',
                        crossAxisAlignment: CrossAxisAlignment.center,
                      ),
                    ),
                  )
                : PlayerControls(
                    // A theme-owned `player.progress` slot replaces the seek
                    // line entirely; drawing the inline one too gives two.
                    progressInline: !progressBelow && !hasThemeProgress,
                  ),
          ),
        ),
        // add to saved tracks
        if (hasThemeTrailing)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ThemeSlot('player.trailing'),
              if (showVolume) BottomPlayerVolume(forceVisible: volumeOverride),
            ],
          )
        else if (playerLayout.showActions || showVolume)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (playerLayout.showActions)
                PlayerActions(
                  extraActions: [
                    if (playerLayout.showLyrics)
                      Tooltip(
                        tooltip: TooltipContainer(
                          child: Text(context.l10n.lyrics),
                        ).call,
                        child: IconButton(
                          variance: ButtonVariance.ghost,
                          icon: const Icon(SpotubeIcons.lyrics),
                          onPressed: activeTrack != null
                              ? () => context.navigateTo(const LyricsRoute())
                              : null,
                        ),
                      ),
                    // Video action on the music base/bottom player, icon
                    // only. `watchTrack` is decoupled from the audio source;
                    // `routeKeyForTrack` is `track-<id>`.
                    Tooltip(
                      tooltip:
                          TooltipContainer(child: Text(context.l10n.watch_video))
                              .call,
                      child: IconButton(
                        variance: ButtonVariance.ghost,
                        icon: const Icon(SpotubeIcons.play),
                        onPressed: activeTrack != null
                            ? () async {
                                final track = activeTrack;
                                unawaited(
                                  ref
                                      .read(videoPlaybackProvider.notifier)
                                      .watchTrack(track),
                                );
                                await context.navigateTo(
                                  VideoRoute(videoId: routeKeyForTrack(track)),
                                );
                              }
                            : null,
                      ),
                    ),
                  ],
                ),
              if (showVolume) BottomPlayerVolume(forceVisible: volumeOverride),
            ],
          ),
      ],
    );

    final realTransparent = ref.watch(realTransparencyActiveProvider);
    return SurfaceCard(
      // shadcn's CardTheme pads its child (~16*scaling). Take the visualizer
      // layer to the FULL card bounds by removing that padding here and
      // re-applying the identical inset around the controls below, so only
      // the visualizer moves; nothing else shifts.
      padding: EdgeInsets.zero,
      borderRadius: BorderRadius.zero,
      // In-app blur over a transparent window samples nothing (the
      // compositor owns blur here) while still costing a filter per frame —
      // off with it, same rule as the title bar and the nav bar.
      surfaceBlur: realTransparent ? 0 : context.theme.surfaceBlur,
      // Footer chrome, not content: transparent with the ground while real
      // transparency owns the window (`fillColor` only applies with
      // `filled`, so both flip together).
      filled: realTransparent || playerBackground != null ? true : null,
      fillColor: realTransparent ? Colors.transparent : playerBackground,
      borderColor: realTransparent ? null : playerBorderColor,
      borderWidth: realTransparent ? null : playerBorderWidth,
      child: _withVisualizer(
        context,
        ref,
        child: Padding(
          padding: EdgeInsets.all(16 * context.theme.scaling),
          child: !playerLayout.showProgress
              ? bar
              : hasThemeProgress
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        bar,
                        const ThemeSlot('player.progress'),
                      ],
                    )
                  : !progressBelow
                      ? bar
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            bar,
                            const PlayerProgress(inline: false),
                          ],
                        ),
        ),
      ),
    );
  }

  /// Lays the live spectrum visualizer (`playerVisualizer` preference)
  /// BEHIND [child], keeping controls and seek line on top. The visualizer
  /// sits on the FULL bar bounds (outside `SurfaceCard` padding, on an outer
  /// `Stack`, still on the bar's own ground, so it changes nothing behind the
  /// bar); it renders only when spectrum capture is `live`.
  Widget _withVisualizer(
    BuildContext context,
    WidgetRef ref, {
    required Widget child,
  }) {
    final enabled =
        ref.watch(userPreferencesProvider.select((s) => s.playerVisualizer));
    if (!enabled) return child;
    final style = ref
        .watch(userPreferencesProvider.select((s) => s.playerVisualizerStyle));
    return Stack(
      children: [
        Positioned.fill(child: BottomBarVisualizer(style: style)),
        child,
      ],
    );
  }
}

/// Bottom-bar background spectrum. Only mounted when `playerVisualizer` is
/// on, so [audioSpectrumProvider] (and its `parec` capture) runs only then;
/// `autoDispose` stops capture when it unmounts. Renders nothing unless
/// real FFT frames are arriving; no synthetic motion.
class BottomBarVisualizer extends ConsumerWidget {
  const BottomBarVisualizer({this.style = VisualizerStyle.bars, super.key});

  /// Linear rendering style; no circular styles.
  final VisualizerStyle style;

  /// Contrast guard for the bar spectrum: strongest at the bottom, gently
  /// faded under the track details / controls. Paint-only (`dstIn`); no
  /// hit-testing effect. Not applied to the Equalizer preview.
  ///
  /// This is the default (`1.0`) gradient; [barSpectrumFadeFor] builds the
  /// user-adjusted one.
  static const LinearGradient barSpectrumFade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0x33000000),
      Color(0x8C000000),
      Color(0xFF000000),
    ],
    stops: [0.0, 0.45, 1.0],
  );

  /// The spectrum mask for a user fade value (`0..1` in 0.1 steps).
  ///
  /// `null`/malformed resolves to [barSpectrumFade]; `0` is a uniform mask
  /// (no black gradient, like the Equalizer preview); `1` is exactly
  /// [barSpectrumFade]. Only the mask alphas change — under `dstIn` the
  /// black itself is irrelevant.
  static LinearGradient barSpectrumFadeFor(double? fade) {
    final alphas = scaledVisualizerFadeAlphas(resolveVisualizerFade(fade));
    if (alphas[0] == 0x33 && alphas[1] == 0x8C && alphas[2] == 0xFF) {
      return barSpectrumFade;
    }
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        for (final alpha in alphas) Color.fromARGB(alpha, 0, 0, 0),
      ],
      stops: const [0.0, 0.45, 1.0],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spectrum = ref.watch(audioSpectrumProvider).asData?.value;
    if (spectrum == null ||
        spectrum.status != AudioSpectrumStatus.live ||
        spectrum.bands.isEmpty) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    // Theme `layout.player.visualizer`. Applies only where the user has
    // `playerVisualizer` on; cannot force capture or override honesty.
    final viz = context.layout.player.visualizer;
    // Style precedence: an explicit non-`bars` user choice wins; otherwise
    // the theme's `visualizer.style`, else `bars`.
    final effectiveStyle = style == VisualizerStyle.bars ? viz.style : style;
    final accent = _themePlayerColor(context, viz.color) ?? scheme.primary;
    final track =
        _themePlayerColor(context, viz.trackColor) ?? Colors.transparent;
    // User brightness wins when set; otherwise the theme's opacity (which
    // defaults to 0.85). Both are clamped so no invalid layer opacity reaches
    // the compositor.
    final userBrightness = ref.watch(
      userPreferencesProvider.select((s) => s.playerVisualizerBrightness),
    );
    final opacity = resolveVisualizerBrightness(
      userOverride: userBrightness,
      themeOpacity: viz.opacity,
    );
    // User fade strength for the black mask below; null keeps the default
    // gradient. Bottom-bar only — the Equalizer preview stays unmasked.
    final userFade = ref.watch(
      userPreferencesProvider.select((s) => s.playerVisualizerFade),
    );
    return IgnorePointer(
      child: ClipRect(
        child: Opacity(
          // The spectrum paints over the bar's own ground; controls stay on
          // top. Only REAL FFT bars are blended, never synthetic motion.
          opacity: opacity,
          child: RepaintBoundary(
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: barSpectrumFadeFor(userFade).createShader,
              child: AudioVisualizer(
                bands: spectrum.bands,
                color: accent,
                track: track,
                style: effectiveStyle,
                glow: viz.glow,
                fill: viz.fill,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bottom bar's volume control, which is the only part of it whose
/// visibility the user can change. Its own widget so the preference watch and
/// the volume watch stay off [BottomPlayer]'s rebuild path.
class BottomPlayerVolume extends HookConsumerWidget {
  /// Overrides the user's visibility preference when the theme claimed
  /// `volume`: true forces the control, false removes it.
  final bool? forceVisible;

  const BottomPlayerVolume({super.key, this.forceVisible});

  @override
  Widget build(BuildContext context, ref) {
    final mode =
        ref.watch(userPreferencesProvider.select((s) => s.volumeControlMode));
    if (forceVisible == false) return const SizedBox.shrink();
    if (forceVisible == null && mode == VolumeControlMode.hidden) {
      return const SizedBox.shrink();
    }

    final volume = ref.watch(volumeProvider);
    return Container(
      height: 40,
      // The bar's third column sits in the Row's unbounded main axis, so this
      // bound is what lets the slider row resolve a width at all.
      constraints: const BoxConstraints(maxWidth: 250),
      padding: const EdgeInsets.only(right: 10),
      child: VolumeSlider(
        fullWidth: true,
        revealOnHover: mode == VolumeControlMode.hover,
        value: volume,
        onChanged: (value) {
          ref.read(volumeProvider.notifier).setVolume(value);
        },
      ),
    );
  }
}

/// Whether [BottomPlayer] draws the in-flow bar.
///
/// The narrow layouts get a floating [PlayerOverlay] instead, which occupies
/// no in-flow space — so anything reserving space for this bar has to ask
/// first. The sidebar's bottom reservation is the one that matters: a
/// reservation made for a bar that is not there just lifts the profile row off
/// the bottom edge, while one missing for a bar that is there hides the
/// settings button behind it.
bool bottomPlayerVisibleOf(BuildContext context, LayoutMode layoutMode) {
  if (layoutMode == LayoutMode.compact) return false;
  if (layoutMode != LayoutMode.adaptive) return true;
  return !MediaQuery.sizeOf(context).mdAndDown;
}

/// Resolves the small role subset a player surface may name.
///
/// The theme node renderer has the full role table; the footer only needs the
/// neutral surfaces and the accent, so an unknown role falls back to the
/// host's own fill instead of guessing at a colour.
Color? _themePlayerColor(BuildContext context, Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  if (raw.startsWith('@')) {
    final scheme = Theme.of(context).colorScheme;
    return switch (raw.substring(1)) {
      'background' => scheme.background,
      'foreground' => scheme.foreground,
      'card' => scheme.card,
      'cardForeground' => scheme.cardForeground,
      'sidebar' => scheme.sidebar,
      'sidebarForeground' => scheme.sidebarForeground,
      'primary' => scheme.primary,
      'primaryForeground' => scheme.primaryForeground,
      'border' => scheme.border,
      _ => null,
    };
  }
  try {
    return ThemeConverter.parseColor(raw);
  } catch (_) {
    return null;
  }
}
