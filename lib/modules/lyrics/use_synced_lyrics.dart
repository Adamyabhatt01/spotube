import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotube/models/lyrics.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';

/// The playback position the lyric timeline is evaluated at.
///
/// A positive [offsetMs] means the lyrics are late relative to the audio, so
/// the timeline is sampled *behind* the playback clock (the line at `t` stays
/// highlighted until the audio reaches `t + offset`). Every consumer of the
/// offset must use this function instead of doing its own arithmetic: the
/// sign was once inverted in the UI, which made the "delay" control advance
/// the lyrics instead of delaying them.
Duration lyricClock(Duration position, int offsetMs) =>
    position - Duration(milliseconds: offsetMs);

/// Returns the index of the active lyric line at the current playback
/// position, i.e. the most recent line whose timestamp is at or before
/// `position - offset`, or -1 before the first line starts.
///
/// The previous implementation only advanced when the playback second landed
/// exactly on a lyric's integer-second key (`lyricsMap.containsKey(...)`),
/// which made the highlight lag or freeze between lines and after seeks.
/// Comparing against the sorted lyric list directly keeps the highlight in
/// lockstep with the music.
int useSyncedLyrics(
  WidgetRef ref,
  List<LyricSlice> lyrics,
  int offsetMs,
) {
  final activeIndex = useState(-1);

  void evaluate(Duration position) {
    final next = _activeLineIndex(lyrics, lyricClock(position, offsetMs));
    if (next != activeIndex.value) {
      activeIndex.value = next;
    }
  }

  // Raw position events, on purpose: throttling them would delay the
  // highlight. Only a line change is allowed to rebuild the page, which is why
  // the index is resolved here instead of in a position ValueNotifier that the
  // whole lyric list would watch.
  useEffect(() {
    final player = ref.read(audioPlayerPortProvider);
    evaluate(player.position);
    return player.positionStream.listen(evaluate).cancel;
  }, [lyrics, offsetMs]);

  return activeIndex.value;
}

/// Binary search for the most recent line with time <= [position].
/// Lyrics are sorted by timestamp; this avoids a linear scan per event.
int _activeLineIndex(List<LyricSlice> lyrics, Duration position) {
  var lo = 0;
  var hi = lyrics.length - 1;
  var result = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (lyrics[mid].time <= position) {
      result = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return result;
}
