import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/provider/metadata_plugin/utils/family_paginated.dart';
import 'package:spotube/provider/metadata_plugin/utils/common.dart';

/// Keeps a capped plugin page going.
///
/// Some plugins trim a page to [limit] but still answer `hasMore: false` for a
/// playlist that continues. A full page is the only evidence left that there
/// is another one; the generic `fetchMore` stops as soon as a page adds
/// nothing, so a plugin that ignores `offset` cannot loop on this.
SpotubePaginationResponseObject<T> continueFullPage<T>(
  SpotubePaginationResponseObject<T> page, {
  required int offset,
  required int limit,
}) {
  if (page.hasMore || limit <= 0 || page.items.length < limit) return page;
  return page.copyWith(
    hasMore: true,
    nextOffset: offset + page.items.length,
  );
}

class MetadataPluginPlaylistTracksNotifier
    extends AutoDisposeFamilyPaginatedAsyncNotifier<SpotubeFullTrackObject,
        String> {
  MetadataPluginPlaylistTracksNotifier() : super();

  @override
  fetch(int offset, int limit) async {
    final tracks = await (await metadataPlugin).playlist.tracks(
          arg,
          offset: offset,
          limit: limit,
        );

    return continueFullPage(tracks, offset: offset, limit: limit);
  }

  @override
  build(arg) async {
    ref.cacheFor();

    // The future, not the AsyncValue: watching the value rebuilds (and
    // refetches page 1) once for the loading emission and again for data.
    // A recreated plugin VM still yields a new future, so invalidation on
    // plugin switch is preserved.
    await ref.watch(metadataPluginProvider.future);
    return await fetchGated(() => fetch(0, 20));
  }
}

final metadataPluginPlaylistTracksProvider =
    AutoDisposeAsyncNotifierProviderFamily<MetadataPluginPlaylistTracksNotifier,
        SpotubePaginationResponseObject<SpotubeFullTrackObject>, String>(
  () => MetadataPluginPlaylistTracksNotifier(),
);
