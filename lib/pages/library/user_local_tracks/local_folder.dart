import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart' as material;
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_undraw/flutter_undraw.dart';
import 'package:fuzzywuzzy/fuzzywuzzy.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:spotube/collections/fake.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/components/button/back_button.dart';
import 'package:spotube/components/dialogs/delete_downloads_dialog.dart';
import 'package:spotube/components/track_presentation/presentation_actions.dart';
import 'package:spotube/extensions/constrains.dart';
import 'package:spotube/extensions/string.dart';
import 'package:spotube/hooks/controllers/use_shadcn_text_editing_controller.dart';
import 'package:spotube/hooks/utils/use_debounce.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/modules/library/local_folder/cache_export_dialog.dart';
import 'package:spotube/components/expandable_search/expandable_search.dart';
import 'package:spotube/components/inter_scrollbar/inter_scrollbar.dart';
import 'package:spotube/components/titlebar/titlebar.dart';
import 'package:spotube/components/track_presentation/sort_tracks_dropdown.dart';
import 'package:spotube/components/track_tile/track_tile.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/provider/local_tracks/local_tracks_provider.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';
import 'package:spotube/utils/service_utils.dart';
import 'package:auto_route/auto_route.dart';
import 'package:spotube/models/sort.dart';

@RoutePage()
class LocalLibraryPage extends HookConsumerWidget {
  static const name = "local_library_page";

  final String location;
  final bool isDownloads;
  final bool isCache;
  const LocalLibraryPage(
    this.location, {
    super.key,
    this.isDownloads = false,
    this.isCache = false,
  });

  Future<void> playLocalTracks(
    WidgetRef ref,
    List<SpotubeLocalTrackObject> tracks, {
    SpotubeLocalTrackObject? currentTrack,
  }) async {
    final playlist = ref.read(audioPlayerProvider);
    final playback = ref.read(audioPlayerProvider.notifier);
    currentTrack ??= tracks.first;
    final isPlaylistPlaying = playlist.containsTracks(tracks);
    if (!isPlaylistPlaying) {
      // `startAt` resolves the tapped row by identity, after the blacklist
      // filter and the URI dedupe; a positional index was off by one
      // whenever an earlier row was filtered out.
      await playback.load(
        tracks,
        startAt: currentTrack,
        autoPlay: true,
      );
    } else if (isPlaylistPlaying &&
        currentTrack.id != playlist.activeTrack?.id) {
      await playback.jumpToTrack(currentTrack);
    }
  }

  Future<void> shufflePlayLocalTracks(
    WidgetRef ref,
    List<SpotubeLocalTrackObject> tracks,
  ) async {
    final playlist = ref.read(audioPlayerProvider);
    final playback = ref.read(audioPlayerProvider.notifier);
    final isPlaylistPlaying = playlist.containsTracks(tracks);
    final shuffledTracks = tracks.shuffled();
    if (isPlaylistPlaying) return;

    await playback.load(
      shuffledTracks,
      initialIndex: 0,
      autoPlay: true,
    );
  }

  Future<void> addToQueueLocalTracks(
    BuildContext context,
    WidgetRef ref,
    List<SpotubeLocalTrackObject> tracks,
  ) async {
    final playlist = ref.read(audioPlayerProvider);
    final playback = ref.read(audioPlayerProvider.notifier);
    final isPlaylistPlaying = playlist.containsTracks(tracks);
    if (isPlaylistPlaying) return;
    await playback.addTracks(tracks);
    if (!context.mounted) return;
    showToastForAction(context, "add-to-queue", tracks.length);
  }

  /// Extracted verbatim from the clear-cache button's `onPressed` — the
  /// confirmation dialog, the recursive delete and the rescan invalidation
  /// are unchanged.
  Future<void> clearCache(BuildContext context, WidgetRef ref) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.clear_cache_confirmation),
        actions: [
          Button.outline(
            onPressed: () {
              Navigator.of(context).pop(false);
            },
            child: Text(context.l10n.decline),
          ),
          Button.destructive(
            onPressed: () async {
              Navigator.of(context).pop(true);
            },
            child: Text(context.l10n.accept),
          ),
        ],
      ),
    );

    if (accepted != true) return;

    final cacheDir = Directory(
      await UserPreferencesNotifier.getMusicCacheDir(),
    );

    if (cacheDir.existsSync()) {
      await cacheDir.delete(recursive: true);
    }

    ref.invalidate(localTracksProvider);
  }

  /// Extracted verbatim from the export button's `onPressed` — the picker,
  /// directory creation and the export dialog wiring are unchanged.
  Future<void> exportCache(BuildContext context) async {
    final exportPath = await FilePicker.platform.getDirectoryPath();

    if (exportPath == null) return;
    final exportDirectory = Directory(exportPath);

    if (!exportDirectory.existsSync()) {
      await exportDirectory.create(recursive: true);
    }

    final cacheDir =
        Directory(await UserPreferencesNotifier.getMusicCacheDir());

    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (context) {
        return LocalFolderCacheExportDialog(
          cacheDir: cacheDir,
          exportDir: exportDirectory,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, ref) {
    final scale = context.theme.scaling;

    final sortBy = useState<SortBy>(SortBy.none);
    final deletingAll = useState(false);
    // Perf: queue-membership + highlight only.
    final queueTracks = ref.watch(audioPlayerProvider.select((s) => s.tracks));
    final activeTrackId =
        ref.watch(audioPlayerProvider.select((s) => s.activeTrack?.id));
    final trackSnapshot = ref.watch(localTracksProvider);
    final isPlaylistPlaying = useMemoized(
      () => AudioPlayerState.listContainsTracks(
        queueTracks,
        trackSnapshot.asData?.value[location] ?? [],
      ),
      [queueTracks, trackSnapshot, location],
    );

    final searchController = useShadcnTextEditingController();
    useValueListenable(searchController);
    // Collapses a burst of keystrokes into one fuzzy pass; clearing the box
    // still filters instantly via the empty fast path below.
    final searchQuery = useDebounce(
      searchController.text,
      const Duration(milliseconds: 200),
    );
    final effectiveQuery = searchController.text.isEmpty ? '' : searchQuery;
    final searchFocus = useFocusNode();
    final isFiltering = useState(false);

    final controller = useScrollController();

    final directorySize = useMemoized(() async {
      final dir = Directory(location);
      final files = await dir.list(recursive: true).toList();

      // Bound the fan-out: a large library would otherwise launch one stat per
      // file at once, saturating the I/O pool and spiking the event loop.
      const wave = 64;
      final targets = files.whereType<File>().toList();
      var sum = 0;
      for (var i = 0; i < targets.length; i += wave) {
        final slice = targets.sublist(i, (i + wave).clamp(0, targets.length));
        final lengths = await Future.wait(slice.map((e) => e.length()));
        sum += lengths.sum;
      }

      return (sum / pow(10, 9)).toStringAsFixed(2);
    }, [location]);

    return SafeArea(
      bottom: false,
      child: Scaffold(
        headers: [
          TitleBar(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 0,
            ),
            surfaceBlur: 0,
            leading: const [BackButton()],
            title: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isDownloads
                      ? context.l10n.downloads
                      : isCache
                          ? context.l10n.cache_folder.capitalize()
                          : location,
                ),
                FutureBuilder<String>(
                  future: directorySize,
                  builder: (context, snapshot) {
                    return Text(
                      "${(snapshot.data ?? 0)} GB",
                    ).xSmall().muted();
                  },
                )
              ],
            ),
            backgroundColor: Colors.transparent,
            trailingGap: 10,
            trailing: [
              if (isCache) ...[
                IconButton.outline(
                  size: ButtonSize.small,
                  icon: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(SpotubeIcons.delete),
                      Text(context.l10n.clear_cache)
                    ],
                  ).xSmall().iconSmall(),
                  onPressed: () => clearCache(context, ref),
                ),
                IconButton.outline(
                  size: ButtonSize.small,
                  icon: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(SpotubeIcons.export),
                      Text(
                        context.l10n.export,
                      )
                    ],
                  ).xSmall().iconSmall(),
                  onPressed: () => exportCache(context),
                ),
              ],
              if (isDownloads)
                IconButton.outline(
                  size: ButtonSize.small,
                  icon: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(SpotubeIcons.trash),
                      Text(context.l10n.delete_all_downloads),
                    ],
                  ).xSmall().iconSmall(),
                  onPressed: deletingAll.value
                      ? null
                      : () async {
                          deletingAll.value = true;
                          try {
                            await showDeleteDownloadsDialog(context, ref);
                          } finally {
                            deletingAll.value = false;
                          }
                        },
                ),
            ],
          ),
        ],
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Row(
                  children: [
                    const Gap(5),
                    Tooltip(
                      tooltip:
                          TooltipContainer(child: Text(context.l10n.play)).call,
                      child: IconButton.primary(
                        onPressed: trackSnapshot.asData?.value != null
                            ? () async {
                                if (trackSnapshot.asData?.value.isNotEmpty ==
                                    true) {
                                  if (!isPlaylistPlaying) {
                                    await playLocalTracks(
                                      ref,
                                      trackSnapshot.asData!.value[location] ??
                                          [],
                                    );
                                  }
                                }
                              }
                            : null,
                        // Same gate as Shuffle play and Add to queue below.
                        // The icon used to swap to a stop square while the
                        // folder was playing, but `onPressed` short-circuits on
                        // exactly that condition — and the only stop available,
                        // `AudioPlayerNotifier.stop`, clears the whole queue
                        // rather than this folder, so the square promised
                        // something no click could deliver.
                        enabled: !isPlaylistPlaying,
                        icon: const Icon(SpotubeIcons.play),
                      ),
                    ),
                    const Gap(5),
                    Tooltip(
                      tooltip:
                          TooltipContainer(child: Text(context.l10n.shuffle))
                              .call,
                      child: IconButton.outline(
                        onPressed: trackSnapshot.asData?.value != null
                            ? () async {
                                if (trackSnapshot.asData?.value.isNotEmpty ==
                                    true) {
                                  if (!isPlaylistPlaying) {
                                    await shufflePlayLocalTracks(
                                      ref,
                                      trackSnapshot.asData!.value[location] ??
                                          [],
                                    );
                                  }
                                }
                              }
                            : null,
                        enabled: !isPlaylistPlaying,
                        icon: const Icon(SpotubeIcons.shuffle),
                      ),
                    ),
                    const Gap(5),
                    Tooltip(
                      tooltip: TooltipContainer(
                              child: Text(context.l10n.add_to_queue))
                          .call,
                      child: IconButton.outline(
                        onPressed: trackSnapshot.asData?.value != null
                            ? () async {
                                if (trackSnapshot.asData?.value.isNotEmpty ==
                                    true) {
                                  if (!isPlaylistPlaying) {
                                    await addToQueueLocalTracks(
                                      context,
                                      ref,
                                      trackSnapshot.asData!.value[location] ??
                                          [],
                                    );
                                  }
                                }
                              }
                            : null,
                        enabled: !isPlaylistPlaying,
                        icon: const Icon(SpotubeIcons.queueAdd),
                      ),
                    ),
                    const Spacer(),
                    if (constraints.smAndDown)
                      ExpandableSearchButton(
                        isFiltering: isFiltering.value,
                        onPressed: (value) => isFiltering.value = value,
                        searchFocus: searchFocus,
                      )
                    else
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 300 * scale,
                          maxHeight: 38 * scale,
                        ),
                        child: ExpandableSearchField(
                          isFiltering: true,
                          onChangeFiltering: (value) {},
                          searchController: searchController,
                          searchFocus: searchFocus,
                        ),
                      ),
                    const Gap(5),
                    SortTracksDropdown(
                      value: sortBy.value,
                      onChanged: (value) {
                        sortBy.value = value;
                      },
                    ),
                    const Gap(5),
                    IconButton.outline(
                      icon: const Icon(SpotubeIcons.refresh),
                      onPressed: () {
                        ref.invalidate(localTracksProvider);
                      },
                    )
                  ],
                ),
              ),
              ExpandableSearchField(
                searchController: searchController,
                searchFocus: searchFocus,
                isFiltering: isFiltering.value,
                onChangeFiltering: (value) => isFiltering.value = value,
              ),
              HookBuilder(builder: (context) {
                return trackSnapshot.when(
                  data: (tracks) {
                    final sortedTracks = useMemoized(() {
                      return ServiceUtils.sortTracks(
                          tracks[location] ?? <SpotubeLocalTrackObject>[],
                          sortBy.value);
                    }, [sortBy.value, tracks]);

                    final filteredTracks = useMemoized(() {
                      if (effectiveQuery.isEmpty) {
                        return sortedTracks;
                      }
                      return sortedTracks
                          .map((e) => (
                                weightedRatio(
                                  "${e.name} - ${e.artists.asString()}",
                                  effectiveQuery,
                                ),
                                e,
                              ))
                          .toList()
                          .sorted(
                            (a, b) => b.$1.compareTo(a.$1),
                          )
                          .where((e) => e.$1 > 50)
                          .map((e) => e.$2)
                          .toList()
                          .toList();
                    }, [effectiveQuery, sortedTracks]);

                    if (!trackSnapshot.isLoading && filteredTracks.isEmpty) {
                      return Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Undraw(
                              illustration: UndrawIllustration.empty,
                              height: 200 * scale,
                              color: context.theme.colorScheme.primary,
                            ),
                            const Gap(10),
                            Text(
                              context.l10n.nothing_found,
                              textAlign: TextAlign.center,
                            ).muted().small()
                          ],
                        ),
                      );
                    }

                    return Expanded(
                      child: material.RefreshIndicator.adaptive(
                        onRefresh: () async {
                          ref.invalidate(localTracksProvider);
                        },
                        child: InterScrollbar(
                          controller: controller,
                          child: Skeletonizer(
                            enabled: trackSnapshot.isLoading,
                            child: CustomScrollView(
                              controller: controller,
                              physics: const AlwaysScrollableScrollPhysics(),
                              slivers: [
                                SliverList.builder(
                                  itemCount: trackSnapshot.isLoading
                                      ? 5
                                      : filteredTracks.length,
                                  itemBuilder: (context, index) {
                                    if (trackSnapshot.isLoading) {
                                      return TrackTile(
                                        isPlaying:
                                            activeTrackId == FakeData.track.id,
                                        track: FakeData.track,
                                        index: index,
                                      );
                                    }

                                    final track = filteredTracks[index];
                                    return TrackTile(
                                      index: index,
                                      isPlaying: activeTrackId == track.id,
                                      track: track,
                                      userPlaylist: false,
                                      onTap: () async {
                                        await playLocalTracks(
                                          ref,
                                          sortedTracks,
                                          currentTrack: track,
                                        );
                                      },
                                    );
                                  },
                                ),
                                const SliverGap(200),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                  loading: () => Expanded(
                    child: Skeletonizer(
                      enabled: true,
                      child: ListView.builder(
                        itemCount: 5,
                        itemBuilder: (context, index) => TrackTile(
                          track: FakeData.track,
                          index: index,
                          isPlaying: activeTrackId == FakeData.track.id,
                        ),
                      ),
                    ),
                  ),
                  error: (error, stackTrace) =>
                      Text(error.toString() + stackTrace.toString()),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}
