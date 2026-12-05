part of '../database.dart';

/// One append-only listening event.
///
/// This is the source of truth for Spotify-Wrapped-style analytics. Unlike
/// `history_table` (which records "a track was counted once past a threshold",
/// plus separate collection-start rows), a `listen_event_table` row captures a
/// single track-listening *instance* with **measured** detail: how much was
/// actually listened, whether it completed or was skipped, where it started,
/// the context it was played from, when (with timezone), and provider metadata
/// where the metadata provider supplies it.
///
/// Honesty rules (see `.ai` + history): a field is NULL / `unknown` when it was
/// not recorded or the active metadata provider did not supply it. Nothing is
/// invented. Rows created by the v35 -> v36 migration backfill from legacy
/// `history_table` rows are flagged `origin = 'legacy'` / `backfilled = true`
/// and carry NULL for anything that could not be known retroactively.
class ListenEventTable extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Client-generated unique id for the event.
  TextColumn get eventId => text().unique()();

  /// `live` | `legacy` | `backfilled`.
  TextColumn get origin => text().withDefault(const Constant('live'))();

  /// True for rows synthesized by the v35 -> v36 backfill migration.
  BoolColumn get backfilled => boolean().withDefault(const Constant(false))();

  /// True when listened time / completion are estimated, not measured.
  BoolColumn get estimated => boolean().withDefault(const Constant(false))();

  /// What kind of listening this row is. `track` (music) or `radio`.
  TextColumn get kind => text().withDefault(const Constant('track'))();

  /// Wall-clock finalize time, UTC (drift stores unix seconds).
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  DateTimeColumn get listenStartedAtUtc => dateTime().nullable()();
  DateTimeColumn get listenEndedAtUtc => dateTime().nullable()();

  // ---- track identity + immutable snapshot -------------------------------
  TextColumn get trackId => text().nullable()();
  TextColumn get trackName => text().nullable()();
  TextColumn get trackProvider => text().nullable()();

  /// Which audio-source plugin streamed it; null if local / unknown.
  TextColumn get audioSourcePlugin => text().nullable()();

  BoolColumn get isLocal => boolean().withDefault(const Constant(false))();
  BoolColumn get wasDownloaded =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isRemoteDevice =>
      boolean().withDefault(const Constant(false))();

  IntColumn get trackDurationMs => integer().nullable()();

  /// Actual measured listening time in milliseconds (playing intervals only,
  /// pauses/seeks-forward excluded per policy). NULL when not measured.
  IntColumn get listenedMs => integer().nullable()();

  IntColumn get startPositionMs => integer().nullable()();
  IntColumn get endPositionMs => integer().nullable()();
  IntColumn get seekCount => integer().nullable()();
  BoolColumn get wasSeeked => boolean().nullable()();

  /// `completed` | `ended` | `skippedEarly` | `skippedAfterThreshold` |
  /// `appKilled` | `error` | `unknown`.
  TextColumn get completion => text().withDefault(const Constant('unknown'))();

  RealColumn get completionRatio => real().nullable()();

  /// Whether this counts as a "stream" under the active policy.
  BoolColumn get countedStream =>
      boolean().withDefault(const Constant(false))();

  /// Whether it counts under Spotify's 30-second stream rule.
  BoolColumn get spotify30Stream =>
      boolean().withDefault(const Constant(false))();

  /// Current app policy is `min(duration/2, 240s)`; stored per event.
  IntColumn get streamThresholdMs => integer().nullable()();

  BoolColumn get userInitiated =>
      boolean().withDefault(const Constant(false))();

  /// `tap` | `autoplay` | `next` | `previous` | `repeat` | `endless` |
  /// `radio` | `connect` | `resume` | `unknown`.
  TextColumn get trigger => text().withDefault(const Constant('unknown'))();

  // ---- source / context --------------------------------------------------
  /// `playlist` | `album` | `artist` | `radio` | `search` | `queue` |
  /// `local` | `download` | `unknown`.
  TextColumn get sourceKind => text().withDefault(const Constant('unknown'))();

  TextColumn get collectionId => text().nullable()();
  TextColumn get collectionName => text().nullable()();
  TextColumn get collectionType => text().nullable()();

  IntColumn get queueIndex => integer().nullable()();
  IntColumn get queueLength => integer().nullable()();

  /// `none` | `one` | `all` | `unknown`.
  TextColumn get repeatMode => text().withDefault(const Constant('unknown'))();

  BoolColumn get shuffle => boolean().nullable()();
  RealColumn get playbackSpeed => real().nullable()();

  TextColumn get sessionId => text().nullable()();

  // ---- device / platform -------------------------------------------------
  TextColumn get deviceId => text().nullable()();
  TextColumn get platform => text().nullable()();
  TextColumn get appVersion => text().nullable()();

  // ---- time --------------------------------------------------------------
  /// ISO-8601 local timestamp (with offset) at listen start.
  TextColumn get localTimestamp => text().nullable()();

  TextColumn get tzName => text().nullable()();
  IntColumn get tzOffsetMinutes => integer().nullable()();

  /// `YYYY-MM-DD` in the listen timezone.
  TextColumn get localDate => text().nullable()();
  IntColumn get localHour => integer().nullable()(); // 0-23 in listen tz
  IntColumn get localWeekday => integer().nullable()(); // 1=Mon..7=Sun

  // ---- provider-dependent metadata snapshot ------------------------------
  TextColumn get isrc => text().nullable()();
  BoolColumn get explicit => boolean().nullable()();

  /// Track album id / name snapshot (from `SpotubeSimpleAlbumObject`).
  TextColumn get albumId => text().nullable()();
  TextColumn get albumName => text().nullable()();

  /// `album` | `single` | `compilation` | `unknown`.
  TextColumn get albumType => text().withDefault(const Constant('unknown'))();

  /// `YYYY`, `YYYY-MM`, `YYYY-MM-DD`, or null; provider-dependent.
  TextColumn get albumReleaseDate => text().nullable()();

  /// JSON array of provider artist ids snapshot (namespace not normalized).
  TextColumn get artistIds => text().nullable()();

  /// JSON array of artist names snapshot.
  TextColumn get artistNames => text().nullable()();

  /// JSON array of artist genres if the provider supplied any; else null.
  TextColumn get artistGenres => text().nullable()();

  /// Full immutable `SpotubeTrackObject` / `RadioStation` JSON snapshot.
  TextColumn get snapshotJson =>
      text().map(const MapTypeConverter<String, dynamic>())();
}
