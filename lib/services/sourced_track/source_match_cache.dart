import 'package:drift/drift.dart' show StringExpressionOperators;
import 'package:spotube/models/database/database.dart';
import 'package:spotube/services/sourced_track/sourced_track.dart';

/// Deletes every negative-cache tombstone from the source-match table.
///
/// A tombstone records "the engine order X found no source for this track".
/// It is only an answer about that engine order: once the engine
/// configuration changes, the answer no longer describes it, and keeping the
/// row would make the newly selected engine fail instantly instead of
/// searching.
///
/// Returns the number of rows removed.
Future<int> clearSourceMatchMissCache(AppDatabase database) async {
  return (database.delete(database.sourceMatchTable)
        ..where((row) => row.sourceInfo.contains(sourceMatchMissMarker)))
      .go();
}
