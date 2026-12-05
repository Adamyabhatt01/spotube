import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/models/radio/radio_station.dart';
import 'package:spotube/provider/database/database.dart';
import 'package:spotube/services/history/listen_tracker.dart';

/// Extra context attached to a listen event. Every field is best-effort;
/// unknown stays null. Provider-dependent metadata is snapshotted when the
/// metadata provider supplies it, never invented.
class ListenContext {
  final String
      sourceKind; // playlist|album|artist|radio|search|queue|local|download|unknown
  final String? collectionId;
  final String? collectionName;
  final String? collectionType;
  final int? queueIndex;
  final int? queueLength;
  final String repeatMode; // none|one|all|unknown
  final bool? shuffle;
  final double? playbackSpeed;
  final String? sessionId;
  final bool userInitiated;
  final String
      trigger; // tap|autoplay|next|previous|repeat|endless|radio|connect|resume|unknown
  final bool isRemoteDevice;
  final bool wasDownloaded;
  final String? audioSourcePlugin;
  final String? platform;
  final String? appVersion;
  final String kind; // track|radio

  const ListenContext({
    this.sourceKind = 'unknown',
    this.collectionId,
    this.collectionName,
    this.collectionType,
    this.queueIndex,
    this.queueLength,
    this.repeatMode = 'unknown',
    this.shuffle,
    this.playbackSpeed,
    this.sessionId,
    this.userInitiated = false,
    this.trigger = 'unknown',
    this.isRemoteDevice = false,
    this.wasDownloaded = false,
    this.audioSourcePlugin,
    this.platform,
    this.appVersion,
    this.kind = 'track',
  });
}

class ListenEventActions {
  final Ref ref;
  AppDatabase get _db => ref.read(databaseProvider);

  ListenEventActions(this.ref);

  /// JSON array of provider artist ids (namespace not normalized). Stored as
  /// JSON (not CSV) so SQL can `json_each` it for top-artist aggregation.
  static String _artistIds(Iterable<SpotubeSimpleArtistObject> artists) =>
      jsonEncode(artists.map((a) => a.id).where((s) => s.isNotEmpty).toList());

  static String _artistNames(Iterable<SpotubeSimpleArtistObject> artists) =>
      jsonEncode(
          artists.map((a) => a.name).where((s) => s.isNotEmpty).toList());

  /// Append one listen event. Best-effort; failures are reported by caller.
  Future<void> recordTrack(
    ListenFinal f, {
    required SpotubeTrackObject track,
    ListenContext context = const ListenContext(),
  }) async {
    final isLocal = track is SpotubeLocalTrackObject;
    final isFull = track is SpotubeFullTrackObject;
    final album = track.album;
    final snapshot = track.toJson();

    final startedAt = f.startedAt.toUtc();
    final endedAt = f.endedAt.toUtc();
    final localStarted = f.startedAt.toLocal();

    // ISO-8601 local timestamp with offset + tz data captured at listen time.
    final localTimestamp = localStarted.toIso8601String();
    final tzOffsetMinutes = localStarted.timeZoneOffset.inMinutes;
    final tzName = localStarted.timeZoneName;
    final localDate =
        '${localStarted.year.toString().padLeft(4, '0')}-${localStarted.month.toString().padLeft(2, '0')}-${localStarted.day.toString().padLeft(2, '0')}';

    final eventId =
        'evt-${startedAt.microsecondsSinceEpoch}-${f.trackKey.hashCode}-${f.listenedMs}';

    await _db.into(_db.listenEventTable).insert(
          ListenEventTableCompanion.insert(
            eventId: eventId,
            origin: const Value('live'),
            backfilled: const Value(false),
            estimated: const Value(false),
            kind: Value(context.kind),
            createdAt: Value(endedAt),
            listenStartedAtUtc: Value(startedAt),
            listenEndedAtUtc: Value(endedAt),
            trackId: Value(f.trackId ?? track.id),
            trackName: Value(f.trackName ?? track.name),
            trackProvider: const Value.absent(),
            audioSourcePlugin: Value(context.audioSourcePlugin),
            isLocal: Value(isLocal),
            wasDownloaded: Value(context.wasDownloaded),
            isRemoteDevice: Value(context.isRemoteDevice),
            trackDurationMs: Value(f.trackDurationMs ?? track.durationMs),
            listenedMs: Value(f.listenedMs),
            startPositionMs: Value(f.startPositionMs),
            endPositionMs: Value(f.endPositionMs),
            seekCount: Value(f.seekCount),
            wasSeeked: Value(f.wasSeeked),
            completion: Value(f.completion),
            completionRatio: Value(f.completionRatio),
            countedStream: Value(f.countedStream),
            spotify30Stream: Value(f.spotify30Stream),
            streamThresholdMs: Value(f.streamThresholdMs),
            userInitiated: Value(context.userInitiated),
            trigger: Value(context.trigger),
            sourceKind: Value(isLocal && context.sourceKind == 'unknown'
                ? 'local'
                : context.sourceKind),
            collectionId: Value(context.collectionId),
            collectionName: Value(context.collectionName),
            collectionType: Value(context.collectionType),
            queueIndex: Value(context.queueIndex),
            queueLength: Value(context.queueLength),
            repeatMode: Value(context.repeatMode),
            shuffle: Value(context.shuffle),
            playbackSpeed: Value(context.playbackSpeed),
            sessionId: Value(context.sessionId),
            deviceId: const Value.absent(),
            platform: Value(context.platform),
            appVersion: Value(context.appVersion),
            localTimestamp: Value(localTimestamp),
            tzName: Value(tzName),
            tzOffsetMinutes: Value(tzOffsetMinutes),
            localDate: Value(localDate),
            localHour: Value(localStarted.hour),
            localWeekday: Value(localStarted.weekday),
            isrc: Value(isFull ? track.isrc : null),
            explicit: Value(isFull ? track.explicit : null),
            albumId: Value(album.id),
            albumName: Value(album.name),
            albumType: Value(album.albumType.name),
            albumReleaseDate: Value(album.releaseDate),
            artistIds: Value(_artistIds(track.artists)),
            artistNames: Value(_artistNames(track.artists)),
            artistGenres:
                const Value.absent(), // provider-dependent; not in model
            snapshotJson: snapshot,
          ),
        );
  }

  /// Append one radio listen event. Local-only; no network.
  Future<void> recordRadio(
    RadioStation station, {
    required DateTime startedAt,
    required DateTime endedAt,
    int? listenedMs,
    String? sessionId,
  }) async {
    final localStarted = startedAt.toLocal();
    final localDate =
        '${localStarted.year.toString().padLeft(4, '0')}-${localStarted.month.toString().padLeft(2, '0')}-${localStarted.day.toString().padLeft(2, '0')}';

    await _db.into(_db.listenEventTable).insert(
          ListenEventTableCompanion.insert(
            eventId:
                'radio-${startedAt.toUtc().microsecondsSinceEpoch}-${station.favoriteKey.hashCode}',
            origin: const Value('live'),
            kind: const Value('radio'),
            createdAt: Value(endedAt.toUtc()),
            listenStartedAtUtc: Value(startedAt.toUtc()),
            listenEndedAtUtc: Value(endedAt.toUtc()),
            trackId: Value(station.favoriteKey),
            trackName: Value(station.name),
            trackProvider: Value(station.provider),
            isLocal: const Value(false),
            trackDurationMs: const Value.absent(),
            listenedMs: Value(listenedMs),
            completion: const Value('unknown'),
            countedStream: Value((listenedMs ?? 0) >= 30000),
            spotify30Stream: Value((listenedMs ?? 0) >= 30000),
            userInitiated: const Value(true),
            trigger: const Value('radio'),
            sourceKind: const Value('radio'),
            collectionId: Value(station.favoriteKey),
            collectionName: Value(station.name),
            collectionType: const Value('radio'),
            sessionId: Value(sessionId),
            platform: const Value.absent(),
            localTimestamp: Value(localStarted.toIso8601String()),
            tzName: Value(localStarted.timeZoneName),
            tzOffsetMinutes: Value(localStarted.timeZoneOffset.inMinutes),
            localDate: Value(localDate),
            localHour: Value(localStarted.hour),
            localWeekday: Value(localStarted.weekday),
            snapshotJson: station.toJson(),
          ),
        );
  }
}

final listenEventActionsProvider =
    Provider<ListenEventActions>((ref) => ListenEventActions(ref));
