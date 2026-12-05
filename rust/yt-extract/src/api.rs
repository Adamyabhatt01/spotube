//! Flutter Rust Bridge entry points.
//!
//! Thin async wrappers over [`crate::engine`] used by the in-process Flutter
//! app on every native platform (no subprocess, no CLI). The JSON shapes are
//! exactly the `yt-extract manifest` / `yt-extract search --json` contracts
//! so Dart parsing is shared between the CLI and native engines.
//!
//! Mobile apps have no `$HOME`/`$XDG_CACHE_HOME`; pass `cache_dir` (an app
//! cache/support directory) so the anonymous session jar can persist. When
//! omitted, the platform default applies.

use std::path::PathBuf;

/// Full adaptive stream manifest for `video_id` (or a YouTube link), as JSON.
///
/// `probe` is `false` here: the Flutter side re-validates while playing and
/// does not read `fetchable`, so no per-stream probes are made.
pub async fn manifest_json(video_id: String, cache_dir: Option<String>) -> Result<String, String> {
    let mut it = crate::InnerTube::with_cache_dir(cache_dir.map(PathBuf::from))
        .map_err(|e| format!("{e:#}"))?;
    let value = crate::engine::manifest_value(&mut it, &video_id, None, false)
        .await
        .map_err(|e| format!("{e:#}"))?;
    serde_json::to_string(&value).map_err(|e| e.to_string())
}

/// Regular-tier video search, as `[{id,title,author,duration}, ...]`.
pub async fn search_json(query: String, cache_dir: Option<String>) -> Result<String, String> {
    let mut it = crate::InnerTube::with_cache_dir(cache_dir.map(PathBuf::from))
        .map_err(|e| format!("{e:#}"))?;
    let rows = crate::engine::search_rows(&mut it, &query)
        .await
        .map_err(|e| format!("{e:#}"))?
        .unwrap_or_default();
    serde_json::to_string(&rows).map_err(|e| e.to_string())
}

/// Build/capability probe; no network. Lets Dart verify the bridge loaded.
pub fn engine_info() -> String {
    format!(
        "yt-extract {} (in-process, rustls)",
        env!("CARGO_PKG_VERSION")
    )
}
