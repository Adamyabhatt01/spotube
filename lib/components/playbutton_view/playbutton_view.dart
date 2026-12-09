import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_undraw/flutter_undraw.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/components/playbutton_view/playbutton_card.dart';
import 'package:spotube/components/playbutton_view/playbutton_tile.dart';
import 'package:spotube/components/waypoint.dart';
import 'package:spotube/extensions/constrains.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/services/kv_store/kv_store.dart';
import 'package:very_good_infinite_list/very_good_infinite_list.dart';

const _dummyPlaybuttonCard = PlaybuttonCard(
  imageUrl: 'https://placehold.co/150x150.png',
  isLoading: false,
  isPlaying: false,
  title: "Playbutton",
  description: "A really cool playbutton",
  isOwner: false,
);

const _dummyPlaybuttonTile = PlaybuttonTile(
  imageUrl: 'https://placehold.co/150x150.png',
  isLoading: false,
  isPlaying: false,
  title: "Playbutton",
  description: "A really cool playbutton",
  isOwner: false,
);

/// A [PlaybuttonCard] grid/list view (selectable) sliver widget
/// with support for infinite scrolling
class PlaybuttonView extends StatelessWidget {
  final int itemCount;
  final Widget Function(BuildContext context, int index) gridItemBuilder;
  final Widget Function(BuildContext context, int index) listItemBuilder;
  final bool hasMore;
  final bool isLoading;
  final VoidCallback onRequestMore;
  final ScrollController controller;

  final Widget? leading;

  /// Shimmer bones shown while [isLoading]. Defaults keep the shared
  /// playbutton dummies; callers with custom rows (e.g. radio) pass bones
  /// matching their own geometry so loading reads as the incoming content.
  final Widget? gridLoadingItem;
  final Widget? listLoadingItem;

  /// Whether to show the grid/list toggle row.
  ///
  /// Phone widths have no room for desktop layout chrome, and the search
  /// tabs already default to a list there. When null the row follows the
  /// same `mdAndUp` breakpoint as the default layout.
  final bool? showLayoutToggle;

  const PlaybuttonView({
    super.key,
    required this.itemCount,
    required this.gridItemBuilder,
    required this.listItemBuilder,
    required this.hasMore,
    required this.isLoading,
    required this.onRequestMore,
    required this.controller,
    this.leading,
    this.gridLoadingItem,
    this.listLoadingItem,
    this.showLayoutToggle,
  });

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constrains) => HookBuilder(builder: (context) {
        // A stored choice outlives the page; without one the layout still
        // follows the breakpoint (list on a phone, grid on desktop).
        final storedLayout = useMemoized(() => KVStoreService.playbuttonGrid);
        final isGrid = useState(storedLayout ?? constrains.mdAndUp);
        final hasUserInteracted = useRef(false);

        useEffect(() {
          if (hasUserInteracted.value || storedLayout != null) return null;
          if (isGrid.value != constrains.mdAndUp) {
            isGrid.value = constrains.mdAndUp;
          }
          return null;
        }, [constrains]);

        return SliverMainAxisGroup(
          slivers: [
            if (showLayoutToggle ?? constrains.mdAndUp)
              SliverToBoxAdapter(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (leading != null) leading!,
                    Toggle(
                      value: isGrid.value,
                      style: const ButtonStyle.outline(
                          density: ButtonDensity.icon),
                      onChanged: (value) {
                        isGrid.value = value;
                        hasUserInteracted.value = true;
                        unawaited(KVStoreService.setPlaybuttonGrid(value));
                      },
                      child: const Icon(SpotubeIcons.grid),
                    ),
                    const SizedBox(width: 8),
                    Toggle(
                      value: !isGrid.value,
                      style: const ButtonStyle.outline(
                          density: ButtonDensity.icon),
                      onChanged: (value) {
                        isGrid.value = !value;
                        hasUserInteracted.value = true;
                        unawaited(KVStoreService.setPlaybuttonGrid(!value));
                      },
                      child: const Icon(SpotubeIcons.list),
                    ),
                  ],
                ),
              ),
            if (showLayoutToggle ?? constrains.mdAndUp) const SliverGap(10),
            // Toggle between grid and list view
            switch ((isGrid.value, isLoading)) {
              (true, _) => !isLoading && itemCount == 0
                  ? SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 10,
                          children: [
                            Undraw(
                              height: 200 * context.theme.scaling,
                              illustration: UndrawIllustration.taken,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            Text(
                              context.l10n.nothing_found,
                              textAlign: TextAlign.center,
                            ).muted().small()
                          ],
                        ),
                      ),
                    )
                  : SliverGrid.builder(
                      itemCount: isLoading ? 6 : itemCount + 1,
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: context.gridCardWidth,
                        mainAxisExtent: context.gridCardHeight,
                        crossAxisSpacing: context.layoutGutter,
                        mainAxisSpacing: context.layoutGutter,
                      ),
                      itemBuilder: (context, index) {
                        if (isLoading) {
                          return gridLoadingItem ??
                              const Skeletonizer(
                                enabled: true,
                                child: _dummyPlaybuttonCard,
                              );
                        }

                        if (index == itemCount) {
                          if (!hasMore) return const SizedBox.shrink();
                          return Waypoint(
                            controller: controller,
                            isGrid: true,
                            onTouchEdge: onRequestMore,
                            child: gridLoadingItem ??
                                const Skeletonizer(
                                  enabled: true,
                                  child: _dummyPlaybuttonCard,
                                ),
                          );
                        }

                        return gridItemBuilder(context, index);
                      },
                    ),
              (false, true) => Skeletonizer.sliver(
                  enabled: true,
                  child: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) =>
                          listLoadingItem ?? _dummyPlaybuttonTile,
                      childCount: 6,
                    ),
                  ),
                ),
              (false, false) => SliverInfiniteList(
                  itemCount: itemCount,
                  loadingBuilder: (context) =>
                      listLoadingItem ??
                      const Skeletonizer(
                        enabled: true,
                        child: _dummyPlaybuttonTile,
                      ),
                  itemBuilder: listItemBuilder,
                  onFetchData: onRequestMore,
                  hasReachedMax: !hasMore,
                  isLoading: isLoading,
                  emptyBuilder: (context) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 10,
                      children: [
                        Undraw(
                          height: 200 * context.theme.scaling,
                          illustration: UndrawIllustration.taken,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        Text(
                          context.l10n.nothing_found,
                          textAlign: TextAlign.center,
                        ).muted().small()
                      ],
                    );
                  },
                ),
            }
          ],
        );
      }),
    );
  }
}
