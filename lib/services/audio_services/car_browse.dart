import 'package:audio_service/audio_service.dart';

/// The car-facing (Android Auto / Android Automotive) media-browser surface.
///
/// `MobileAudioService` (services layer) owns the `audio_service`
/// `BaseAudioHandler` and forwards every media-browser callback to a
/// [CarBrowseDelegate]. The service layer must not read providers
/// (see `test/architecture_boundaries_test.dart`), so anything that needs
/// library data, playback or persistence is implemented in the provider
/// layer and injected as an adapter. Same port/adapter split as
/// `services/sourced_track/source_dependencies.dart`.
///
/// Implementations must never throw: a thrown error is surfaced by
/// `audio_service` to the car as a browse error, which renders an empty
/// folder. `MobileAudioService` also guards every call, but returning a
/// safe fallback is the cheapest insurance.
abstract interface class CarBrowseDelegate {
  /// Children of [parentMediaId]. `audio_service` calls this for
  /// `"root"` and `"recent"` first; container ids come back from previous
  /// answers. Unknown ids return an empty list.
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]);

  /// A single item by id, or `null` when it is unknown.
  Future<MediaItem?> getMediaItem(String mediaId);

  /// Search results for [query] as playable items.
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]);

  /// Begin playback of [mediaId] (see `car_media_id.dart`).
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]);

  /// Begin playback from a voice search query.
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]);
}
