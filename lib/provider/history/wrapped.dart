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

  /// The previous calendar year relative to [year].
  factory WrappedWindow.priorYear(int year) =>
      WrappedWindow.calendarYear(year - 1);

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
  int plays,
  int listenedMs,
});

typedef WrappedClockBucket = ({int hour, int plays, int listenedMs});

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

  // active days + longest session approximation
  final dayRows = await db.customSelect(
    'SELECT COUNT(DISTINCT COALESCE(local_date, strftime(\'%Y-%m-%d\', created_at, \'unixepoch\'))) AS days FROM listen_event_table WHERE $_kindTrack AND $w',
    readsFrom: {db.listenEventTable},
  ).get();
  final activeDays =
      dayRows.isEmpty ? 0 : (dayRows.first.data['days'] as int? ?? 0);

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
    longestSessionMs: 0, // session aggregation not guaranteed; see note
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
    'SELECT track_id, track_name, artist_names, COUNT(*) AS plays, COALESCE(SUM(COALESCE(listened_ms, track_duration_ms, 0)), 0) AS listened_ms FROM listen_event_table WHERE $_kindTrack AND $w GROUP BY track_id ORDER BY listened_ms DESC, plays DESC LIMIT 100',
    readsFrom: {db.listenEventTable},
  ).get();
  return rows
      .map((r) => (
            trackId: r.data['track_id'] as String?,
            trackName: r.data['track_name'] as String?,
            artistNames: r.data['artist_names'] as String?,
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
    'SELECT artist_id.value AS artist_id, COUNT(*) AS plays, '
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
            artistName: null,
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
    'SELECT album_id, album_name, COUNT(*) AS plays, COALESCE(SUM(COALESCE(listened_ms, track_duration_ms, 0)), 0) AS listened_ms FROM listen_event_table WHERE $_kindTrack AND $w AND album_id IS NOT NULL GROUP BY album_id ORDER BY listened_ms DESC, plays DESC LIMIT 100',
    readsFrom: {db.listenEventTable},
  ).get();
  return rows
      .map((r) => (
            albumId: r.data['album_id'] as String?,
            albumName: r.data['album_name'] as String?,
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
    "SELECT COUNT(*) AS plays, COUNT(DISTINCT track_id) AS stations, "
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
    "SELECT track_id, track_name, track_provider, COUNT(*) AS plays, "
    "COALESCE(SUM(COALESCE(listened_ms, 0)), 0) AS listened_ms "
    "FROM listen_event_table WHERE kind = 'radio' AND $w AND track_id IS NOT NULL "
    "GROUP BY track_id ORDER BY plays DESC, listened_ms DESC LIMIT 100",
    readsFrom: {db.listenEventTable},
  ).get();
  return rows
      .map((r) => (
            stationKey: (r.data['track_id'] as String?) ?? '',
            name: r.data['track_name'] as String?,
            provider: r.data['track_provider'] as String?,
            plays: (r.data['plays'] as num? ?? 0).toInt(),
            listenedMs: (r.data['listened_ms'] as num? ?? 0).toInt(),
          ))
      .toList();
});
