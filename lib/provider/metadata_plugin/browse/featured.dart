import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/metadata_plugin/browse/sections.dart';

/// How many covers the Home carousel holds.
///
/// Matches upstream Spotube, which feeds the whole filtered browse list: the
/// fan paints 0.38 of a cover per slot, so ~20 covers bleed past both edges of
/// a wide window instead of leaving empty margins. The cap only bounds the work.
const int kFeaturedCarouselMaxItems = 20;

/// Picks the carousel's covers out of loaded browse sections.
///
/// The browse contract has no dedicated `featured()` call yet, so the first
/// unique albums and playlists across the sections stand in for it. Artists are
/// skipped: the carousel is square covers, and an avatar would be the only
/// round one in the fan. Deduplicated by kind + id because plugins repeat the
/// same collection across sections.
List<Object> featuredItemsFromSections(
  Iterable<SpotubeBrowseSectionObject<Object>> sections,
) {
  final items = <Object>[];
  final seen = <String>{};

  for (final section in sections) {
    for (final item in section.items) {
      final key = switch (item) {
        SpotubeSimpleAlbumObject() => 'album:${item.id}',
        SpotubeSimplePlaylistObject() => 'playlist:${item.id}',
        _ => null,
      };
      if (key == null || !seen.add(key)) continue;
      items.add(item);
      if (items.length == kFeaturedCarouselMaxItems) return items;
    }
  }

  return items;
}

/// Home carousel items, derived from the already-loaded browse sections.
///
/// One provider owns the fallback so the carousel widget stays a pure view: if
/// the plugin contract grows a featured endpoint, only this file changes.
final homeFeaturedItemsProvider = Provider<List<Object>>((ref) {
  final sections = ref
          .watch(metadataPluginBrowseSectionsProvider)
          .asData
          ?.value
          .items ??
      const <SpotubeBrowseSectionObject<Object>>[];

  return featuredItemsFromSections(sections);
});
