import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/modules/player/player_queue.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/video_player/video_session.dart';
import 'package:spotube/provider/video_player/video_surface.dart';

/// The video id the page should show after the active queue track changes.
///
/// A page opened for a real YouTube id is a manual view and stays pinned
/// unless the user explicitly picks a queue row ([force]). A page opened for
/// `track-<id>` follows the queue, including automatic next/previous.
String? followedVideoId({
  required String currentVideoId,
  required String? activeTrackId,
  bool force = false,
}) {
  if (activeTrackId == null || activeTrackId.isEmpty) return null;
  if (!force && !currentVideoId.startsWith('track-')) return null;
  final next = routeKeyForTrackId(activeTrackId);
  return next == currentVideoId ? null : next;
}

/// Fullscreen video. `/video/:videoId`. `track-<id>` keys come from
/// `watchTrack` + `routeKeyForTrack`; raw ids are manual open-by-link.
///
/// Always provides a way back to the app: a top-overlay back button and the
/// system back/Escape behavior. The video is muted; music keeps playing.
///
/// The right-edge queue handle opens a compact version of the player queue
/// over the video. Picking a row jumps the music queue and the page follows
/// the active track, so the video changes without leaving this route.
@RoutePage()
class VideoPage extends HookConsumerWidget {
  final String videoId;

  const VideoPage({super.key, required this.videoId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentVideoId = useState(videoId);
    final queueOpen = useState(false);
    final hasQueue = ref.watch(
      audioPlayerProvider.select((state) => state.tracks.isNotEmpty),
    );
    final activeTrackId = ref.watch(
      audioPlayerProvider.select((state) => state.activeTrack?.id),
    );
    final pictureReady = ref.watch(
      videoPlaybackProvider.select(
        (state) => state.valueOrNull?.hasPicture ?? false,
      ),
    );

    // Warm the next queue track once the current picture is up, so switching
    // from the queue panel only has to mount the already-resolved video.
    useEffect(() {
      if (!pictureReady) return null;
      final queue = ref.read(audioPlayerProvider);
      final nextIndex = queue.currentIndex + 1;
      if (nextIndex < queue.tracks.length) {
        unawaited(
          ref
              .read(videoPlaybackProvider.notifier)
              .warmTrack(queue.tracks[nextIndex]),
        );
      }
      return null;
    }, [pictureReady, activeTrackId]);

    ref.listen(
      audioPlayerProvider.select((state) => state.activeTrack),
      (previous, next) {
        final nextId = followedVideoId(
          currentVideoId: currentVideoId.value,
          activeTrackId: next?.id,
        );
        if (nextId != null) currentVideoId.value = nextId;
      },
    );

    void selectTrack(String trackId) {
      final nextId = followedVideoId(
        currentVideoId: currentVideoId.value,
        activeTrackId: trackId,
        force: true,
      );
      if (nextId != null) currentVideoId.value = nextId;
    }

    Widget content = Stack(
      children: <Widget>[
        Positioned.fill(
          child: VideoSurface(
            videoId: currentVideoId.value,
            explicit: true,
            controls: true,
          ),
        ),
        if (queueOpen.value)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => queueOpen.value = false,
            ),
          ),
        Positioned(
          top: 8,
          left: 8,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: Colors.black54,
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: BackButton(
                color: Colors.white,
                // `maybePop` returns false when there is nothing to pop
                // (deep link); don't trap the user.
                onPressed: () => context.router.maybePop(),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          bottom: 0,
          right: 12,
          child: Center(
            child: IconButton(
              tooltip: context.l10n.queue,
              onPressed:
                  hasQueue ? () => queueOpen.value = !queueOpen.value : null,
              style: IconButton.styleFrom(
                backgroundColor:
                    queueOpen.value ? Colors.white24 : Colors.black54,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.black26,
                disabledForegroundColor: Colors.white38,
                shape: const CircleBorder(),
              ),
              icon: const Icon(SpotubeIcons.queue),
            ),
          ),
        ),
        if (queueOpen.value)
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: 360,
            child: Builder(
              builder: (context) {
                final theme = Theme.of(context);
                return Material(
                  color: theme.colorScheme.surface.withValues(alpha: 0.78),
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.horizontal(
                      left: Radius.circular(12),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Consumer(
                    builder: (context, ref, _) {
                      final playlist = ref.watch(audioPlayerProvider);
                      final notifier = ref.read(audioPlayerProvider.notifier);
                      return PlayerQueue(
                        compact: true,
                        floating: true,
                        playlist: playlist,
                        onJump: (track) async {
                          final jumped = await notifier.jumpToTrack(track);
                          if (jumped) selectTrack(track.id);
                        },
                        onRemove: notifier.removeTrack,
                        onRemoveMany: notifier.removeTracks,
                        onReorder: notifier.moveTrack,
                        onStop: notifier.stop,
                        onClose: () => queueOpen.value = false,
                      );
                    },
                  ),
                );
              },
            ),
          ),
      ],
    );

    if (queueOpen.value) {
      content = Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            queueOpen.value = false;
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(child: content),
    );
  }
}
