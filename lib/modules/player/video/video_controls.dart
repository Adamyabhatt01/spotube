import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/extensions/duration.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/video_player/video_quality_provider.dart';
import 'package:spotube/provider/video_player/video_session.dart';
import 'package:spotube/provider/video_player/video_session_state.dart';
import 'package:spotube/provider/video_player/video_sound_mode_provider.dart';
import 'package:spotube/provider/volume_provider.dart';

/// Full-screen transport overlay. Rendering is skipped until the session has a
/// real picture; the surface keeps showing its own loading/error state before
/// that.
class VideoControlsOverlay extends ConsumerStatefulWidget {
  const VideoControlsOverlay({super.key});

  @override
  ConsumerState<VideoControlsOverlay> createState() =>
      _VideoControlsOverlayState();
}

class _VideoControlsOverlayState extends ConsumerState<VideoControlsOverlay> {
  @override
  Widget build(BuildContext context) {
    final session = ref.watch(videoPlaybackProvider).valueOrNull;
    if (session == null || !session.hasPicture) {
      return const SizedBox.shrink();
    }

    final activeTrack = ref.watch(
      audioPlayerProvider.select((state) => state.activeTrack),
    );
    final followsMusic =
        activeTrack != null && session.videoId == routeKeyForTrack(activeTrack);

    final music = ref.watch(audioPlayerPortProvider);
    final host = ref.watch(videoPlayerHostProvider);
    final soundMode = ref.watch(videoSoundModeProvider);
    final quality = ref.watch(videoQualityProvider);
    final musicVolume = ref.watch(volumeProvider);

    final videoAudio = session.mountedAudio;
    final hasAudio = session.selection?.hasAudio ?? false;
    final canToggleSound = hasAudio;
    final playingStream =
        followsMusic ? music.playingStream : host.playingStream;
    final positionStream =
        followsMusic ? music.positionStream : host.positionStream;
    final durationStream =
        followsMusic ? music.durationStream : host.durationStream;
    final initialPlaying =
        followsMusic ? ref.read(audioPlayerProvider).playing : host.isPlaying;
    final initialPosition = followsMusic ? music.position : host.position;
    final initialDuration = followsMusic ? music.duration : host.duration;
    final currentHeight = session.selection?.video.height;
    final qualityOptions = _heights(session);

    return StreamBuilder<bool>(
      stream: playingStream,
      initialData: initialPlaying,
      builder: (context, playingSnapshot) {
        final playing = playingSnapshot.data ?? initialPlaying;
        return StreamBuilder<Duration>(
          stream: positionStream,
          initialData: initialPosition,
          builder: (context, positionSnapshot) {
            final position = positionSnapshot.data ?? initialPosition;
            return StreamBuilder<Duration>(
              stream: durationStream,
              initialData: initialDuration,
              builder: (context, durationSnapshot) {
                final duration = durationSnapshot.data ?? initialDuration;
                return StreamBuilder<double>(
                  stream: videoAudio ? host.volumeStream : null,
                  initialData: videoAudio ? host.volume : musicVolume,
                  builder: (context, volumeSnapshot) {
                    final volume = videoAudio
                        ? (volumeSnapshot.data ?? host.volume)
                        : musicVolume;
                    return _ControlsChrome(
                      playing: playing,
                      matchLabel: session.matchLabel,
                      builder: (hold) => VideoControlsBar(
                        playing: playing,
                        position: position,
                        duration: duration,
                        volume: volume,
                        videoAudio: videoAudio,
                        canToggleSound: canToggleSound,
                        quality: quality,
                        currentHeight: currentHeight,
                        qualityOptions: qualityOptions,
                        onTogglePlayPause: () {
                          unawaited(
                            ref
                                .read(videoPlaybackProvider.notifier)
                                .togglePlayback(),
                          );
                        },
                        onSeek: (target) {
                          unawaited(
                            ref
                                .read(videoPlaybackProvider.notifier)
                                .seekTo(target),
                          );
                        },
                        onVolumeChanged: (value) {
                          if (videoAudio) {
                            unawaited(
                              ref
                                  .read(videoPlaybackProvider.notifier)
                                  .setVolume(value),
                            );
                          } else {
                            unawaited(
                              ref
                                  .read(volumeProvider.notifier)
                                  .setVolume(value),
                            );
                          }
                        },
                        onToggleMute: () {
                          if (videoAudio) {
                            unawaited(
                              ref
                                  .read(videoPlaybackProvider.notifier)
                                  .toggleMute(),
                            );
                          } else {
                            final current = ref.read(volumeProvider);
                            unawaited(
                              ref
                                  .read(volumeProvider.notifier)
                                  .setMuted(current > 0),
                            );
                          }
                        },
                        onToggleSoundMode: () {
                          if (!canToggleSound) return;
                          // Follow the session's mode, not the last mounted
                          // track: a failed audio attach leaves the mode on
                          // `sameSource` while music is audible.
                          final next = soundMode == VideoSoundMode.sameSource
                              ? VideoSoundMode.separate
                              : VideoSoundMode.sameSource;
                          unawaited(
                            ref
                                .read(videoSoundModeProvider.notifier)
                                .setMode(next),
                          );
                        },
                        onQualitySelected: (value) {
                          unawaited(
                            ref
                                .read(videoQualityProvider.notifier)
                                .setQuality(value),
                          );
                        },
                        onMenuVisibilityChanged: hold,
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  List<int> _heights(VideoSessionState session) {
    final heights = <int>{
      for (final row in session.bundle?.videoRows ?? const [])
        if (!row.isStillCover && (row.height ?? 0) > 0) row.height!,
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    return heights;
  }
}

/// Visible/hidden chrome around the bar. Controls stay up while paused and
/// fade out after a few seconds while playing.
class _ControlsChrome extends StatefulWidget {
  final bool playing;
  final String? matchLabel;
  final Widget Function(ValueChanged<bool> hold) builder;

  const _ControlsChrome({
    required this.playing,
    required this.matchLabel,
    required this.builder,
  });

  @override
  State<_ControlsChrome> createState() => _ControlsChromeState();
}

class _ControlsChromeState extends State<_ControlsChrome> {
  static const _hideAfter = Duration(seconds: 3);

  bool _visible = true;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _scheduleHide();
  }

  @override
  void didUpdateWidget(covariant _ControlsChrome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;
    if (widget.playing) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
      if (!_visible) setState(() => _visible = true);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!widget.playing) return;
    _hideTimer = Timer(_hideAfter, () {
      if (mounted) setState(() => _visible = false);
    });
  }

  void _show() {
    if (!_visible) setState(() => _visible = true);
    _scheduleHide();
  }

  void _toggle() {
    if (_visible) {
      _hideTimer?.cancel();
      setState(() => _visible = false);
    } else {
      _show();
    }
  }

  /// A popup/menu is open: keep the chrome up until it closes.
  void _setHold(bool hold) {
    _hideTimer?.cancel();
    if (hold) {
      if (!_visible) setState(() => _visible = true);
      return;
    }
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggle,
      child: MouseRegion(
        onHover: (_) => _show(),
        child: AnimatedOpacity(
          opacity: _visible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: IgnorePointer(
            ignoring: !_visible,
            child: Stack(
              children: <Widget>[
                const Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[
                            Colors.black54,
                            Colors.transparent,
                            Colors.transparent,
                            Colors.black87,
                          ],
                          stops: <double>[0, 0.25, 0.58, 1],
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.matchLabel != null)
                  Positioned(
                    top: 16,
                    right: 16,
                    child: _MatchChip(label: widget.matchLabel!),
                  ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {},
                    child: widget.builder(_setHold),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The controls themselves. Kept free of providers so layout and callbacks can
/// be exercised in a plain widget test.
class VideoControlsBar extends StatefulWidget {
  final bool playing;
  final Duration position;
  final Duration duration;
  final double volume;
  final bool videoAudio;
  final bool canToggleSound;
  final int quality;
  final int? currentHeight;
  final List<int> qualityOptions;
  final VoidCallback onTogglePlayPause;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleSoundMode;
  final ValueChanged<int> onQualitySelected;
  final ValueChanged<bool> onMenuVisibilityChanged;

  const VideoControlsBar({
    super.key,
    required this.playing,
    required this.position,
    required this.duration,
    required this.volume,
    required this.videoAudio,
    required this.canToggleSound,
    required this.quality,
    required this.currentHeight,
    required this.qualityOptions,
    required this.onTogglePlayPause,
    required this.onSeek,
    required this.onVolumeChanged,
    required this.onToggleMute,
    required this.onToggleSoundMode,
    required this.onQualitySelected,
    required this.onMenuVisibilityChanged,
  });

  @override
  State<VideoControlsBar> createState() => _VideoControlsBarState();
}

class _VideoControlsBarState extends State<VideoControlsBar> {
  int? _draggingMs;

  @override
  void didUpdateWidget(covariant VideoControlsBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new upload can have a shorter duration; don't hold a stale drag value.
    if (oldWidget.duration != widget.duration) {
      _draggingMs = null;
    }
  }

  int get _durationMs => widget.duration.inMilliseconds;

  int get _positionMs {
    final raw = _draggingMs ?? widget.position.inMilliseconds;
    if (_durationMs <= 0) return 0;
    return raw.clamp(0, _durationMs);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 520;
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 24, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    IconButton(
                      tooltip: widget.playing ? 'Pause' : 'Play',
                      iconSize: 34,
                      color: Colors.white,
                      onPressed: widget.onTogglePlayPause,
                      icon: Icon(
                        widget.playing ? SpotubeIcons.pause : SpotubeIcons.play,
                      ),
                    ),
                    const SizedBox(width: 4),
                    _TimeLabel(text: widget.position.toHumanReadableString()),
                    Expanded(
                      child: SliderTheme(
                        data: _sliderTheme(context),
                        child: Slider(
                          value: _positionMs.toDouble(),
                          max: _durationMs <= 0 ? 1 : _durationMs.toDouble(),
                          onChanged: _durationMs <= 0
                              ? null
                              : (value) {
                                  setState(
                                    () => _draggingMs = value.round(),
                                  );
                                },
                          onChangeEnd: _durationMs <= 0
                              ? null
                              : (value) {
                                  setState(() => _draggingMs = null);
                                  widget.onSeek(
                                    Duration(milliseconds: value.round()),
                                  );
                                },
                        ),
                      ),
                    ),
                    _TimeLabel(text: widget.duration.toHumanReadableString()),
                  ],
                ),
                Row(
                  children: <Widget>[
                    if (compact)
                      IconButton(
                        tooltip: widget.volume <= 0 ? 'Unmute' : 'Mute',
                        color: Colors.white,
                        onPressed: widget.onToggleMute,
                        icon: Icon(_volumeIcon(widget.volume)),
                      )
                    else
                      _VolumeControl(
                        volume: widget.volume,
                        onChanged: widget.onVolumeChanged,
                        onToggleMute: widget.onToggleMute,
                      ),
                    const Spacer(),
                    Tooltip(
                      message:
                          widget.videoAudio ? 'Audio: video' : 'Audio: music',
                      child: TextButton.icon(
                        onPressed: widget.canToggleSound
                            ? widget.onToggleSoundMode
                            : null,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white38,
                        ),
                        icon: Icon(
                          widget.videoAudio
                              ? Icons.videocam
                              : SpotubeIcons.music,
                          size: 18,
                        ),
                        label: Text(widget.videoAudio ? 'Video' : 'Music'),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _QualityButton(
                      quality: widget.quality,
                      currentHeight: widget.currentHeight,
                      options: widget.qualityOptions,
                      compact: compact,
                      onSelected: widget.onQualitySelected,
                      onMenuVisibilityChanged: widget.onMenuVisibilityChanged,
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  SliderThemeData _sliderTheme(BuildContext context) {
    return SliderTheme.of(context).copyWith(
      activeTrackColor: Colors.white,
      inactiveTrackColor: Colors.white24,
      thumbColor: Colors.white,
      overlayColor: Colors.white12,
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
    );
  }

  IconData _volumeIcon(double volume) {
    if (volume <= 0) return SpotubeIcons.volumeMute;
    if (volume <= 0.2) return SpotubeIcons.volumeLow;
    if (volume <= 0.6) return SpotubeIcons.volumeMedium;
    return SpotubeIcons.volumeHigh;
  }
}

class _VolumeControl extends StatelessWidget {
  final double volume;
  final ValueChanged<double> onChanged;
  final VoidCallback onToggleMute;

  const _VolumeControl({
    required this.volume,
    required this.onChanged,
    required this.onToggleMute,
  });

  @override
  Widget build(BuildContext context) {
    final icon = volume <= 0
        ? SpotubeIcons.volumeMute
        : volume <= 0.2
            ? SpotubeIcons.volumeLow
            : volume <= 0.6
                ? SpotubeIcons.volumeMedium
                : SpotubeIcons.volumeHigh;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          tooltip: volume <= 0 ? 'Unmute' : 'Mute',
          color: Colors.white,
          onPressed: onToggleMute,
          icon: Icon(icon, size: 20),
        ),
        SizedBox(
          width: 104,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: Colors.white,
              inactiveTrackColor: Colors.white24,
              thumbColor: Colors.white,
              overlayColor: Colors.white12,
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: volume.clamp(0, 1).toDouble(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class _TimeLabel extends StatelessWidget {
  final String text;

  const _TimeLabel({required this.text});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
      ),
    );
  }
}

class _QualityButton extends StatelessWidget {
  final int quality;
  final int? currentHeight;
  final List<int> options;
  final bool compact;
  final ValueChanged<int> onSelected;
  final ValueChanged<bool> onMenuVisibilityChanged;

  const _QualityButton({
    required this.quality,
    required this.currentHeight,
    required this.options,
    required this.compact,
    required this.onSelected,
    required this.onMenuVisibilityChanged,
  });

  String get _label {
    if (quality <= 0) {
      return currentHeight == null ? 'Auto' : 'Auto ${currentHeight}p';
    }
    return '${currentHeight ?? quality}p';
  }

  @override
  Widget build(BuildContext context) {
    final enabled = options.isNotEmpty;
    if (!enabled) {
      return Text(
        _label,
        style: const TextStyle(color: Colors.white54, fontSize: 12),
      );
    }

    return PopupMenuButton<int>(
      tooltip: 'Video quality',
      color: const Color(0xFF202020),
      onOpened: () => onMenuVisibilityChanged(true),
      onCanceled: () => onMenuVisibilityChanged(false),
      onSelected: (value) {
        onMenuVisibilityChanged(false);
        onSelected(value);
      },
      itemBuilder: (context) => <PopupMenuEntry<int>>[
        for (final value in <int>[0, ...options])
          PopupMenuItem<int>(
            value: value,
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 24,
                  child: value == quality
                      ? const Icon(Icons.check, size: 16, color: Colors.white)
                      : null,
                ),
                Text(
                  value == 0 ? 'Auto' : '${value}p',
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              SpotubeIcons.audioQuality,
              size: 18,
              color: Colors.white,
            ),
            if (!compact) ...<Widget>[
              const SizedBox(width: 6),
              Text(
                _label,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MatchChip extends StatelessWidget {
  final String label;

  const _MatchChip({required this.label});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 12),
        ),
      ),
    );
  }
}
