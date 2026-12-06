import 'dart:async';

import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';

enum VideoMatchKind {
  officialMusicVideo,
  musicVideo,
  realFootage,
  officialAudioOrStill,
  wrong,
  unknown;

  bool get acceptable =>
      this != VideoMatchKind.wrong && this != VideoMatchKind.unknown;
}

class VideoCandidate {
  final String videoId;
  final String title;
  final String author;
  final Duration? duration;
  final VideoMatchKind matchKind;
  final int score;
  final String engine;
  final bool artistInTitle;
  final bool artistInChannel;

  const VideoCandidate({
    required this.videoId,
    required this.title,
    required this.author,
    required this.duration,
    required this.matchKind,
    required this.score,
    required this.engine,
    this.artistInTitle = false,
    this.artistInChannel = false,
  });
}

class VideoSourceCache {
  final int capacity;
  final Map<String, List<VideoCandidate>> _entries =
      <String, List<VideoCandidate>>{};
  final List<String> _order = <String>[];

  VideoSourceCache({this.capacity = 64});

  String fingerprint(SpotubeTrackObject track) {
    final artists = track.artists.map((a) => a.name).join(',').toLowerCase();
    return '${track.id}|${track.name.toLowerCase()}|$artists|${_trackDuration(track)}';
  }

  List<VideoCandidate>? get(SpotubeTrackObject track) {
    final key = fingerprint(track);
    final hit = _entries[key];
    if (hit == null) return null;
    _order.remove(key);
    _order.add(key);
    return hit;
  }

  void put(SpotubeTrackObject track, List<VideoCandidate> candidates) {
    // Empty results are never cached.
    if (candidates.isEmpty) return;
    final key = fingerprint(track);
    _entries[key] = candidates;
    _order.remove(key);
    _order.add(key);
    while (_order.length > capacity) {
      _entries.remove(_order.removeAt(0));
    }
  }
}

/// Same-song ranking. Never mount a provably different song.
/// `officialMusicVideo` > `musicVideo` > `realFootage` > `officialAudioOrStill`;
/// `wrong`/`unknown` rejected. Evidence = real search hit + verified metadata.
/// Source audio id is only a hint. Ambiguous → no video.
class VideoSourceResolver {
  final VideoSourceCache cache;

  /// Wall-clock ceiling for a single `searchVideos` call. One hung engine call
  /// used to eat the whole lookup budget; a call that misses this is abandoned
  /// and whatever was already collected is returned.
  final Duration queryBudget;

  /// Wall-clock ceiling for the whole ranked search (all queries, all engines).
  /// Partial results are returned instead of throwing.
  final Duration searchBudget;

  /// How many search queries are issued per engine. The first query already
  /// names the song and artist, so extra queries are pure cost; a second one
  /// exists for recall.
  final int maxQueries;

  VideoSourceResolver({
    VideoSourceCache? cache,
    this.queryBudget = const Duration(seconds: 8),
    this.searchBudget = const Duration(seconds: 12),
    this.maxQueries = 2,
  }) : cache = cache ?? VideoSourceCache();

  List<String> queriesFor(SpotubeTrackObject track) {
    final filteredName = _filterQueryText(track.name);
    final name = filteredName.isEmpty ? track.name.trim() : filteredName;
    final artist = track.artists.isNotEmpty
        ? _filterQueryText(track.artists.first.name)
        : '';
    final queries = <String>[
      // "name artist" is what YouTube ranks best; bare `name` drags in
      // unrelated songs sharing the title, so it is only used when no artist
      // is known.
      if (artist.isNotEmpty) '$name $artist',
      if (artist.isNotEmpty) '$name $artist official video',
      if (artist.isEmpty) name,
      if (artist.isEmpty) '$name official video',
    ];
    return queries
        .where((query) => query.trim().isNotEmpty)
        .toSet()
        .toList()
        .take(maxQueries)
        .toList();
  }

  Future<List<VideoCandidate>> resolve(
    SpotubeTrackObject track,
    List<YouTubeEngine> engines, {
    bool useCache = true,
    String? sourceVideoId,
  }) async {
    if (useCache) {
      final hit = cache.get(track);
      if (hit != null) return hit;
    }

    final artistNames =
        track.artists.map((a) => a.name.toLowerCase()).toList(growable: false);
    final hits = <VideoCandidate>[];
    final stopwatch = Stopwatch()..start();
    final queries = queriesFor(track);

    // Label on the outer loop so a satisfied search stops issuing more calls.
    search:
    for (final engine in engines) {
      if (stopwatch.elapsed >= searchBudget) break search;
      // Queries of one engine are independent searches: run them together so
      // a slow query doesn't add to the next one's latency. Ranking happens
      // after the batch, so result order is unchanged.
      final engineHits = <VideoCandidate>[];
      final batch = <Future<void>>[];
      for (final query in queries) {
        batch.add(() async {
          final callWatch = Stopwatch()..start();
          final queryName = engine.runtimeType.toString();
          try {
            // A hung engine call must not eat the whole lookup budget.
            final results = await (engine is VideoFootageSearch
                    ? (engine as VideoFootageSearch).searchVideoFootage(query)
                    : engine.searchVideos(query))
                .timeout(queryBudget);
            for (final result in results) {
              final candidate = classify(
                track: track,
                result: result,
                engine: queryName,
                artistNames: artistNames,
              );
              if (candidate.matchKind.acceptable) engineHits.add(candidate);
            }
            AppLogger.logEvent(
              '[video] search "$query" engine=$queryName '
              'hits=${results.length} kept=${hits.length + engineHits.length} '
              'ms=${callWatch.elapsedMilliseconds}',
            );
          } on TimeoutException {
            AppLogger.logEvent(
              '[video] search "$query" engine=$queryName timed out '
              'ms=${callWatch.elapsedMilliseconds}',
            );
          } catch (error, stack) {
            // provider failures isolated; never poison others
            AppLogger.reportError(error, stack);
          }
        }());
      }
      await Future.wait(batch);
      hits.addAll(engineHits);
      // A solid hit means the extra queries/engines cannot improve it; don't
      // pay for more network calls.
      if (_hasStrongMatch(hits)) break search;
    }

    // A source audio id is a hint, not authoritative; keep it if not already present.
    if (sourceVideoId != null && sourceVideoId.isNotEmpty) {
      final already = hits.any((c) => c.videoId == sourceVideoId);
      if (!already) {
        hits.add(VideoCandidate(
          videoId: sourceVideoId,
          title: track.name,
          author: track.artists.isNotEmpty ? track.artists.first.name : '',
          duration: _trackDuration(track),
          matchKind: VideoMatchKind.officialAudioOrStill,
          score: 1,
          engine: 'source-hint',
        ));
      }
    }

    // Tier first: a duration bonus must never promote a lyric/art upload over
    // an official music video. Score only orders candidates within a tier.
    hits.sort((a, b) {
      final tier = a.matchKind.index.compareTo(b.matchKind.index);
      if (tier != 0) return tier;
      return b.score.compareTo(a.score);
    });
    final deduped = <VideoCandidate>[];
    final seen = <String>{};
    for (final c in hits) {
      if (seen.add(c.videoId)) deduped.add(c);
    }

    if (useCache) cache.put(track, deduped);
    return deduped;
  }

  VideoCandidate classify({
    required SpotubeTrackObject track,
    required YouTubeSearchResult result,
    required String engine,
    required List<String> artistNames,
  }) {
    final title = _foldText(result.title);
    final author = _foldText(result.author);
    final trackCoreTitle = _coreTrackTitle(track.name);

    final compactTitle = _compactText(result.title);
    final compactAuthor = _compactText(result.author);
    final foldedArtists = artistNames
        .map(_compactText)
        .where((artist) => artist.isNotEmpty)
        .toList(growable: false);

    final artistInTitle =
        foldedArtists.any((artist) => compactTitle.contains(artist));
    final artistInChannel =
        foldedArtists.any((artist) => compactAuthor.contains(artist));
    final channelIsArtist =
        foldedArtists.any((artist) => compactAuthor == artist);

    final notTheRecording = _notTheRecording(
      candidateTitle: result.title,
      candidateAuthor: result.author,
      trackTitle: track.name,
      artistNames: artistNames,
      candidateDuration: result.duration,
      trackDuration: _trackDuration(track),
    );
    // An edition word is only an edition marker when it sits outside the
    // matched song title: "Cover Me (Official Video)" is the real song, while
    // "Song (Instrumental Version)" is a different recording.
    final editionVariant = _editionVariant(result.title, track.name);

    VideoMatchKind kind;
    int score;
    if (notTheRecording || editionVariant) {
      kind = VideoMatchKind.wrong;
      score = -1000;
    } else if (!_titleContainsTrack(result.title, trackCoreTitle)) {
      kind = VideoMatchKind.unknown;
      score = -100;
    } else if (_officialMarker(title) || _vevo(author)) {
      // An explicit "official music video" marker or a VEVO channel is the
      // strongest evidence search metadata can carry.
      kind = VideoMatchKind.officialMusicVideo;
      score = 100;
    } else if (_autoGeneratedUpload(result.description) ||
        _topicChannel(author)) {
      // Art tracks are the album audio with one static image, even when the
      // channel belongs to the artist. Never rank them as footage.
      kind = VideoMatchKind.officialAudioOrStill;
      score = 20;
    } else if (_officialAudio(title) || _stillCover(title)) {
      kind = VideoMatchKind.officialAudioOrStill;
      score = 20;
    } else if (_realFootage(title)) {
      // Lyric/visualizer uploads are footage, but they are not the MV. This
      // check must run before the artist-channel promotion below: an artist
      // lyric video is still only a lyric video.
      kind = VideoMatchKind.realFootage;
      score = 50;
    } else if (channelIsArtist) {
      // An artist-channel upload is good evidence of officialness, but weaker
      // than an explicit marker. Scoring it lower keeps the real MV first
      // when both share the same channel.
      kind = VideoMatchKind.officialMusicVideo;
      score = 90;
    } else if (title.contains('music video') ||
        title.contains('mv') ||
        title.contains('official video')) {
      kind = VideoMatchKind.musicVideo;
      score = 70;
    } else {
      kind = VideoMatchKind.musicVideo;
      score = 40;
    }

    if (artistInTitle || artistInChannel) score += 5;

    // Duration closeness (same song). Big drift → wrong/unknown.
    final duration = result.duration;
    if (duration != null && _trackDuration(track) != Duration.zero) {
      final delta = (duration - _trackDuration(track)).abs();
      if (delta > const Duration(seconds: 45)) {
        kind = VideoMatchKind.wrong;
        score = -500;
      } else {
        score += 5 - (delta.inSeconds ~/ 10).clamp(0, 5);
      }
    }

    return VideoCandidate(
      videoId: result.id,
      title: result.title,
      author: result.author,
      duration: result.duration,
      matchKind: kind,
      score: score,
      engine: engine,
      artistInTitle: artistInTitle,
      artistInChannel: artistInChannel,
    );
  }
}

final _matchWordPattern = RegExp(r'[\p{L}\p{N}]+', unicode: true);
final _yearPattern = RegExp(r'^\d{4}$');

/// Search engines treat trademark symbols as tokens: `Slay™` narrows a search
/// to nothing useful. Keep the rest of the punctuation because masked titles
/// such as `F**k` rely on it.
String _filterQueryText(String value) => value
    .replaceAll(RegExp(r'[™®©℗℠]'), ' ')
    .replaceAll(RegExp(r'[\uFE00-\uFE0F\u200B-\u200D\uFEFF]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _foldText(String value) => _filterQueryText(value.toLowerCase())
    .replaceAll(RegExp(r'[\u2018\u2019\u201B\u2032]'), "'")
    .replaceAll(RegExp(r'[\u201C\u201D\u2033]'), '"')
    .replaceAll(RegExp(r'[\u2010-\u2015\u2212]'), '-');

List<String> _tokens(String value) => _matchWordPattern
    .allMatches(_foldText(value))
    .map((match) => match.group(0)!)
    .toList(growable: false);

String _compactText(String value) => _tokens(value).map(_normToken).join();

/// Collapse repeated letters so spelling variants match: `amaanat`→`amanat`,
/// `nadaaniyan`→`nadaniyan`. Conservative — no edit-distance on short words,
/// so `baby` is never confused with `babe`. Used for title/artist matching.
String _normToken(String value) =>
    value.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m.group(1)!);

/// The title words that identify the recording. Format/version suffixes and
/// "from the film" credit parentheticals are not part of the song title, but
/// identity parentheticals such as "(Backstreet's Back)" are kept.
String _coreTrackTitle(String value) {
  var text = _foldText(value);
  text = text.split(RegExp(r'\b(?:ft|feat|featuring)\b\.?')).first;
  text = text.replaceAll(
    RegExp(r'[\[\(]\s*(?:from|music from)\b.*?[\]\)]', caseSensitive: false),
    ' ',
  );
  text = text.replaceAll(
    RegExp(
      r'\s*-\s*(?:radio edit|single version|album version|remaster(?:ed)?(?:\s+\d{4})?|explicit|clean|bonus track)\b.*$',
      caseSensitive: false,
    ),
    ' ',
  );
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _titleContainsTrack(String haystack, String needle) {
  final compactHaystack = _compactText(haystack);
  final compactNeedle = _compactText(needle);
  if (compactNeedle.isEmpty) return true;
  if (compactHaystack.isEmpty) return false;
  return compactHaystack.contains(compactNeedle) ||
      compactNeedle.contains(compactHaystack);
}

List<String> _creditWords(String value) {
  var text = _foldText(value);
  // A featured-artist credit ("X ft. Y", "X featuring Y") is not a different
  // song. The credit can be stripped together with anything after it.
  text = text.split(RegExp(r'\b(?:ft|feat|featuring)\b\.?')).first;
  text = text
      .replaceAll(RegExp(r'[\[\(].*?[\]\)]'), ' ')
      .replaceAll(
        RegExp(
          r'official music video|music video|official video|official audio|lyric video|visualiser|visualizer|official',
          caseSensitive: false,
        ),
        ' ',
      )
      // Uploader handles / extra-credit accounts are not a different song.
      .replaceAll(RegExp(r'@[A-Za-z0-9_.-]+'), ' ')
      // Hashtags are not part of the song title.
      .replaceAll(RegExp(r'#[\w-]+'), ' ');
  return _tokens(text);
}

bool _notTheRecording({
  required String candidateTitle,
  required String candidateAuthor,
  required String trackTitle,
  required List<String> artistNames,
  required Duration? candidateDuration,
  required Duration trackDuration,
}) {
  final candidateWords = _creditWords(candidateTitle);
  if (candidateWords.isEmpty) return false;

  final normalizedCandidate =
      candidateWords.map(_normToken).toList(growable: false);
  final normalizedTrack = _tokens(_coreTrackTitle(trackTitle))
      .map(_normToken)
      .toList(growable: false);

  // Token multiset, not substring replacement: `Slay™` has to remove `Slay`,
  // and a word repeated in the candidate must not consume the whole track
  // title (e.g. `Baby-Baby-Baby` is not `Baby`).
  final removable = <String, int>{};
  void addWords(Iterable<String> words) {
    for (final word in words) {
      final key = _normToken(word);
      removable[key] = (removable[key] ?? 0) + 1;
    }
  }

  addWords(_tokens(trackTitle));
  for (final artist in artistNames) {
    addWords(_tokens(artist));
  }
  addWords(_tokens(candidateAuthor));

  final spanStart = _indexOfSpan(normalizedCandidate, normalizedTrack);
  if (spanStart < 0) {
    // The title does not contain the recording name as one contiguous span:
    // stay conservative and reject any unexplained word.
    return _residualWords(normalizedCandidate, removable).isNotEmpty;
  }

  final spanEnd = spanStart + normalizedTrack.length;
  final before = _residualWords(
    normalizedCandidate.sublist(0, spanStart),
    removable,
  );
  // Text before the song title changes which song this is: "Meri Pyaari
  // Amanat" is not "Pyari Amaanat".
  if (before.isNotEmpty) return true;

  final after = _residualWords(
    normalizedCandidate.sublist(spanEnd),
    removable,
  );
  if (after.isEmpty) return false;

  // A repeated track word ("Baby-Baby-Baby") is a different song, not a
  // trailing credit.
  if (after.any(normalizedTrack.contains)) return true;

  // Trailing cast/film/label credits are not a different recording, but only
  // when the artist and the runtime still prove identity. Otherwise the
  // residual is treated as a different song.
  final compactTitle = _compactText(candidateTitle);
  final compactAuthor = _compactText(candidateAuthor);
  final artistEvidence = artistNames
      .map(_compactText)
      .where((artist) => artist.isNotEmpty)
      .any((artist) =>
          compactTitle.contains(artist) || compactAuthor.contains(artist));
  if (!artistEvidence) return true;

  if (candidateDuration != null && trackDuration != Duration.zero) {
    final delta = (candidateDuration - trackDuration).abs();
    if (delta > const Duration(seconds: 45)) return true;
  }
  return false;
}

/// Index of [needle] as a contiguous token span in [haystack], or `-1`.
int _indexOfSpan(List<String> haystack, List<String> needle) {
  if (needle.isEmpty) return -1;
  for (var start = 0; start + needle.length <= haystack.length; start++) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset++) {
      if (haystack[start + offset] != needle[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return start;
  }
  return -1;
}

/// Consume [words] against the [removable] multiset and return the leftovers.
/// Consuming is order-sensitive on purpose: a word can only excuse one
/// occurrence, so a repeated title word is not silently swallowed.
List<String> _residualWords(
  List<String> words,
  Map<String, int> removable,
) {
  // Common noise words, incl. credit noise that survives `_creditWords`.
  const noise = <String>{
    'hd',
    'hq',
    '4k',
    '1080p',
    '720p',
    'video',
    'mv',
    'audio',
    'song',
    'full',
    'official',
    'music',
    'lyrics',
    'lyric',
    'the',
    'and',
    'feat',
    'ft',
    'featuring',
    'remaster',
    'remastered',
    'visualizer',
    'visualiser',
    'topic',
    'prod',
    'by',
    'radio',
    'edit',
    'version',
    'single',
    'album',
    'explicit',
    'clean',
  };

  final residual = <String>[];
  for (final word in words) {
    final count = removable[word] ?? 0;
    if (count > 0) {
      removable[word] = count - 1;
    } else if (!noise.contains(word) && !_yearPattern.hasMatch(word)) {
      residual.add(word);
    }
  }
  return residual;
}

/// A candidate we already have proof of; no need to ask anything else.
/// Only **official** music videos short-circuit: a `musicVideo` (e.g. an
/// instrumental/lyric/unofficial upload that still says "music video") must
/// not stop the chain before the native `yt-extract` engine can add recall,
/// because an `officialMusicVideo` may rank higher. Final order is tier, then
/// score.
bool _hasStrongMatch(List<VideoCandidate> hits) => hits.any((c) =>
    c.matchKind == VideoMatchKind.officialMusicVideo &&
    (c.artistInTitle || c.artistInChannel));

/// Words that mark a *different recording* of the song (instrumental, live,
/// cover, remix, ...). Only their occurrence outside the matched song title
/// counts: a track actually named "Cover Me" keeps its own official video.
const _editionWords = <String>{
  'instrumental',
  'acoustic',
  'live',
  'unplugged',
  'karaoke',
  'cover',
  'remix',
  'remixed',
  'unofficial',
  'female',
  'vocals',
  'slowed',
  'reverb',
  'nightcore',
  'bootleg',
  'mashup',
  'demo',
  'teaser',
  'snippet',
  'preview',
  'reaction',
  'reacts',
  'loop',
  'extended',
  '8d',
};

bool _editionVariant(String candidateTitle, String trackTitle) {
  final words = _tokens(candidateTitle).map(_normToken).toList(growable: false);
  if (words.isEmpty) return false;

  final trackWords = _tokens(_coreTrackTitle(trackTitle))
      .map(_normToken)
      .toList(growable: false);
  final spanStart = _indexOfSpan(words, trackWords);
  final outside = spanStart < 0
      ? words
      : <String>[
          ...words.sublist(0, spanStart),
          ...words.sublist(spanStart + trackWords.length),
        ];
  if (outside.any(_editionWords.contains)) return true;

  // Multi-word markers that a token set cannot express.
  final outsideText = outside.join(' ');
  return RegExp(
    r'sped\s?up|bass\s?boosted|1\s?hour|hour\s?loop|night\s?core',
  ).hasMatch(outsideText);
}

/// Auto-generated art tracks carry this credit even when the channel is the
/// artist's own. NewPipe exposes it in the search row's short description.
bool _autoGeneratedUpload(String? description) =>
    description != null &&
    description.toLowerCase().contains('provided to youtube by');

bool _officialMarker(String title) => RegExp(
      r'official music video|official video|official mv',
      caseSensitive: false,
    ).hasMatch(title);

bool _vevo(String author) => author.toLowerCase().contains('vevo');

bool _officialAudio(String title) => title.contains('official audio');

bool _stillCover(String title) => RegExp(
      r'still|cover art|album art|official audio',
      caseSensitive: false,
    ).hasMatch(title);

/// An auto-generated `"<Artist> - Topic"` channel. Those uploads are the
/// album audio with one static image, so they are never footage.
bool _topicChannel(String author) => RegExp(
      r'-\s*topic\s*$',
      caseSensitive: false,
    ).hasMatch(author.trim());

bool _realFootage(String title) => RegExp(
      r'lyric|lyrics|visuali[sz]er|visualiser|lyric video|official audio|still',
      caseSensitive: false,
    ).hasMatch(title);

Duration _trackDuration(SpotubeTrackObject track) =>
    Duration(milliseconds: track.durationMs);
