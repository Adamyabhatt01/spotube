/// `user-liked-tracks`, the synthetic "Liked Tracks" playlist id.
///
/// Kept in the provider layer (not only in `modules/playlist`, which needs
/// `l10n` for the display name) so provider-side consumers — e.g. the car
/// browse delegate and [fetchPlaylistInitialTracks] — can share it.
library;

const likedTracksPlaylistId = 'user-liked-tracks';
