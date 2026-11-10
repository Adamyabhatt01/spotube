part of 'connect.dart';

@freezed
class WebSocketLoadEventData with _$WebSocketLoadEventData {
  const WebSocketLoadEventData._();

  factory WebSocketLoadEventData.playlist({
    @Assert(
      "tracks is List<SpotubeFullTrackObject>",
      "tracks must be a list of SpotubeFullTrackObject",
    )
    required List<SpotubeTrackObject> tracks,
    SpotubeSimplePlaylistObject? collection,
    int? initialIndex,

    /// Id of the row the sender wants to start on.
    ///
    /// The host filters the list (blacklist, duplicate URIs) before it
    /// resolves the start row, so a positional [initialIndex] can point at a
    /// different song than the one the sender tapped. The id is resolved
    /// against the filtered queue on the host, which is the only side that
    /// knows the filtered order.
    String? startAtId,
  }) = WebSocketLoadEventDataPlaylist;

  factory WebSocketLoadEventData.album({
    @Assert(
      "tracks is List<SpotubeFullTrackObject>",
      "tracks must be a list of SpotubeFullTrackObject",
    )
    required List<SpotubeTrackObject> tracks,
    SpotubeSimpleAlbumObject? collection,
    int? initialIndex,

    /// See [WebSocketLoadEventData.playlist]'s `startAtId`.
    String? startAtId,
  }) = WebSocketLoadEventDataAlbum;

  factory WebSocketLoadEventData.fromJson(Map<String, dynamic> json) =>
      _$WebSocketLoadEventDataFromJson(json);

  String? get collectionId => when(
        playlist: (tracks, collection, initialIndex, startAtId) =>
            collection?.id,
        album: (tracks, collection, initialIndex, startAtId) => collection?.id,
      );
}

class WebSocketLoadEvent extends WebSocketEvent<WebSocketLoadEventData> {
  WebSocketLoadEvent(WebSocketLoadEventData data) : super(WsEvent.load, data);

  factory WebSocketLoadEvent.fromJson(Map<String, dynamic> json) {
    return WebSocketLoadEvent(
      WebSocketLoadEventData.fromJson(json['data'] as Map<String, dynamic>),
    );
  }
}
