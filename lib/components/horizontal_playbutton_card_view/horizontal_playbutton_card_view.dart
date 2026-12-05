import 'dart:ui';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:spotube/collections/fake.dart';
import 'package:spotube/components/scroll_motion_scope.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/modules/album/album_card.dart';
import 'package:spotube/modules/artist/artist_card.dart';
import 'package:spotube/modules/playlist/playlist_card.dart';
import 'package:very_good_infinite_list/very_good_infinite_list.dart';

class HorizontalPlaybuttonCardView<T> extends HookWidget {
  final Widget title;
  final List<T> items;
  final Widget? error;
  final VoidCallback onFetchMore;
  final bool isLoadingNextPage;
  final bool hasNextPage;
  final Widget? titleTrailing;

  HorizontalPlaybuttonCardView({
    required this.title,
    required this.items,
    required this.hasNextPage,
    required this.onFetchMore,
    required this.isLoadingNextPage,
    this.titleTrailing,
    this.error,
    super.key,
  }) : assert(
          items.every(
            (item) =>
                item is SpotubeSimpleAlbumObject ||
                item is SpotubeSimplePlaylistObject ||
                item is SpotubeFullArtistObject,
          ),
        );

  @override
  Widget build(BuildContext context) {
    final scrollController = useScrollController();
    // The artist card is taller than the album/playlist one (a round avatar
    // plus name plus badge), and a row sizes for its tallest member: an
    // otherwise-album row where a single artist slipped in used to clip it.
    final hasArtistCard = items.any((s) => s is SpotubeFullArtistObject);
    final cardsExtent = playbuttonCardExtent(context, hasArtist: hasArtistCard);

    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: DefaultTextStyle(
                  style: context.theme.typography.h4.copyWith(
                    color: context.theme.colorScheme.foreground,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: title,
                ),
              ),
              if (titleTrailing != null) titleTrailing!,
            ],
          ),
          if (error != null)
            error!
          else
            SizedBox(
              height: cardsExtent,
              child: NotificationListener(
                // disable multiple scrollbar to use this
                onNotification: (notification) => true,
                // Reports carousel motion to the shared scroll signal below
                // the swallow above: horizontal flings otherwise never reach
                // the app scope, and chrome keeps re-blurring through them.
                // Mobile-gated like the app scope; desktop behavior unchanged.
                child: ScrollMotionScope(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      dragDevices: PointerDeviceKind.values.toSet(),
                    ),
                    child: items.isEmpty
                        ? ListView.builder(
                            scrollDirection: Axis.horizontal,
                            itemCount: 5,
                            itemBuilder: (context, index) {
                              return AlbumCard(FakeData.albumSimple);
                            },
                          )
                        : InfiniteList(
                            scrollController: scrollController,
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(vertical: 8.0),
                            itemCount: items.length,
                            onFetchData: onFetchMore,
                            loadingBuilder: (context) => Skeletonizer(
                                  enabled: true,
                                  child: hasArtistCard
                                      ? ArtistCard(FakeData.artist)
                                      : AlbumCard(FakeData.albumSimple),
                                ),
                            isLoading: isLoadingNextPage,
                            hasReachedMax: !hasNextPage,
                            separatorBuilder: (context, index) =>
                                Gap(context.layoutGutter),
                            itemBuilder: (context, index) {
                              final item = items[index];

                              return switch (item) {
                                SpotubeSimplePlaylistObject() => PlaylistCard(
                                    item as SpotubeSimplePlaylistObject),
                                SpotubeSimpleAlbumObject() =>
                                  AlbumCard(item as SpotubeSimpleAlbumObject),
                                SpotubeFullArtistObject() =>
                                  ArtistCard(item as SpotubeFullArtistObject),
                                _ => const SizedBox.shrink(),
                              };
                            }),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
