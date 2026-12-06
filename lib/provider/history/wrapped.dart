import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/provider/database/database.dart';

/// A half-open `[start, end)` window in UTC. Null `end` = open-ended.
class WrappedWindow {
  final DateTime start;
  final DateTime? end;
  final String label;

  const WrappedWindow({
    required this.start,
    required this.end,
    required this.label,
  });

  /// Calendar year `[Jan1, Jan1+1)`, local-time boundary (Drift normalizes to
  /// UTC for comparison against stored UTC timestamps).
  factory WrappedWindow.calendarYear(int year) {
    return WrappedWindow(
      start: DateTime(year),
      end: DateTime(year + 1),
      label: '$year',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WrappedWindow &&
      other.start == start &&
      other.end == end &&
      other.label == label;

  @override
  int get hashCode => Object.hash(start, end, label);
}

class WrappedSummary {
  final int totalEvents;
  final int countedStreams; // current app policy
  final int spotify30Streams;
  final int distinctTracks;
  final int distinctArtists;
  final int distinctAlbums;
  final int totalListenedMs; // measured; legacy rows contribute 0 here
  final int totalListenedMsEstimated; // + legacy/unmeasured as track length
  final int skippedEarly;
  final int completed;
  final int activeDays;
  final int longestSessionMs;
  final int? firstListenMs; // epoch ms UTC
  final int? lastListenMs;

  const WrappedSummary({
    required this.totalEvents,
    required this.countedStreams,
    required this.spotify30Streams,
    required this.distinctTracks,
    required this.distinctArtists,
    required this.distinctAlbums,
    required this.totalListenedMs,
    required this.totalListenedMsEstimated,
    required this.skippedEarly,
    required this.completed,
    required this.activeDays,
    required this.longestSessionMs,
    required this.firstListenMs,
    required this.lastListenMs,
  });
}

typedef WrappedTopTrack = ({
  String? trackId,
  String? trackName,
  String? artistNames,
  String? imageUrl,
  int plays,
  int listenedMs,
});

typedef WrappedTopArtist = ({
  String artistId,
  String? artistName,
  int plays,
  int listenedMs,
});

typedef WrappedTopAlbum = ({
  String? albumId,
  String? albumName,
  String? imageUrl,
  int plays,
  int listenedMs,
});

typedef WrappedClockBucket = ({int hour, int plays, int listenedMs});

/// One bookend of the year: the first or last track listen in the window.
typedef WrappedMoment = ({
  String? trackName,
  String? artistNames,
  String? imageUrl,
  int atMs,
});

/// The app session with the most measured listening in the window.
typedef WrappedLongestSession = ({
  int listenedMs,
  int plays,
  int startedAtMs,
});

/// One active day in the window, local date.
typedef WrappedDay = ({String date, int plays, int listenedMs});

const _kindTrack = "kind = 'track'";

String _windowSql(WrappedWindow w) {
  final start = w.start.toUtc().millisecondsSinceEpoch ~/ 1000;
  if (w.end == null) {
    return 'created_at >= $start';
  }
  final end = w.end!.toUtc().millisecondsSinceEpoch ~/ 1000;
  return 'created_at >= $start AND created_at < $end';
}

final wrappedSummaryProvider =
    FutureProvider.family<WrappedSummary, WrappedWindow>((ref, window) async {
  final db = ref.watch(databaseProvider);
  final w = _windowSql(window);

  // distinct artists via json_each over JSON array artist_ids
  final rows = await db.customSelect(
      r'''
    SELECT
      COUNT(*) AS total_events,
      COALESCE(SUM(CASE WHEN counted_stream = 1 THEN 1 ELSE 0 END), 0) AS counted_streams,
      COALESCE(SUM(CASE WHEN spotify30_stream = 1 THEN 1 ELSE 0 END), 0) AS spotify30_streams,
      COUNT(DISTINCT track_id) AS distinct_tracks,
      COUNT(DISTINCT album_id) AS distinct_albums,
      COALESCE(SUM(COALESCE(listened_ms, 0)), 0) AS total_listened_ms,
      COALESCE(SUM(COALESCE(listened_ms, track_duration_ms, 0)), 0) AS total_listened_ms_estimated,
      COALESCE(SUM(CASE WHEN completion = 'skippedEarly' THEN 1 ELSE 0 END), 0) AS skipped_early,
      COALESCE(SUM(CASE WHEN completion = 'completed' THEN 1 ELSE 0 END), 0) AS completed,
      MIN(created_at) AS first_listen,
      MAX(created_at) AS last_listen
    FROM listen_event_table
    WHERE ''' +
          _kindTrack +
          ' AND ' +
          w,
      readsFrom: {db.listenEventTable}).get();

  final r = rows.isEmpty ? const <String, dynamic>{} : rows.first.data;

  // distinct artists (separate scan; json_each can't combine with other aggregates safely)
  final artistRows = await db.customSelect(
    'SELECT COUNT(DISTINCT artist_id.value) AS n '
            'FROM listen_event_table, json_each(listen_event_table.artist_ids) AS artist_id '
            'WHERE ' +
        _kindTrack +
        ' AND ' +
        w +
        " AND listen_event_table.artist_ids IS NOT NULL AND artist_id.value <> ''",
    readsFrom: {db.listenEventTable},
  ).get();
  final distinctArtists =
      artistRows.isEmpty ? 0 : (artistRows.first.data['n'] as int? ?? 0);

  // active days + longest session by measured listening
  final dayRows = await db.customSelect(
    'SELECT COUNT(DISTINCT COALESCE(local_date, strftime(\'%Y-%m-%d\', created_at, \'unixepoch\'))) AS days FROM listen_event_table WHERE $_kindTrack AND $w',
    readsFrom: {db.listenEventTable},
  ).get();
  final activeDays =
      dayRows.isEmpty ? 0 : (dayRows.first.data['days'] as int? ?? 0);

  // Longest app session by measured listening time. `session_id` is only
  // present on rows recorded by the live tracker, so legacy rows never
  // fabricate a session.
  final sessionRows = await db.customSelect(
    'SELECT MAX(session_total) AS longest FROM ('
    'SELECT SUM(COALESCE(listened_ms, 0)) AS session_total '
    'FROM listen_event_table WHERE $_kindTrack AND $w AND session_id IS NOT NULL '
    'GROUP BY session_id)',
    readsFrom: {db.listenEventTable},
  ).get();
  final longestSessionMs = sessionRows.isEmpty
      ? 0
      : ((sessionRows.first.data['longest'] as num?) ?? 0).toInt();

  int ms(Object? v) => v is num ? v.toInt() : 0;

  return WrappedSummary(
    totalEvents: ms(r['total_events']),
    countedStreams: ms(r['counted_streams']),
    spotify30Streams: ms(r['spotify30_streams']),
    distinctTracks: ms(r['distinct_tracks']),
    distinctArtists: distinctArtists,
    distinctAlbums: ms(r['distinct_albums']),
    totalListenedMs: ms(r['total_listened_ms']),
    totalListenedMsEstimated: ms(r['total_listened_ms_estimated']),
    skippedEarly: ms(r['skipped_early']),
    completed: ms(r['completed']),
    activeDays: activeDays,
    longestSessionMs: longestSessionMs,
    firstListenMs: r['first_listen'] is num
        ? (r['first_listen'] as num).toInt() * 1000
        : null,
    lastListenMs: r['last_listen'] is num
        ? (r['last_listen'] as num).toInt() * 1000
        : null,
  );
});

final wrappedTopTracksProvider =
    FutureProvider.family<List<WrappedTopTrack>, WrappedWindow>(
        (ref, window) async {
  final db = ref.watch(databaseProvider);
  final w = _windowSql(window);
  final rows = await db.customSelect(
    'SELECT track_id, track_name, artist_names, '
    "MAX(json_extract(snapshot_json, '\$.album.images[0].url')) AS image_url, "
    'COUNT(*) AS plays, COALESCE(SUM(COALESCE(listened_ms, track_duration_ms, 0)), 0) AS listened_ms FROM listen_event_table WHERE $_kindTrack AND $w GROUP BY track_id ORDER BY listened_ms DESC, plays DESC LIMIT 100',
    readsFrom: {db.listenEventTable},
  ).get();
  return rows
      .map((r) => (
            trackId: r.data['track_id'] as String?,
            trackName: r.data['track_name'] as String?,
            artistNames: r.data['artist_names'] as String?,
            imageUrl: r.data['image_url'] as String?,
            plays: (r.data['plays'] as num? ?? 0).toInt(),
            listenedMs: (r.data['listened_ms'] as num? ?? 0).toInt(),
          ))
      .toList();
});

final wrappedTopArtistsProvider =
    FutureProvider.family<List<WrappedTopArtist>, WrappedWindow>(
        (ref, window) async {
  final db = ref.watch(databaseProvider);
  final w = _windowSql(window);
  final rows = await db.customSelect(
    'SELECT artist_id.value AS artist_id, '
            "MAX(json_extract(listen_event_table.artist_names, '\$[' || artist_id.key || ']')) AS artist_name, "
            'COUNT(*) AS plays, '
            'COALESCE(SUM(COALESCE(listen_event_table.listened_ms, listen_event_table.track_duration_ms, 0)), 0) AS listened_ms '
            'FROM listen_event_table, json_each(listen_event_table.artist_ids) AS artist_id '
            'WHERE ' +
        _kindTrack +
        ' AND ' +
        w +
        " AND listen_event_table.artist_ids IS NOT NULL AND artist_id.value <> '' " +
        'GROUP BY artist_id.value ORDER BY listened_ms DESC, plays DESC LIMIT 100',
    readsFrom: {db.listenEventTable},
  ).get();
  return rows
      .map((r) => (
            artistId: (r.data['artist_id'] as String?) ?? 'unknown',
            artistName: r.data['artist_name'] as String?,
            plays: (r.data['plays'] as num? ?? 0).toInt(),
            listenedMs: (r.data['listened_ms'] as num? ?? 0).toInt(),
          ))
      .toList();
});

final wrappedTopAlbumsProvider =
    FutureProvider.family<List<WrappedTopAlbum>, WrappedWindow>(
        (ref, window) async {
  final db = ref.watch(databaseProvider);
  final w = _windowSql(window);
  final rows = await db.customSelect(
    'SELECT album_id, album_name, '
    "MAX(json_extract(snapshot_json, '\$.album.images[0].url')) AS image_url, "
    'COUNT(*) AS plays, COALESCE(SUM(COALESCE(listened_ms, track_duration_ms, 0)), 0) AS listened_ms FROM listen_event_table WHERE $_kindTrack AND $w AND album_id IS NOT NULL GROUP BY album_id ORDER BY listened_ms DESC, plays DESC LIMIT 100',
    readsFrom: {db.listenEventTable},
  ).get();
  return rows
      .map((r) => (
            albumId: r.data['album_id'] as String?,
            albumName: r.data['album_name'] as String?,
            imageUrl: r.data['image_url'] as String?,
            plays: (r.data['plays'] as num? ?? 0).toInt(),
            listenedMs: (r.data['listened_ms'] as num? ?? 0).toInt(),
          ))
      .toList();
});

/// Listening clock: plays/listened-ms by local hour 0..23. Honestly empty for
/// legacy rows with no timezone captured.
final wrappedListeningClockProvider =
    FutureProvider.family<List<WrappedClockBucket>, WrappedWindow>(
        (ref, window) async {
  final db = ref.watch(databaseProvider);
  final w = _windowSql(window);
  final rows = await db.customSelect(
    'SELECT local_hour AS hour, COUNT(*) AS plays, COALESCE(SUM(COALESCE(listened_ms, 0)), 0) AS listened_ms FROM listen_event_table WHERE $_kindTrack AND $w AND local_hour IS NOT NULL GROUP BY local_hour ORDER BY local_hour',
    readsFrom: {db.listenEventTable},
  ).get();
  final byHour = {
    for (var h = 0; h < 24; h++) h: (hour: h, plays: 0, listenedMs: 0)
  };
  for (final r in rows) {
    final h = (r.data['hour'] as num? ?? 0).toInt();
    byHour[h] = (
      hour: h,
      plays: (r.data['plays'] as num? ?? 0).toInt(),
      listenedMs: (r.data['listened_ms'] as num? ?? 0).toInt(),
    );
  }
  return byHour.values.toList()..sort((a, b) => a.hour.compareTo(b.hour));
});

/// Best month by listened time. `local_date` preferred; UTC date fallback.
final wrappedBestMonthProvider = FutureProvider.family<
    List<({String month, int listenedMs, int plays})>,
    WrappedWindow>((ref, window) async {
  final db = ref.watch(databaseProvider);
  final w = _windowSql(window);
  final rows = await db.customSelect(
    'SELECT substr(COALESCE(local_date, strftime(\'%Y-%m-%d\', created_at, \'unixepoch\')), 1, 7) AS month, COUNT(*) AS plays, COALESCE(SUM(COALESCE(listened_ms, track_duration_ms, 0)), 0) AS listened_ms FROM listen_event_table WHERE $_kindTrack AND $w GROUP BY month ORDER BY listened_ms DESC',
    readsFrom: {db.listenEventTable},
  ).get();
  return rows
      .map((r) => (
            month: (r.data['month'] as String?) ?? '',
            listenedMs: (r.data['listened_ms'] as num? ?? 0).toInt(),
            plays: (r.data['plays'] as num? ?? 0).toInt(),
          ))
      .toList();
});

/// First and last track listen in the window, with the stored snapshot art.
final wrappedFirstLastProvider = FutureProvider.family<
    ({WrappedMoment? first, WrappedMoment? last}), WrappedWindow>(
  (ref, window) async {
    final db = ref.watch(databaseProvider);
    final w = _windowSql(window);
    final base = 'SELECT track_name, artist_names, '
        "json_extract(snapshot_json, '\$.album.images[0].url') AS image_url, "
        'created_at FROM listen_event_table WHERE $_kindTrack AND $w';
    final firstRows = await db.customSelect(
      '$base ORDER BY created_at ASC LIMIT 1',
      readsFrom: {db.listenEventTable},
    ).get();
    final lastRows = await db.customSelect(
      '$base ORDER BY created_at DESC LIMIT 1',
      readsFrom: {db.listenEventTable},
    ).get();

    WrappedMoment? moment(List<dynamic> rows) {
      if (rows.isEmpty) return null;
      final r = rows.first.data as Map<String, dynamic>;
      return (
        trackName: r['track_name'] as String?,
        artistNames: r['artist_names'] as String?,
        imageUrl: r['image_url'] as String?,
        atMs: ((r['created_at'] as num?) ?? 0).toInt() * 1000,
      );
    }

    return (first: moment(firstRows), last: moment(lastRows));
  },
);

/// The app session with the most measured listening in the window.
final wrappedLongestSessionProvider =
    FutureProvider.family<WrappedLongestSession?, WrappedWindow>(
  (ref, window) async {
    final db = ref.watch(databaseProvider);
    final w = _windowSql(window);
    final rows = await db.customSelect(
      'SELECT session_id, SUM(COALESCE(listened_ms, 0)) AS listened_ms, '
      'COUNT(*) AS plays, MIN(created_at) AS started_at '
      'FROM listen_event_table WHERE $_kindTrack AND $w AND session_id IS NOT NULL '
      'GROUP BY session_id ORDER BY listened_ms DESC, plays DESC LIMIT 1',
      readsFrom: {db.listenEventTable},
    ).get();
    if (rows.isEmpty) return null;
    final r = rows.first.data;
    final listenedMs = ((r['listened_ms'] as num?) ?? 0).toInt();
    if (listenedMs <= 0) return null;
    return (
      listenedMs: listenedMs,
      plays: ((r['plays'] as num?) ?? 0).toInt(),
      startedAtMs: ((r['started_at'] as num?) ?? 0).toInt() * 1000,
    );
  },
);

/// Active days in the window (local date), for a streak.
final wrappedListeningDaysProvider =
    FutureProvider.family<List<WrappedDay>, WrappedWindow>(
  (ref, window) async {
    final db = ref.watch(databaseProvider);
    final w = _windowSql(window);
    final rows = await db.customSelect(
      'SELECT COALESCE(local_date, strftime(\'%Y-%m-%d\', created_at, \'unixepoch\')) AS day, '
      'COUNT(*) AS plays, '
      'COALESCE(SUM(COALESCE(listened_ms, track_duration_ms, 0)), 0) AS listened_ms '
      'FROM listen_event_table WHERE $_kindTrack AND $w '
      'GROUP BY day ORDER BY day',
      readsFrom: {db.listenEventTable},
    ).get();
    return rows
        .map((r) => (
              date: (r.data['day'] as String?) ?? '',
              plays: (r.data['plays'] as num? ?? 0).toInt(),
              listenedMs: (r.data['listened_ms'] as num? ?? 0).toInt(),
            ))
        .toList();
  },
);

/// Earliest year with any recorded listen (local time), for nav floors.
final wrappedEarliestYearProvider = FutureProvider<int?>((ref) async {
  final db = ref.watch(databaseProvider);
  final rows = await db.customSelect(
    'SELECT MIN(created_at) AS first FROM listen_event_table',
    readsFrom: {db.listenEventTable},
  ).get();
  final first = rows.isEmpty ? null : rows.first.data['first'];
  if (first is! num) return null;
  return DateTime.fromMillisecondsSinceEpoch(first.toInt() * 1000)
      .toLocal()
      .year;
});

// ------------------------------------------------------------------ radio
class RadioWrappedSummary {
  final int stationPlays;
  final int distinctStations;
  final int totalListenedMs;
  final int activeDays;
  final int? firstListenMs;
  final int? lastListenMs;

  const RadioWrappedSummary({
    required this.stationPlays,
    required this.distinctStations,
    required this.totalListenedMs,
    required this.activeDays,
    required this.firstListenMs,
    required this.lastListenMs,
  });
}

final radioWrappedSummaryProvider =
    FutureProvider.family<RadioWrappedSummary, WrappedWindow>(
        (ref, window) async {
  final db = ref.watch(databaseProvider);
  final w = _windowSql(window);
  final rows = await db.customSelect(
    "SELECT COUNT(*) AS plays, COUNT(DISTINCT COALESCE(track_id, 'unknown')) AS stations, "
    "COALESCE(SUM(COALESCE(listened_ms, 0)), 0) AS listened_ms, "
    "COUNT(DISTINCT COALESCE(local_date, strftime('%Y-%m-%d', created_at, 'unixepoch'))) AS days, "
    "MIN(created_at) AS first_listen, MAX(created_at) AS last_listen "
    "FROM listen_event_table WHERE kind = 'radio' AND $w",
    readsFrom: {db.listenEventTable},
  ).get();
  final r = rows.isEmpty ? const <String, dynamic>{} : rows.first.data;
  int ms(Object? v) => v is num ? v.toInt() : 0;
  return RadioWrappedSummary(
    stationPlays: ms(r['plays']),
    distinctStations: ms(r['stations']),
    totalListenedMs: ms(r['listened_ms']),
    activeDays: ms(r['days']),
    firstListenMs: r['first_listen'] is num
        ? (r['first_listen'] as num).toInt() * 1000
        : null,
    lastListenMs: r['last_listen'] is num
        ? (r['last_listen'] as num).toInt() * 1000
        : null,
  );
});

final radioWrappedTopStationsProvider = FutureProvider.family<
    List<
        ({
          String stationKey,
          String? name,
          String? provider,
          int plays,
          int listenedMs
        })>,
    WrappedWindow>((ref, window) async {
  final db = ref.watch(databaseProvider);
  final w = _windowSql(window);
  final rows = await db.customSelect(
    "SELECT COALESCE(track_id, 'unknown') AS station_key, "
    "MAX(track_name) AS name, MAX(track_provider) AS provider, "
    "COUNT(*) AS plays, COALESCE(SUM(COALESCE(listened_ms, 0)), 0) AS listened_ms "
    "FROM listen_event_table WHERE kind = 'radio' AND $w "
    "GROUP BY COALESCE(track_id, 'unknown') "
    "ORDER BY plays DESC, listened_ms DESC LIMIT 100",
    readsFrom: {db.listenEventTable},
  ).get();
  return rows
      .map((r) => (
            stationKey: (r.data['station_key'] as String?) ?? 'unknown',
            name: r.data['name'] as String?,
            provider: r.data['provider'] as String?,
            plays: (r.data['plays'] as num? ?? 0).toInt(),
            listenedMs: (r.data['listened_ms'] as num? ?? 0).toInt(),
          ))
      .toList();
});
