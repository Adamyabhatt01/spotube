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
  /// page enables this; the inline `player.video` slot stays picture-only.
  final bool controls;

  const VideoSurface({
    super.key,
    required this.videoId,
    this.fit = BoxFit.contain,
    this.explicit = false,
    this.controls = false,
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
      await ref
          .read(videoPlaybackProvider.notifier)
          .ensureVideo(widget.videoId, force: widget.explicit);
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

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(videoPlayerHostProvider);
    final session = ref.watch(videoPlaybackProvider).valueOrNull;
    final hasPicture = session?.hasPicture ?? false;

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Video(
            controller: host.controller,
            fit: widget.fit,
            fill: Colors.black,
            controls: NoVideoControls,
          ),
          if (hasPicture && widget.controls) const VideoControlsOverlay(),
          if (!hasPicture)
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
      ),
    );
  }
}
