//! yt-extract: standalone Rust YouTube audio extractor.
//!
//! In-process, no Python/JVM/child process, anonymous, ad-free audio. The
//! CLI binary is a thin wrapper over this library — embedders (e.g. a GUI
//! app) use [`engine`] directly, which is what makes Android (where spawning
//! bundled executables is fragile) viable.

pub mod api;
pub mod clients;
pub mod engine;
pub mod extract;
mod frb_generated; /* AUTO INJECTED BY flutter_rust_bridge. This line may not be accurate, and you can change it according to your needs. */
pub mod innertube;

pub use clients::{Client, TRY_ORDER};
pub use engine::{
    ArtistPage, DownloadedAudio, MusicFilter, Playlist, SearchItem, SearchRow, artist, download,
    download_best_audio, music_search, normalize_playlist_id, normalize_video_id,
    parse_search_response, playlist, probe_url, resolve, search, search_response, stream_client,
};
pub use extract::{
    AudioStream, PlayerResult, VideoStream, best_audio, best_muxed_video, best_video,
    extension_for, parse_player, total_size, total_video_size, video_extension_for,
};
pub use innertube::InnerTube;
