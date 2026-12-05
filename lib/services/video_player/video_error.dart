/// Honest error classification. Decoder chatter/transport underruns are not
/// fatal session failure. Token evidence wins, then real open-failure text.
enum VideoErrorKind {
  pictureOpen,
  transport,
  unsupported,
  unknown,
}

VideoErrorKind classifyVideoError(
  Object error, {
  String? currentVideoToken,
  String? currentAudioToken,
  String? mountedVideoToken,
  String? mountedAudioToken,
}) {
  final text = error.toString();

  // Token evidence first: a non-current `/media/<token>` is transport.
  final mediaToken =
      RegExp(r'/media/([A-Za-z0-9_-]+)').firstMatch(text)?.group(1);
  if (mediaToken != null) {
    final current = mediaToken == currentVideoToken ||
        mediaToken == currentAudioToken ||
        mediaToken == mountedVideoToken ||
        mediaToken == mountedAudioToken;
    if (!current) return VideoErrorKind.transport;
  }

  // Current token + open failure => pictureOpen; current token + transport => transport.
  final isCurrentToken =
      currentVideoToken != null && text.contains(currentVideoToken) ||
          currentAudioToken != null && text.contains(currentAudioToken);
  final openFailure = RegExp(
    r'Failed to open|Cannot open|No such file|Invalid data|Not supported|unsupported',
    caseSensitive: false,
  ).hasMatch(text);

  if (openFailure && (isCurrentToken || mediaToken == null)) {
    return VideoErrorKind.pictureOpen;
  }
  if (openFailure) return VideoErrorKind.pictureOpen;

  if (RegExp(
    r'audio-add|audio track|aid|ao=|audio-add failed',
    caseSensitive: false,
  ).hasMatch(text)) {
    return VideoErrorKind.transport;
  }

  if (RegExp(
    r'No backend returned a playable video|no video row|unsupported',
    caseSensitive: false,
  ).hasMatch(text)) {
    return VideoErrorKind.unsupported;
  }

  // Decoder chatter / underrun / ffmpeg noise: log only, not fatal.
  if (RegExp(
    r'\[ffmpeg\]|decoder|underrun|invalid packet|moov atom|stream error',
    caseSensitive: false,
  ).hasMatch(text)) {
    return VideoErrorKind.transport;
  }

  return VideoErrorKind.unknown;
}

/// Is mpv `aid` pointing at a real selected track? `aid=no`/`0`/`false`/empty no.
bool isSelectedAudioTrack(String? aid) {
  if (aid == null || aid.isEmpty) return false;
  final lower = aid.toLowerCase().trim();
  return lower != 'no' && lower != '0' && lower != 'false';
}

/// Audio-only failure must not fail the picture session; return sound to music.
bool isAudioOnlyFailure(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('audio-add') ||
      text.contains('audio track') ||
      text.contains('aid=') ||
      text.contains('ao=');
}
