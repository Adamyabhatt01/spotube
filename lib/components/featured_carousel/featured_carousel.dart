import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:auto_route/auto_route.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/components/image/universal_image.dart';
import 'package:spotube/components/play_pause_icon.dart';
import 'package:spotube/extensions/constrains.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/modules/home/home_search_suggestions.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';

/// The signed strength of a cover's fan effect, 0 at the centre and ±1 at
/// half a cover (or further) away.
///
/// Straight port of upstream Spotube's `CoverflowGeometry.effectFactor`:
/// `relative` is the distance measured in covers, ramping linearly to full
/// effect over the first half cover. Sign carries the side.
double coverflowEffectFactor(double distance, double coverSize) {
  final relative = distance / coverSize;
  final magnitude = (relative.abs() / 0.5).clamp(0.0, 1.0);
  return relative.isNegative ? -magnitude : magnitude;
}

/// The shortest signed offset, in items, from the carousel's fractional
/// [value] to item [index] on a loop of [count] items.
///
/// The fan never ends: items wrap, so the cover just left of the first is one
/// slot away from the last. The result is in `(-count/2, count/2]`.
double loopedIndexDistance(int index, double value, int count) {
  final half = count / 2;
  var distance = (index - value) % count;
  if (distance > half) distance -= count;
  return distance;
}

/// The virtual (unwrapped) index of [index] nearest to [value], so a tap can
/// animate along the shortest path across the loop seam.
int nearestLoopedIndex(int index, double value, int count) {
  final base = value.round();
  return base + loopedIndexDistance(index, base.toDouble(), count).round();
}

/// The item centred at fractional [value], wrapped into `0..count-1`.
int centeredLoopedIndex(double value, int count) => value.round() % count;

/// A coverflow of featured albums and playlists for Home.
///
/// Port of upstream Spotube's Compose `FeaturedCarousel` + `Coverflow`: slots
/// are [slotRatio] of a cover wide, so covers overlap into a 3D fan. The
/// centred cover is upright and undimmed; neighbours rotate, shrink, dim and
/// spread by [coverflowEffectFactor]. The fan loops, so dragging, wheeling or
/// flipping past either end lands on the other side. Tapping a neighbour brings
/// it to the centre; tapping the centre opens it. Only the centre shows the
/// glass play button, and it goes through the same suggestion playback path as
/// the search panel and the cards.
class FeaturedCarousel extends HookConsumerWidget {
  final List<Object> items;

  const FeaturedCarousel({required this.items, super.key});

  /// Upstream `CoverflowParams.offset`: slot width as a fraction of a cover.
  static const double _slotRatio = 0.38;

  /// Upstream `CoverflowParams.shift`: horizontal spread of a fully turned
  /// neighbour, as a fraction of the slot.
  static const double _shift = 0.255;

  /// Upstream `CoverflowParams.zoom`: scale of a fully turned neighbour.
  static const double _zoom = 0.7864;

  /// Upstream `CoverflowParams.angle`, in radians.
  static const double _angle = 12 * math.pi / 180;

  /// Perspective strength (1 / camera distance in logical pixels).
  ///
  /// Compose leaves the camera at its platform default, which is a fairly flat
  /// perspective; 0.0008 (~1250 px) matches how little the screenshot's side
  /// covers are distorted.
  static const double _perspective = 0.0008;

  /// The fan is unbounded (positions wrap), so the controller only needs a
  /// range wide enough that a session never reaches its ends.
  static const double _loopBound = 1e6;

  @override
  Widget build(BuildContext context, ref) {
    final isCompact = MediaQuery.sizeOf(context).mdAndDown;
    final height = (isCompact ? 200.0 : 300.0) * context.theme.scaling;
    final initialIndex = items.isEmpty ? 0 : items.length ~/ 2;

    final ticker = useSingleTickerProvider();
    final controller = useMemoized(
      () => AnimationController(
        vsync: ticker,
        value: initialIndex.toDouble(),
        lowerBound: -_loopBound,
        upperBound: _loopBound,
        duration: const Duration(milliseconds: 320),
      ),
      [items.length],
    );
    useEffect(() => () => controller.dispose(), [controller]);

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final wheelSteps = useRef(0.0);

    final collections =
        ref.watch(audioPlayerProvider.select((state) => state.collections));
    final player = ref.read(audioPlayerPortProvider);
    final playing = useStream(player.playingStream).data ?? player.isPlaying;
    // One collection at a time can be preparing; keyed so a slow fetch for
    // one cover cannot spin the button of the one that replaced it.
    final preparing = useState<String?>(null);

    String? collectionId(Object item) => switch (item) {
          SpotubeSimpleAlbumObject() => item.id,
          SpotubeSimplePlaylistObject() => item.id,
          _ => null,
        };

    LibrarySearchSuggestion? suggestionFor(Object item) => switch (item) {
          SpotubeSimpleAlbumObject() => AlbumSearchSuggestion(item),
          SpotubeSimplePlaylistObject() => PlaylistSearchSuggestion(item),
          _ => null,
        };

    void open(Object item) {
      switch (item) {
        case SpotubeSimpleAlbumObject():
          context.navigateTo(AlbumRoute(id: item.id, album: item));
        case SpotubeSimplePlaylistObject():
          context.navigateTo(PlaylistRoute(id: item.id, playlist: item));
        default:
      }
    }

    Future<void> play(Object item) async {
      final id = collectionId(item);
      if (id == null) return;
      if (collections.contains(id)) {
        if (playing) {
          await player.pause();
        } else {
          await player.resume();
        }
        return;
      }

      final suggestion = suggestionFor(item);
      if (suggestion == null) return;
      preparing.value = id;
      try {
        await playLibrarySuggestion(context, ref, suggestion);
      } finally {
        if (context.mounted) preparing.value = null;
      }
    }

    void animateTo(double target) {
      if (reduceMotion) {
        controller.value = target;
        return;
      }
      controller.animateTo(target, curve: Curves.easeOutCubic);
    }

    if (items.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewportWidth = constraints.maxWidth;
          final coverSize = math.min(viewportWidth, height);
          final slot = coverSize * _slotRatio;

          return ClipRect(
            child: Focus(
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                  return KeyEventResult.ignored;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                  animateTo(controller.value.roundToDouble() - 1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                  animateTo(controller.value.roundToDouble() + 1);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Listener(
                // Horizontal trackpad/wheel only: vertical wheel belongs to
                // the page scroll.
                onPointerSignal: (event) {
                  if (event is! PointerScrollEvent) return;
                  if (event.scrollDelta.dx == 0) return;
                  // Trackpad deltas are much smaller than a slot; accumulate
                  // until a whole cover has been asked for.
                  wheelSteps.value += event.scrollDelta.dx;
                  final steps = (wheelSteps.value / slot).truncate();
                  if (steps == 0) return;
                  wheelSteps.value -= steps * slot;
                  animateTo(controller.value.roundToDouble() + steps);
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) {
                    controller.stop();
                  },
                  onHorizontalDragUpdate: (details) {
                    controller.value -= details.delta.dx / slot;
                  },
                  onHorizontalDragEnd: (details) {
                    final velocity = details.primaryVelocity ?? 0;
                    var target = controller.value.roundToDouble();
                    if (velocity.abs() > 250) {
                      target = (controller.value - velocity.sign * 0.5)
                          .roundToDouble();
                    }
                    animateTo(target);
                  },
                  child: AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) {
                      final value = controller.value;
                      final centeredIndex =
                          centeredLoopedIndex(value, items.length);
                      // Upstream treats only the exactly-centred cover as
                      // selected; the 300ms fades smooth the hand-off.
                      bool isCentered(int index) => index == centeredIndex;
                      // Paint the nearest cover last so it sits on top of the
                      // fan, the way upstream's zIndex does.
                      final cards = [
                        for (var i = 0; i < items.length; i++)
                          (
                            index: i,
                            distance: loopedIndexDistance(
                                  i,
                                  value,
                                  items.length,
                                ) *
                                slot,
                          ),
                      ]..sort(
                          (a, b) =>
                              b.distance.abs().compareTo(a.distance.abs()),
                        );

                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (final card in cards)
                            _cover(
                              context: context,
                              index: card.index,
                              item: items[card.index],
                              distance: card.distance,
                              coverSize: coverSize,
                              slot: slot,
                              viewportWidth: viewportWidth,
                              height: height,
                              centered: isCentered(card.index),
                              onTap: () {
                                if (isCentered(card.index)) {
                                  open(items[card.index]);
                                } else {
                                  animateTo(nearestLoopedIndex(
                                    card.index,
                                    value,
                                    items.length,
                                  ).toDouble());
                                }
                              },
                              playButton: _playButton(
                                items[card.index],
                                collections: collections,
                                playing: playing,
                                preparing: preparing.value,
                                onPressed: () => play(items[card.index]),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _cover({
    required BuildContext context,
    required int index,
    required Object item,
    required double distance,
    required double coverSize,
    required double slot,
    required double viewportWidth,
    required double height,
    required bool centered,
    required VoidCallback onTap,
    required Widget playButton,
  }) {
    final factor = coverflowEffectFactor(distance, coverSize);
    final title = switch (item) {
      SpotubeSimpleAlbumObject() => item.name,
      SpotubeSimplePlaylistObject() => item.name,
      _ => '',
    };
    final subtitle = switch (item) {
      SpotubeSimpleAlbumObject() => item.artists.asString(),
      SpotubeSimplePlaylistObject() =>
        item.description.isNotEmpty ? item.description : item.owner.name,
      _ => '',
    };
    final image = switch (item) {
      SpotubeSimpleAlbumObject() => item.images
          .from200PxTo300PxOrSmallestImage(ImagePlaceholder.collection),
      SpotubeSimplePlaylistObject() => item.images
          .from200PxTo300PxOrSmallestImage(ImagePlaceholder.collection),
      _ => '',
    };

    return Positioned(
      left: viewportWidth / 2 -
          coverSize / 2 +
          distance +
          slot * _shift * factor,
      top: (height - coverSize) / 2,
      width: coverSize,
      height: coverSize,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, _perspective)
          ..rotateY(-_angle * factor),
        child: Transform.scale(
          scale: 1 - (1 - _zoom) * factor.abs(),
          child: Semantics(
            key: ValueKey('featured-card-$index'),
            button: true,
            selected: centered,
            label: '$title, $subtitle',
            child: GestureDetector(
              onTap: onTap,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    UniversalImage(path: image, fit: BoxFit.cover),
                    IgnorePointer(
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 300),
                        opacity: centered ? 0 : 1,
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                    IgnorePointer(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: SizedBox(
                          height: math.min(140, coverSize),
                          width: double.infinity,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.9),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      context.theme.typography.textLarge.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const Gap(4),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.theme.typography.small.copyWith(
                                    color: Colors.white
                                        .withValues(alpha: 0.85),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Gap(12),
                          AnimatedOpacity(
                            duration: const Duration(milliseconds: 300),
                            opacity: centered ? 1 : 0,
                            child: IgnorePointer(
                              ignoring: !centered,
                              child: playButton,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _playButton(
    Object item, {
    required List<String> collections,
    required bool playing,
    required String? preparing,
    required VoidCallback onPressed,
  }) {
    final id = switch (item) {
      SpotubeSimpleAlbumObject() => item.id,
      SpotubeSimplePlaylistObject() => item.id,
      _ => null,
    };
    final loaded = id != null && collections.contains(id);

    return ClipOval(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Container(
            width: 44,
            height: 44,
            color: Colors.white.withValues(alpha: 0.1),
            alignment: Alignment.center,
            child: preparing == id
                ? const CircularProgressIndicator(size: 15)
                : AnimatedPlayPauseIcon(
                    isPlaying: loaded && playing,
                    size: 20,
                    color: Colors.white,
                  ),
          ),
        ),
      ),
    );
  }
}
