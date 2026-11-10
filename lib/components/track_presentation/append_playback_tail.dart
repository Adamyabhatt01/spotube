import 'dart:async';

import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/services/logger/logger.dart';

/// Streams the pages not yet on screen into the queue once the walk finishes,
/// provided the collection is still the one loaded. Called fire-and-forget
/// after an initial `playlistNotifier.load(page1, autoPlay: true)`, so audio
/// starts on the tap and the tail lands in the background — never blocking
/// the caller's spinner on a full paginated walk.
///
/// The tail is `all.sublist(alreadyLoaded.length)`, matching the notifier's
/// own append-per-page semantics (state.items then later pages). If the walk
/// throws, or the collection was replaced by then, or the caller's widget
/// has torn down (making [readCollections] throw), the tail is dropped and
/// the error is reported — never silent, but never fatal: the user is
/// already listening to page 1.
Future<void> appendCollectionTail({
  required Future<void> Function(Iterable<SpotubeFullTrackObject> tail)
      appendTail,
  required List<String> Function() readCollections,
  required String collectionId,
  required List<SpotubeFullTrackObject> alreadyLoaded,
  required Future<List<SpotubeFullTrackObject>> Function() fetchAll,
  int Function()? readEpoch,
  Set<String> Function()? readQueuedIds,
}) async {
  // Captured before the walk: a queue replacement while the pages are being
  // fetched must invalidate this tail, even when the same collection id is
  // reloaded in the meantime.
  final epoch = readEpoch?.call();
  try {
    final all = await fetchAll();
    if (all.length <= alreadyLoaded.length) return;
    if (!readCollections().contains(collectionId)) return;
    if (epoch != null && readEpoch!() != epoch) return;

    // `load` dedupes by URI, so the queue can never hold the same remote id
    // twice at load time. The tail is filtered the same way: a row tapped
    // beyond the on-screen page was appended by the caller, and re-adding it
    // at its collection position queued the same song twice.
    final queued = readQueuedIds?.call() ?? const <String>{};
    final tail = queued.isEmpty
        ? all.sublist(alreadyLoaded.length)
        : all
            .sublist(alreadyLoaded.length)
            .where((track) => !queued.contains(track.id))
            .toList();
    if (tail.isEmpty) return;

    await appendTail(tail);
  } catch (e, stack) {
    AppLogger.reportError(e, stack);
  }
}
