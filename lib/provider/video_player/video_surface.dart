import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:spotube/modules/player/video/video_controls.dart';
import 'package:spotube/provider/video_player/video_session.dart';
import 'package:spotube/provider/video_player/video_session_state.dart';

/// View onto the single dedicated video session. `separate` mode is muted;
/// music is not touched. `sameSource` handled by `VideoSessionNotifier`.
///
/// [explicit] marks a surface the user opened themselves (the `/video/:videoId`
/// page). It bypasses the inline-surface preference so "Watch video" still
/// works when the inline section is turned off.
class VideoSurface extends ConsumerStatefulWidget {
  final String videoId;
  final BoxFit fit;
  final bool explicit;

  /// Shows the full transport overlay. Only the fullscreen `/video/:videoId`
  /// page enables this; the inline `player.video` slot is picture-only unless
  /// the theme asks for controls.
  final bool controls;

  /// Shape of the picture box when the parent leaves height unbounded.
  /// A bounded parent always wins (the picture fills the box it is given).
  final double aspectRatio;

  /// Corner radius of the picture, in logical px.
  final double radius;

  /// Picture-height ceiling for this surface (a theme's
  /// `layout.player.videoMaxHeight`); null leaves the user's preference.
  final int? maxHeight;

  const VideoSurface({
    super.key,
    required this.videoId,
    this.fit = BoxFit.contain,
    this.explicit = false,
    this.controls = false,
    this.aspectRatio = 16 / 9,
    this.radius = 0,
    this.maxHeight,
  });

  @override
  ConsumerState<VideoSurface> createState() => _VideoSurfaceState();
}

class _VideoSurfaceState extends ConsumerState<VideoSurface> {
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_open());
    });
  }

  @override
  void didUpdateWidget(covariant VideoSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId) {
      // The same state can be reused for a new track; without this the
      // surface kept showing the previous session (or "Loading…" forever).
      _error = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_open());
      });
    }
  }

  Future<void> _open() async {
    try {
      // The session owns terminal states and its own resolve deadline; no
      // local timeout here, or a slow-but-successful lookup would flash an
      // error that never clears.
      await ref.read(videoPlaybackProvider.notifier).ensureVideo(
            widget.videoId,
            force: widget.explicit,
            maxHeight: widget.maxHeight,
          );
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('[video] surface open failed: $error\n$stackTrace');
      }
      if (mounted) {
        setState(() => _error = error.toString());
      }
    }
  }

  String _label(VideoSessionState? session) {
    if (_error != null) return _error!;
    switch (session?.status ?? VideoSessionStatus.idle) {
      case VideoSessionStatus.unsupported:
        return session?.error ?? 'No video';
      case VideoSessionStatus.failed:
        return session?.error ?? 'Video failed';
      case VideoSessionStatus.stopped:
        return 'Video stopped';
      case VideoSessionStatus.idle:
        return 'Loading video…';
      case VideoSessionStatus.ready:
        return 'Loading video…';
      case VideoSessionStatus.loading:
        return switch (session?.stage ?? VideoStage.none) {
          VideoStage.searching => 'Searching YouTube…',
          VideoStage.stream => 'Loading video stream…',
          VideoStage.mounting => 'Opening video…',
          VideoStage.none => 'Loading video…',
        };
    }
  }

  bool _canRetry(VideoSessionState? session) {
    final status = session?.status ?? VideoSessionStatus.idle;
    return _error != null ||
        status == VideoSessionStatus.failed ||
        status == VideoSessionStatus.unsupported ||
        status == VideoSessionStatus.stopped;
  }

  String _stageLabel(VideoSessionState? session) {
    return switch (session?.stage ?? VideoStage.none) {
      VideoStage.searching => 'Searching YouTube…',
      VideoStage.stream => 'Loading video stream…',
      VideoStage.mounting => 'Opening video…',
      VideoStage.none => 'Loading video…',
    };
  }

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(videoPlayerHostProvider);
    final session = ref.watch(videoPlaybackProvider).valueOrNull;
    final hasPicture = session?.hasPicture ?? false;
    final switching = session?.switching ?? false;
    final heldFrame = session?.heldFrame;

    return ColoredBox(
      color: Colors.black,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stack = Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // Mount the mpv video output only when there is a picture to
              // show (or one is being replaced). Creating a VideoController at
              // startup, before any video is mounted, touches mpv from the UI
              // isolate and crashed.
              if (hasPicture || switching)
                Video(
                  controller: host.controller,
                  fit: widget.fit,
                  fill: Colors.black,
                  controls: NoVideoControls,
                )
              else
                const SizedBox.expand(),
              IgnorePointer(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: heldFrame != null
                      ? Image.memory(
                          heldFrame,
                          key: ValueKey(heldFrame),
                          fit: widget.fit,
                          gaplessPlayback: true,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
              if (hasPicture && widget.controls) const VideoControlsOverlay(),
              if (switching)
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: Colors.white70,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _stageLabel(session),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!hasPicture && !switching)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          _label(session),
                          style: const TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                        if (_canRetry(session)) ...[
                          const SizedBox(height: 12),
                          TextButton(
                            onPressed: () {
                              setState(() => _error = null);
                              unawaited(_open());
                            },
                            child: const Text('Retry'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          );
          // An inline `player.video` node can sit in a slot with unbounded
          // height (a theme column). Expand would forward that infinity to
          // the picture; fall back to the theme's aspect box instead.
          final sized = constraints.hasBoundedHeight
              ? stack
              : AspectRatio(aspectRatio: widget.aspectRatio, child: stack);
          if (widget.radius <= 0) return sized;
          return ClipRRect(
            borderRadius: BorderRadius.circular(widget.radius),
            child: sized,
          );
        },
      ),
    );
  }
}
