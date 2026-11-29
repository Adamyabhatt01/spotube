import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show ListTile;

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/components/adaptive/adaptive_select_tile.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/visualizer_style.dart';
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
      ),
    ));
    final preferencesNotifier = ref.watch(userPreferencesProvider.notifier);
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
        if (preferences.playerVisualizer)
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

String _visualizerStyleLabel(BuildContext context, VisualizerStyle style) {
  final l10n = context.l10n;
  return switch (style) {
    VisualizerStyle.bars => l10n.player_visualizer_style_bars,
    VisualizerStyle.mirrored => l10n.player_visualizer_style_mirrored,
    VisualizerStyle.wave => l10n.player_visualizer_style_wave,
    VisualizerStyle.area => l10n.player_visualizer_style_area,
    VisualizerStyle.line => l10n.player_visualizer_style_line,
    VisualizerStyle.capsules => l10n.player_visualizer_style_capsules,
    VisualizerStyle.blocks => l10n.player_visualizer_style_blocks,
    VisualizerStyle.dots => l10n.player_visualizer_style_dots,
    VisualizerStyle.ridgelines => l10n.player_visualizer_style_ridgelines,
    VisualizerStyle.glow => l10n.player_visualizer_style_glow,
  };
}
