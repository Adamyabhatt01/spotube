import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:lrc/lrc.dart';
import 'package:spotube/models/lyrics.dart';
import 'package:spotube/models/metadata/metadata.dart';

import 'lyrics_provider.dart';

bool _hasText(String? raw) => raw != null && raw.trim().isNotEmpty;

/// Documents at or above this size parse off the calling isolate.
///
/// Lyric documents are usually a few KB (sub-millisecond to parse, cheaper
/// than spawning an isolate); unusually large ones go through [compute] so a
/// pathological document cannot jank the UI thread.
const _isolateParseThresholdBytes = 16384;

List<LyricSlice>? _parseSyncedEntry(String raw) => _parseSynced(raw);

/// Parses an LRCLib `syncedLyrics` document, off the calling isolate when it
/// is large enough for the parse to matter. Small documents parse inline.
Future<List<LyricSlice>?> parseLrcDocument(String raw) {
  if (raw.length < _isolateParseThresholdBytes) {
    return Future.value(_parseSynced(raw));
  }
  return compute(_parseSyncedEntry, raw);
}

List<LyricSlice>? _parseSynced(String raw) {
  try {
    final document = Lrc.parse(raw);
    final lines = _timeline(
      document.lyrics.map(LyricSlice.fromLrcLine),
      offsetMs: document.offset ?? 0,
    );
    return lines.isEmpty ? null : lines;
  } on FormatException {
    // The strict parser rejects the whole document for one bad line (and
    // for a single-line document outright). Salvage the lines it can read
    // instead of dropping to plain text; only a document with no readable
    // timestamp at all falls through to the plain answer.
    return _parseLenient(raw);
  }
}

/// The document's whole-timing correction tag, `[offset:±ms]`.
final _offsetTag = RegExp(
  r'\[offset:\s*([+-]?\d+)\s*\]',
  caseSensitive: false,
);

/// Normalizes a parsed timeline for the highlight: applies the `[offset:]`
/// correction and sorts by timestamp.
///
/// The offset is part of the LRC format and exists precisely to fix timing,
/// but the `lrc` package only exposes it as metadata (`Lrc.offset`) and never
/// applies it to the parsed lines, so without this a document that relies on
/// it plays shifted by exactly the tagged amount. Positive values move the
/// lyrics later (the line timestamps are early by that much). Slices are
/// clamped at zero so a large negative offset cannot produce negative times.
///
/// Sorting matters as much as the offset: the highlight binary-searches this
/// list, and `Lrc.parse` preserves document order, which an LRC file does not
/// have to keep chronological (translations, repeated choruses appended at
/// the end). A stable sort keeps duplicate timestamps in document order.
List<LyricSlice> _timeline(Iterable<LyricSlice> slices,
    {required int offsetMs}) {
  final shift = Duration(milliseconds: offsetMs);
  final normalized = <LyricSlice>[];
  for (final slice in slices) {
    final time = slice.time + shift;
    normalized.add(
      LyricSlice(
        time: time < Duration.zero ? Duration.zero : time,
        text: slice.text,
      ),
    );
  }
  normalized.sort((a, b) => a.time.compareTo(b.time));
  return normalized;
}

final _lenientLrcLine = RegExp(
  r'^\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\](.*)$',
  multiLine: true,
);

/// Line-by-line `[mm:ss.xx]text` salvage parse, used only when
/// [Lrc.parse] rejects the document. Unmatched lines (metadata tags,
/// malformed timestamps) are skipped; the `[offset:]` tag is honored and
/// the result is sorted like the strict path.
List<LyricSlice>? _parseLenient(String raw) {
  final slices = <LyricSlice>[];
  for (final match in _lenientLrcLine.allMatches(raw)) {
    final minutes = int.tryParse(match.group(1)!);
    final seconds = int.tryParse(match.group(2)!);
    if (minutes == null || seconds == null) continue;
    final fraction = match.group(3);
    final millis = fraction == null
        ? 0
        : int.parse(fraction.padRight(3, '0').substring(0, 3));
    slices.add(
      LyricSlice(
        time: Duration(
          minutes: minutes,
          seconds: seconds,
          milliseconds: millis,
        ),
        text: match.group(4)!.trim(),
      ),
    );
  }
  if (slices.isEmpty) return null;
  final offsetMs =
      int.tryParse(_offsetTag.firstMatch(raw)?.group(1) ?? '') ?? 0;
  return _timeline(slices, offsetMs: offsetMs);
}

/// Picks the best LRCLib entry among [entries] for one track.
///
/// `/api/get` is an exact-match lookup and LRCLib's own artist strings do not
/// agree with Spotify's ("Hardbone boy,SINASH" against "Hardbone boy, SINASH"),
/// so the fuzzy `/api/search` list is ranked here instead: timed lyrics beat
/// plain ones, an album-name agreement breaks ties, and an entry whose length
/// is nowhere near the track's is dropped.
Map<String, dynamic>? selectLrclibEntry(
  List<dynamic> entries, {
  required String albumName,
  required int durationMs,
}) {
  Map<String, dynamic>? best;
  var bestScore = 0;
  var bestDrift = double.infinity;
  // Best entry whose length is nowhere near the track's. Such entries are
  // almost always a different recording (a cover, a loop), so they never
  // beat a near entry — but dropping them outright left tracks whose only
  // synced entry carries wrong duration metadata with nothing at all. They
  // are the last resort, used only when no near entry exists.
  Map<String, dynamic>? bestFar;
  var bestFarScore = 0;
  var bestFarDrift = double.infinity;

  for (final entry in entries) {
    if (entry is! Map) continue;
    final candidate = Map<String, dynamic>.from(entry);

    var score = _hasText(candidate['syncedLyrics'] as String?)
        ? 8
        : _hasText(candidate['plainLyrics'] as String?)
            ? 4
            : 0;
    if (score == 0) continue;

    if (albumName.trim().isNotEmpty &&
        (candidate['albumName'] as String? ?? '')
            .trim()
            .toLowerCase()
            .contains(albumName.trim().toLowerCase())) {
      score += 2;
    }

    var far = false;
    var drift = double.infinity;
    final entrySeconds = candidate['duration'];
    if (durationMs > 0 && entrySeconds is num) {
      drift = (entrySeconds - durationMs / 1000).abs();
      if (drift <= 3) {
        score += 2;
      } else if (drift > 30) {
        far = true;
      } else if (drift <= 10) {
        score += 1;
      }
    }

    if (far) {
      if (score > bestFarScore ||
          (score == bestFarScore && drift < bestFarDrift)) {
        bestFar = candidate;
        bestFarScore = score;
        bestFarDrift = drift;
      }
      continue;
    }

    // Equal scores keep the entry closest to the track's length: several
    // uploads of one song can tie on album and timestamps while only one is
    // the same edit, and the closest duration is the best guess between them.
    if (score > bestScore || (score == bestScore && drift < bestDrift)) {
      best = candidate;
      bestScore = score;
      bestDrift = drift;
    }
  }

  return best ?? bestFar;
}

/// LRCLib lyrics source.
///
/// Lyrics credits: [lrclib.net](https://lrclib.net) and their contributors.
class LRCLibLyricsProvider implements LyricsProvider {
  LRCLibLyricsProvider(this.dio);

  final Dio dio;

  @override
  String get id => "LRCLib";

  Uri _endpoint(String path, Map<String, String> query) {
    return Uri(
      scheme: "https",
      host: "lrclib.net",
      path: "/$path",
      queryParameters: query,
    );
  }

  @override
  Future<SubtitleSimple> fetchLyrics(SpotubeFullTrackObject track) async {
    final userAgent = await lyricsUserAgent();

    // A miss is an answer, not a crash: lrclib 404s everything its exact
    // match does not recognise and 503s when it is loaded, and both are
    // reasons to try its search endpoint rather than to give up.
    final options = Options(
      headers: {"User-Agent": userAgent},
      responseType: ResponseType.json,
      // Bounded like Better Lyrics (8s) instead of inheriting the 30s global
      // receive timeout: a hung lyrics lookup must not outlast the song.
      receiveTimeout: const Duration(seconds: 10),
      validateStatus: (_) => true,
    );

    final firstArtist =
        track.artists.isNotEmpty ? track.artists.first.name : "";

    final getRes = await dio.getUri(
      _endpoint("api/get", {
        "artist_name": firstArtist,
        "track_name": track.name,
        // Sent only when known: an empty value is a literal filter, and an
        // unknown album name would then have to match "" upstream.
        if (track.album.name.trim().isNotEmpty) "album_name": track.album.name,
        if (track.durationMs > 0)
          "duration": (track.durationMs / 1000).toInt().toString(),
      }),
      options: options,
    );

    var entry = getRes.statusCode == 200 && getRes.data is Map
        ? Map<String, dynamic>.from(getRes.data as Map)
        : null;
    var uri = getRes.realUri;

    // Search on a plain miss (nothing usable upstream), on a plain-only
    // exact match, and on an exact match whose length is nowhere near the
    // track's: another release of the same song may carry timestamps the
    // exact entry lacks, and timestamps are the point of the synced view.
    // The duration check matters because `/api/get` can answer with a
    // synced entry for a different edit (live version, extended mix) and a
    // timeline made for another edit can never sync. A plain search result
    // never replaces a plain exact match — the exact entry is the more
    // trustworthy plain answer — but a synced one always does.
    final exactSynced =
        entry != null && _hasText(entry['syncedLyrics'] as String?);
    final exactHasText = entry != null &&
        (_hasText(entry['syncedLyrics'] as String?) ||
            _hasText(entry['plainLyrics'] as String?));
    final exactSeconds = entry?['duration'];
    final exactFar = track.durationMs > 0 &&
        exactSeconds is num &&
        (exactSeconds - track.durationMs / 1000).abs() > 10;
    if (entry == null || !exactHasText || !exactSynced || exactFar) {
      final searchRes = await dio.getUri(
        _endpoint("api/search", {
          "artist_name": firstArtist,
          "track_name": track.name,
        }),
        options: options,
      );

      final data = searchRes.data;
      final found = data is List
          ? selectLrclibEntry(
              data,
              albumName: track.album.name,
              durationMs: track.durationMs,
            )
          : null;
      if (found != null &&
          (entry == null ||
              !exactHasText ||
              _hasText(found['syncedLyrics'] as String?))) {
        entry = found;
        uri = searchRes.realUri;
      }
    }

    if (entry == null) {
      return _empty(track, uri);
    }

    final synced =
        await parseLrcDocument(entry['syncedLyrics'] as String? ?? "");
    if (synced != null) {
      return SubtitleSimple(
        lyrics: synced,
        name: track.name,
        uri: uri,
        rating: 100,
        provider: id,
      );
    }

    final plain = (entry['plainLyrics'] as String? ?? "")
        .split("\n")
        .map((line) => LyricSlice(text: line, time: Duration.zero))
        .toList();

    return SubtitleSimple(
      lyrics: plain,
      name: track.name,
      uri: uri,
      rating: 0,
      provider: id,
    );
  }

  SubtitleSimple _empty(SpotubeFullTrackObject track, Uri uri) {
    return SubtitleSimple(
      lyrics: [],
      name: track.name,
      uri: uri,
      rating: 0,
      provider: id,
    );
  }
}
