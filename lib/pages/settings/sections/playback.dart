import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show ListTile;
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/components/adaptive/adaptive_select_tile.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/visualizer_style.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/services/audio_visualizer/visualizer_brightness.dart';
import 'package:spotube/services/audio_visualizer/visualizer_fade.dart';
import 'package:spotube/modules/settings/playback/edit_connect_port_dialog.dart';
import 'package:spotube/modules/settings/playback/source_priority_dialog.dart';
import 'package:spotube/modules/settings/section_card_with_heading.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/modules/settings/youtube_engine_not_installed_dialog.dart';
import 'package:spotube/provider/metadata_plugin/audio_source/quality_presets.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';
import 'package:spotube/services/kv_store/kv_store.dart';
import 'package:spotube/services/youtube_engine/yt_dlp_engine.dart';

import 'package:spotube/utils/platform.dart';

class SettingsPlaybackSection extends HookConsumerWidget {
  const SettingsPlaybackSection({super.key});

  @override
  Widget build(BuildContext context, ref) {
    // Narrow slice: a write to any other preference must not rebuild
    // this whole section (the row notifier emits on every write).
    final preferences = ref.watch(userPreferencesProvider.select(
      (p) => (
        youtubeClientEngine: p.youtubeClientEngine,
        autoDownloadQuality: p.autoDownloadQuality,
        cacheMusic: p.cacheMusic,
        musicCacheLimitMb: p.musicCacheLimitMb,
        normalizeAudio: p.normalizeAudio,
        endlessPlayback: p.endlessPlayback,
        enableConnect: p.enableConnect,
        playerDock: p.playerDock,
        playerVisualizer: p.playerVisualizer,
        playerVisualizerStyle: p.playerVisualizerStyle,
        playerVisualizerBrightness: p.playerVisualizerBrightness,
        playerVisualizerFade: p.playerVisualizerFade,
      ),
    ));
    final preferencesNotifier = ref.watch(userPreferencesProvider.notifier);
    // Theme default for the brightness slider, read from the same resolved
    // layout token the player bar uses (no plugin-provider side effects).
    final visualizerThemeOpacity = context.layout.player.visualizer.opacity;
    final sourcePresets = ref.watch(audioSourcePresetsProvider);
    final sourcePresetsNotifier =
        ref.watch(audioSourcePresetsProvider.notifier);
    final theme = Theme.of(context);

    return SectionCardWithHeading(
      heading: context.l10n.playback,
      children: [
        AdaptiveSelectTile<YoutubeClientEngine>(
          secondary: const Icon(SpotubeIcons.engine),
          title: Text(context.l10n.youtube_engine),
          value: preferences.youtubeClientEngine,
          options: YoutubeClientEngine.values
              .where((e) => e.isAvailableForPlatform())
              .map((e) => SelectItemButton(
                    value: e,
                    child: Text(e.label),
                  ))
              .toList(),
          onChanged: (value) async {
            if (value == null) return;
            if (value == YoutubeClientEngine.ytDlp) {
              final customPath = KVStoreService.getYoutubeEnginePath(value);
              if (!await YtDlpEngine.isInstalled() &&
                  (customPath == null || !await File(customPath).exists()) &&
                  context.mounted) {
                final hasInstalled = await showDialog<bool>(
                  context: context,
                  builder: (context) =>
                      YouTubeEngineNotInstalledDialog(engine: value),
                );
                if (hasInstalled != true) return;
              }
            }
            preferencesNotifier.setYoutubeClientEngine(value);
          },
        ),
        ListTile(
          leading: const Icon(SpotubeIcons.engine),
          title: Text(context.l10n.source_priority),
          subtitle: Text(context.l10n.source_priority_description),
          onTap: () {
            showDialog(
              context: context,
              barrierColor: Colors.black.withValues(alpha: 0.5),
              builder: (context) =>
                  const SettingsPlaybackSourcePriorityDialog(),
            );
          },
          trailing: const Icon(SpotubeIcons.angleRight),
        ),
        AdaptiveSelectTile<PlayerDock>(
          secondary: const Icon(SpotubeIcons.window),
          title: Text(context.l10n.player_position),
          subtitle: Text(context.l10n.player_position_description),
          value: preferences.playerDock,
          onChanged: (value) {
            if (value != null) {
              preferencesNotifier.setPlayerDock(value);
            }
          },
          options: [
            SelectItemButton(
              value: PlayerDock.fullWidth,
              child: Text(context.l10n.player_dock_full_width),
            ),
            SelectItemButton(
              value: PlayerDock.docked,
              child: Text(context.l10n.player_dock_docked),
            ),
          ],
        ),
        ListTile(
          leading: const Icon(SpotubeIcons.equalizer),
          title: Text(context.l10n.player_visualizer),
          subtitle: Text(context.l10n.player_visualizer_description),
          trailing: Switch(
            value: preferences.playerVisualizer,
            onChanged: preferencesNotifier.setPlayerVisualizer,
          ),
          onTap: () => preferencesNotifier
              .setPlayerVisualizer(!preferences.playerVisualizer),
        ),
        if (preferences.playerVisualizer) ...[
          AdaptiveSelectTile<VisualizerStyle>(
            secondary: const Icon(SpotubeIcons.equalizer),
            title: Text(context.l10n.player_visualizer_style),
            value: preferences.playerVisualizerStyle,
            onChanged: (value) {
              if (value != null) {
                preferencesNotifier.setPlayerVisualizerStyle(value);
              }
            },
            options: [
              for (final style in VisualizerStyle.values)
                SelectItemButton(
                  value: style,
                  child: Text(_visualizerStyleLabel(context, style)),
                ),
            ],
          ),
          _VisualizerBrightnessTile(themeOpacity: visualizerThemeOpacity),
          const _VisualizerFadeTile(),
        ],
        if (sourcePresets.presets.isNotEmpty) ...[
          AdaptiveSelectTile(
            secondary: const Icon(SpotubeIcons.plugin),
            title: Text(context.l10n.streaming_music_format),
            value: sourcePresets.selectedStreamingContainerIndex,
            options: [
              for (final MapEntry(:key, value: preset)
                  in sourcePresets.presets.asMap().entries)
                SelectItemButton(value: key, child: Text(preset.name)),
            ],
            onChanged: (value) {
              if (value == null) return;
              sourcePresetsNotifier.setSelectedStreamingContainerIndex(value);
            },
          ),
          AdaptiveSelectTile(
            secondary: const Icon(SpotubeIcons.audioQuality),
            title: Text(context.l10n.streaming_music_quality),
            value: sourcePresets.selectedStreamingQualityIndex,
            options: [
              // `presets[index]` threw a RangeError when the persisted
              // container index pointed past the end of the plugin's current
              // list. An absent container has no qualities to offer.
              for (final MapEntry(:key, value: quality) in (sourcePresets
                          .presets
                          .elementAtOrNull(
                              sourcePresets.selectedStreamingContainerIndex)
                          ?.qualities ??
                      const [])
                  .asMap()
                  .entries)
                SelectItemButton(value: key, child: Text(quality.toString())),
            ],
            onChanged: (value) {
              if (value == null) return;
              sourcePresetsNotifier.setSelectedStreamingQualityIndex(value);
            },
          ),
          AdaptiveSelectTile(
            secondary: const Icon(SpotubeIcons.plugin),
            title: Text(context.l10n.download_music_format),
            value: sourcePresets.selectedDownloadingContainerIndex,
            options: [
              for (final MapEntry(:key, value: preset)
                  in sourcePresets.presets.asMap().entries)
                SelectItemButton(value: key, child: Text(preset.name)),
            ],
            onChanged: (value) {
              if (value == null) return;
              sourcePresetsNotifier.setSelectedDownloadingContainerIndex(value);
            },
          ),
          AdaptiveSelectTile(
            secondary: const Icon(SpotubeIcons.audioQuality),
            title: Text(context.l10n.download_music_quality),
            value: sourcePresets.selectedStreamingQualityIndex,
            options: [
              // See the streaming-quality tile above: an absent container
              // has no qualities to offer.
              for (final MapEntry(:key, value: quality) in (sourcePresets
                          .presets
                          .elementAtOrNull(
                              sourcePresets.selectedDownloadingContainerIndex)
                          ?.qualities ??
                      const [])
                  .asMap()
                  .entries)
                SelectItemButton(value: key, child: Text(quality.toString())),
            ],
            onChanged: (value) {
              if (value == null) return;
              sourcePresetsNotifier.setSelectedStreamingQualityIndex(value);
            },
          ),
        ],
        ListTile(
          leading: const Icon(SpotubeIcons.audioQuality),
          title: Text(context.l10n.auto_download_quality),
          subtitle: Text(context.l10n.auto_download_quality_description),
          trailing: Switch(
            value: preferences.autoDownloadQuality,
            onChanged: preferencesNotifier.setAutoDownloadQuality,
          ),
        ),
        ListTile(
          title: Text(context.l10n.cache_music),
          subtitle: kIsMobile
              ? null
              : Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: "${context.l10n.open} "),
                      TextSpan(
                        text: context.l10n.cache_folder.toLowerCase(),
                        recognizer: TapGestureRecognizer()
                          ..onTap = preferencesNotifier.openCacheFolder,
                        style: theme.typography.normal.copyWith(
                          color: theme.colorScheme.primary,
                          decoration: TextDecoration.underline,
                        ),
                      )
                    ],
                  ),
                ),
          leading: const Icon(SpotubeIcons.cache),
          trailing: Switch(
            value: preferences.cacheMusic,
            onChanged: preferencesNotifier.setCacheMusic,
          ),
        ),
        if (preferences.cacheMusic)
          AdaptiveSelectTile<int>(
            secondary: const Icon(SpotubeIcons.cache),
            // English literals on purpose: every generated localization file
            // already carries someone else's uncommitted regeneration, so a
            // new key here would drag that diff into this commit. Tracked as
            // an l10n follow-up in .ai/TODO.md.
            title: const Text('Music cache limit'),
            subtitle: const Text(
              'Clears the least recently played cached tracks once the cache '
              'grows past this. The current track and the queued ones stay.',
            ),
            value: preferences.musicCacheLimitMb,
            onChanged: (value) {
              if (value != null) {
                preferencesNotifier.setMusicCacheLimitMb(value);
              }
            },
            options: [
              for (final megabytes in [0, 512, 1024, 5120, 10240])
                SelectItemButton(
                  value: megabytes,
                  child: Text(
                    switch (megabytes) {
                      0 => 'No limit',
                      < 1024 => '$megabytes MB',
                      _ => '${megabytes ~/ 1024} GB',
                    },
                  ),
                ),
            ],
          ),
        ListTile(
          leading: const Icon(SpotubeIcons.playlistRemove),
          title: Text(context.l10n.blacklist),
          subtitle: Text(context.l10n.blacklist_description),
          onTap: () {
            context.navigateTo(const BlackListRoute());
          },
          trailing: const Icon(SpotubeIcons.angleRight),
        ),
        ListTile(
          leading: const Icon(SpotubeIcons.normalize),
          title: Text(context.l10n.normalize_audio),
          trailing: Switch(
            value: preferences.normalizeAudio,
            onChanged: preferencesNotifier.setNormalizeAudio,
          ),
        ),
        ListTile(
          leading: const Icon(SpotubeIcons.equalizer),
          title: Text(context.l10n.equalizer),
          subtitle: Text(context.l10n.equalizer_description),
          onTap: () {
            context.navigateTo(const SettingsEqualizerRoute());
          },
          trailing: const Icon(SpotubeIcons.angleRight),
        ),
        ListTile(
            leading: const Icon(SpotubeIcons.repeat),
            title: Text(context.l10n.endless_playback),
            trailing: Switch(
              value: preferences.endlessPlayback,
              onChanged: preferencesNotifier.setEndlessPlayback,
            )),
        ListTile(
          title: Text(context.l10n.enable_connect),
          subtitle: Text(context.l10n.enable_connect_description),
          leading: const Icon(SpotubeIcons.connect),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Tooltip(
                tooltip: TooltipContainer(
                  child: Text(context.l10n.edit_port),
                ).call,
                child: IconButton.outline(
                  icon: const Icon(SpotubeIcons.edit),
                  size: ButtonSize.small,
                  onPressed: () {
                    showDialog(
                      context: context,
                      barrierColor: Colors.black.withValues(alpha: 0.5),
                      builder: (context) =>
                          const SettingsPlaybackEditConnectPortDialog(),
                    );
                  },
                ),
              ),
              Switch(
                value: preferences.enableConnect,
                onChanged: preferencesNotifier.setEnableConnect,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 0–100% brightness for the bottom-bar spectrum.
///
/// Null preference = follow the theme; moving the slider stores an explicit
/// override. The drag is local and committed once at drag end so dragging
/// doesn't issue a database write (and full provider rebuild) per frame.
class _VisualizerBrightnessTile extends HookConsumerWidget {
  const _VisualizerBrightnessTile({required this.themeOpacity});

  final double themeOpacity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final override = ref.watch(
      userPreferencesProvider.select((p) => p.playerVisualizerBrightness),
    );
    final notifier = ref.watch(userPreferencesProvider.notifier);
    final dragging = useState<double?>(null);
    final value = resolveVisualizerBrightness(
      userOverride: dragging.value ?? override,
      themeOpacity: themeOpacity,
    );

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 16 * theme.scaling,
        vertical: 4 * theme.scaling,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(SpotubeIcons.equalizer, size: 16),
              const Gap(8),
              Expanded(
                child: Text(
                  context.l10n.player_visualizer_brightness,
                  style: theme.typography.normal,
                ),
              ),
              Text(
                '${(value * 100).round()}%',
                style: theme.typography.xSmall.copyWith(
                  color: theme.colorScheme.mutedForeground,
                ),
              ),
              if (override != null)
                Tooltip(
                  tooltip: TooltipContainer(
                    child:
                        Text(context.l10n.player_visualizer_brightness_reset),
                  ).call,
                  child: IconButton(
                    variance: ButtonVariance.ghost,
                    icon: const Icon(Icons.restart_alt, size: 16),
                    onPressed: () =>
                        notifier.setPlayerVisualizerBrightness(null),
                  ),
                ),
            ],
          ),
          Text(
            context.l10n.player_visualizer_brightness_description,
            style: theme.typography.small.copyWith(
              color: theme.colorScheme.mutedForeground,
            ),
          ),
          const Gap(4),
          Slider(
            value: SliderValue.single(value),
            min: 0,
            max: 1,
            divisions: 100,
            onChangeStart: (_) => dragging.value = value,
            onChanged: (v) => dragging.value = v.value,
            onChangeEnd: (v) {
              notifier.setPlayerVisualizerBrightness(v.value);
              dragging.value = null;
            },
          ),
        ],
      ),
    );
  }
}

/// Typed strength of the bottom bar's black spectrum fade (0–1, 0.1 steps).
///
/// Bottom-bar only: the Equalizer preview has no mask to adjust. Null
/// preference = the default fade (`1.0`); typing a value and pressing Enter
/// stores it snapped to a step, and anything outside `0..1` is rejected
/// inline instead of being saved.
class _VisualizerFadeTile extends HookConsumerWidget {
  const _VisualizerFadeTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final override = ref.watch(
      userPreferencesProvider.select((p) => p.playerVisualizerFade),
    );
    final notifier = ref.watch(userPreferencesProvider.notifier);
    final controller = useTextEditingController(
      text: formatVisualizerFade(resolveVisualizerFade(override)),
    );
    final invalid = useState(false);

    // Re-sync the field when the stored value changes elsewhere (reset
    // button, a commit snapping the typed text). Typing alone never
    // changes the preference, so in-progress text is left alone.
    useEffect(() {
      controller.text = formatVisualizerFade(
        resolveVisualizerFade(override),
      );
      return null;
    }, [override]);

    void commit(String raw) {
      final parsed = parseVisualizerFade(raw);
      if (parsed == null) {
        invalid.value = true;
        return;
      }
      invalid.value = false;
      notifier.setPlayerVisualizerFade(parsed);
    }

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 16 * theme.scaling,
        vertical: 4 * theme.scaling,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(SpotubeIcons.equalizer, size: 16),
              const Gap(8),
              Expanded(
                child: Text(
                  context.l10n.player_visualizer_fade,
                  style: theme.typography.normal,
                ),
              ),
              Text(
                formatVisualizerFade(resolveVisualizerFade(override)),
                style: theme.typography.xSmall.copyWith(
                  color: theme.colorScheme.mutedForeground,
                ),
              ),
              if (override != null)
                Tooltip(
                  tooltip: TooltipContainer(
                    child: Text(context.l10n.player_visualizer_fade_reset),
                  ).call,
                  child: IconButton(
                    variance: ButtonVariance.ghost,
                    icon: const Icon(Icons.restart_alt, size: 16),
                    onPressed: () {
                      invalid.value = false;
                      notifier.setPlayerVisualizerFade(null);
                    },
                  ),
                ),
            ],
          ),
          Text(
            context.l10n.player_visualizer_fade_description,
            style: theme.typography.small.copyWith(
              color: theme.colorScheme.mutedForeground,
            ),
          ),
          const Gap(8),
          TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            hintText: context.l10n.player_visualizer_fade_hint,
            onChanged: (_) => invalid.value = false,
            onSubmitted: commit,
            onEditingComplete: () => commit(controller.text),
          ),
          if (invalid.value) ...[
            const Gap(4),
            Text(
              context.l10n.player_visualizer_fade_invalid,
              style: theme.typography.small.copyWith(
                color: theme.colorScheme.destructive,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _visualizerStyleLabel(BuildContext context, VisualizerStyle style) {
  final l10n = context.l10n;
  return switch (style) {
    VisualizerStyle.bars => l10n.player_visualizer_style_bars,
    VisualizerStyle.mirrored => l10n.player_visualizer_style_mirrored,
    VisualizerStyle.wave => l10n.player_visualizer_style_wave,
    VisualizerStyle.area => l10n.player_visualizer_style_area,
    VisualizerStyle.capsules => l10n.player_visualizer_style_capsules,
    VisualizerStyle.blocks => l10n.player_visualizer_style_blocks,
    VisualizerStyle.dots => l10n.player_visualizer_style_dots,
    VisualizerStyle.peakLadder => l10n.player_visualizer_style_peak_ladder,
    VisualizerStyle.ridgelines => l10n.player_visualizer_style_ridgelines,
    VisualizerStyle.glow => l10n.player_visualizer_style_glow,
    VisualizerStyle.ribbon => l10n.player_visualizer_style_ribbon,
    VisualizerStyle.skyline => l10n.player_visualizer_style_skyline,
    VisualizerStyle.strings => l10n.player_visualizer_style_strings,
    VisualizerStyle.aurora => l10n.player_visualizer_style_aurora,
    VisualizerStyle.spectrogram => l10n.player_visualizer_style_spectrogram,
    VisualizerStyle.meters => l10n.player_visualizer_style_meters,
    VisualizerStyle.diamonds => l10n.player_visualizer_style_diamonds,
  };
}
