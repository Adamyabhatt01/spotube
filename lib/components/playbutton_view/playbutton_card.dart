import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/components/image/universal_image.dart';
import 'package:spotube/components/play_pause_icon.dart';
import 'package:spotube/components/playbutton_view/collection_row_policy.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/extensions/string.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/utils/platform.dart';

/// Fades an overlay in when the pointer hovers its card.
///
/// Touch input never reports a hovered state, so on mobile the animated target
/// is a constant and both implicit animations - two controllers and two
/// tickers per card - exist only to be mounted and disposed as the grid
/// recycles cards while scrolling. [animated] is a parameter rather than a read
/// of [kIsMobile] because the platform flags come from the host process, so a
/// test could otherwise only ever exercise one of the two shapes.
@visibleForTesting
Widget hoverReveal({
  required bool shown,
  required Duration duration,
  required bool animated,
  required Widget child,
}) {
  if (!animated) {
    // Held at zero rather than dropped: the slot keeps the play button where it
    // is while the card loads, exactly as the faded animation did.
    return shown ? child : Opacity(opacity: 0, child: child);
  }
  return AnimatedScale(
    curve: Curves.easeOutBack,
    duration: duration,
    scale: shown ? 1 : 0.7,
    child: AnimatedOpacity(
      duration: duration,
      opacity: shown ? 1 : 0,
      child: child,
    ),
  );
}

class PlaybuttonCard extends StatelessWidget {
  final void Function()? onTap;
  final void Function()? onPlaybuttonPressed;
  final void Function()? onAddToQueuePressed;
  final void Function()? onPinPressed;

  /// Tapping the cover plays (or resumes) the collection. Null keeps the
  /// cover as part of the card's navigation tap.
  final void Function()? onCoverTap;

  /// The theme-managed row policy: which trailing actions render, whether the
  /// cover plays, whether the subtitle shows, and how dense the row is.
  /// See `CollectionRowPolicy` for the defaults.
  final CollectionRowPolicy rowPolicy;

  final String? description;

  final String? imageUrl;
  final Widget? image;

  /// Whether this card's collection is in the player's queue.
  ///
  /// Drives the "is it queued" state, NOT the play/pause icon: a paused
  /// collection stays in the queue, so the icon has to follow the audio.
  final bool isPlaying;

  /// Whether the audio is currently sounding from this collection.
  ///
  /// This is what the play/pause icon shows. It differs from [isPlaying]
  /// the moment playback is paused — which is when the icon used to get
  /// stuck showing "pause".
  final bool isActuallyPlaying;

  final bool isLoading;

  /// Add-to-queue work only. Kept separate from [isLoading] so filling the
  /// queue never turns the play/pause control into a spinner.
  final bool isQueueLoading;
  final bool isPinned;
  final String title;
  final bool isOwner;

  const PlaybuttonCard({
    required this.isPlaying,
    this.isActuallyPlaying = false,
    required this.isLoading,
    this.isQueueLoading = false,
    required this.title,
    this.description,
    this.onPlaybuttonPressed,
    this.onAddToQueuePressed,
    this.onPinPressed,
    this.onTap,
    this.onCoverTap,
    this.rowPolicy = const CollectionRowPolicy(),
    this.isOwner = false,
    this.isPinned = false,
    this.imageUrl,
    this.image,
    super.key,
  }) : assert(
          imageUrl != null || image != null,
          "imageUrl and image can't be null at the same time",
        );

  @override
  Widget build(BuildContext context) {
    final unescapeHtml = description.strippedHtml();
    final gridCoverSize = context.gridCardWidth;
    // Row-policy props may override the card cover edge and corner radius.
    final coverSize = rowPolicy.coverSize?.toDouble() ?? gridCoverSize;
    final coverRadius = rowPolicy.coverRadius == null
        ? BorderRadius.circular(context.cardCornerRadius)
        : BorderRadius.circular(rowPolicy.coverRadius!.toDouble());
    // A play spinner is only honest while nothing is sounding. This guards
    // against a caller whose loading flag outlives audible playback (for
    // example, a slow manifest after a downloaded copy has already started).
    final showPlaySpinner = isLoading && !isActuallyPlaying;
    // A preparation flag can outlive audio startup. Once the collection is
    // audible, the control has to become an enabled pause button even if the
    // source manifest (or a tail fetch) is still settling.
    final canPressPlay = !isLoading || isActuallyPlaying;

    final cover = imageUrl != null
        ? Container(
            width: coverSize,
            height: coverSize,
            decoration: BoxDecoration(
              borderRadius: coverRadius,
              image: DecorationImage(
                image: UniversalImage.imageProvider(
                  imageUrl!,
                  height: coverSize * 4 / 3,
                  width: coverSize * 4 / 3,
                ),
                fit: BoxFit.cover,
              ),
            ),
          )
        : SizedBox(
            width: coverSize,
            height: coverSize,
            child: ClipRRect(
              borderRadius: coverRadius,
              child: image!,
            ),
          );

    // First in the Stack: the overlay buttons are hit-tested before it, so
    // play/queue/pin keep their own small taps while the rest of the cover
    // falls through to CardImage's whole-card navigation tap.
    return SizedBox(
      width: coverSize,
      child: CardImage(
        image: Stack(
          children: [
            // Bottom-most capture: if the theme routes cover taps to play,
            // this widget wins everywhere the overlay buttons do not.
            if (onCoverTap != null)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onCoverTap,
                ),
              ),
            cover,
            StatedWidget.builder(
              builder: (context, states) {
                // Touch never reports hover, so the corner buttons stay shown
                // there. They are small descendants of CardImage's Button and
                // only win their own regions; everywhere else the tap falls
                // through to the card's navigation.
                final hovered =
                    states.contains(WidgetState.hovered) || kIsMobile;
                return Positioned(
                  right: 8,
                  bottom: 8,
                  child: Column(
                    children: [
                      if (rowPolicy.showQueue)
                        hoverReveal(
                          shown: hovered && !isLoading,
                          duration: const Duration(milliseconds: 300),
                          animated: !kIsMobile,
                          child: IconButton.secondary(
                            icon: const Icon(SpotubeIcons.queueAdd),
                            onPressed: onAddToQueuePressed,
                            enabled: !isLoading && !isQueueLoading,
                            size: ButtonSize.small,
                          ),
                        ),
                      if (rowPolicy.showQueue && rowPolicy.showPlay)
                        const Gap(5),
                      if (rowPolicy.showPlay)
                        hoverReveal(
                          shown: hovered || isPlaying || isLoading,
                          duration: const Duration(milliseconds: 150),
                          animated: !kIsMobile,
                          child: IconButton.secondary(
                            icon: switch ((
                              showPlaySpinner,
                              isActuallyPlaying
                            )) {
                              (true, _) => const CircularProgressIndicator(
                                  size: 15,
                                ),
                              (false, _) => AnimatedPlayPauseIcon(
                                  isPlaying: isActuallyPlaying,
                                ),
                            },
                            enabled: canPressPlay,
                            onPressed: onPlaybuttonPressed,
                            size: ButtonSize.small,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
            if (isOwner)
              const Positioned(
                right: 5,
                top: 5,
                child: SecondaryBadge(
                  style: ButtonStyle.secondaryIcon(
                    shape: ButtonShape.circle,
                    size: ButtonSize.small,
                  ),
                  child: Icon(SpotubeIcons.user),
                ),
              ),
            // Pin affordance, mirroring the play button's hover reveal.
            // Top-left: top-right carries the owner badge. On touch there is
            // no hover, so the button only exists when pinned — an invisible
            // Opacity-zero button would still swallow taps on the cover.
            if (rowPolicy.showPin &&
                onPinPressed != null &&
                (isPinned || !kIsMobile))
              StatedWidget.builder(
                builder: (context, states) {
                  final hovered = states.contains(WidgetState.hovered);
                  return Positioned(
                    left: 8,
                    top: 8,
                    child: hoverReveal(
                      shown: isPinned || hovered,
                      duration: const Duration(milliseconds: 150),
                      animated: !kIsMobile,
                      child: Tooltip(
                        tooltip: TooltipContainer(
                          child: Text(isPinned
                              ? context.l10n.unpin_from_sidebar
                              : context.l10n.pin_to_sidebar),
                        ).call,
                        child: IconButton.secondary(
                          icon: Icon(
                            isPinned ? SpotubeIcons.pinOn : SpotubeIcons.pinOff,
                          ),
                          onPressed: onPinPressed,
                          size: ButtonSize.small,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
        title: Tooltip(
          tooltip: TooltipContainer(child: Text(title)).call,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        subtitle: rowPolicy.showSubtitle
            ? Text(
                unescapeHtml.isEmpty ? "\n" : unescapeHtml,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              )
            : null,
        onPressed: onTap,
      ),
    );
  }
}
