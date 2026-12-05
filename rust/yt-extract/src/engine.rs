//! Reusable extraction engine: video-id normalization, client-ladder
//! resolution, bounded-range stream download and search parsing.
//!
//! The CLI (`src/main.rs`) is a thin wrapper over these functions; embedders
//! call them in-process (no subprocess), which is what makes Android viable.

use crate::clients::{Client, TRY_ORDER};
use crate::extract::{PlayerResult, best_audio, extension_for, parse_player, total_size};
use crate::innertube::InnerTube;
use anyhow::{Context, Result, bail};
use futures_util::{StreamExt, future::join_all};
use serde_json::{Value, json};
use std::io::Write;
use std::time::Duration;
use tokio::fs::File;
use tokio::io::AsyncWriteExt;

/// A resolved, downloaded audio file plus the metadata needed to present it.
#[derive(Debug, Clone)]
pub struct DownloadedAudio {
    pub video_id: String,
    pub title: String,
    pub path: String,
    pub mime: String,
    pub bitrate: u64,
    pub audio_quality: String,
    pub bytes: u64,
}

/// One search row, as printed by the CLI and consumed by embedders.
#[derive(Debug, Clone, serde::Serialize)]
pub struct SearchRow {
    pub id: String,
    pub title: String,
    pub author: String,
    pub duration: String,
}

/// Accepts a bare 11-char id, a watch URL (also shorts/live/embed) or a
/// youtu.be link. Everything downstream interpolates this into URLs and the
/// /tmp play path, so it must be validated before use, not after.
fn is_valid_id(s: &str) -> bool {
    s.len() == 11
        && s.bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

pub fn normalize_video_id(input: &str) -> Result<String> {
    let s = input.trim();
    if is_valid_id(s) {
        return Ok(s.to_string());
    }
    let query_id = s.split(['?', '&']).find_map(|p| p.strip_prefix("v="));
    let path_id = ["youtu.be/", "/shorts/", "/live/", "/embed/", "/v/"]
        .iter()
        .find_map(|marker| s.split_once(*marker))
        .map(|(_, rest)| rest.split('/').next().unwrap_or_default());
    let candidate = query_id
        .or(path_id)
        .unwrap_or(s)
        .split(['&', '#', '/', '?'])
        .next()
        .unwrap_or_default();
    if is_valid_id(candidate) {
        return Ok(candidate.to_string());
    }
    bail!("'{input}' is not a YouTube video id, watch URL or youtu.be link")
}

/// One HTTP client for stream fetches per run: it carries the same identity
/// as the resolving client (googlevideo pairs URL and user-agent) and a
/// timeout, so a stalled connection cannot hang the download forever.
pub fn stream_client(user_agent: &str) -> Result<reqwest::Client> {
    reqwest::Client::builder()
        .user_agent(user_agent)
        .timeout(Duration::from_secs(30))
        .build()
        .context("building stream http client")
}

/// Whether the stream URL should be considered directly fetchable.
pub async fn probe_url(http: &reqwest::Client, url: &str) -> bool {
    http.get(url)
        .header(reqwest::header::RANGE, "bytes=0-1023")
        .send()
        .await
        .map(|r| r.status().is_success() || r.status().as_u16() == 206)
        .unwrap_or(false)
}

/// Walks the client ladder and returns the first client that yields usable
/// audio. If the walk ends bot-gated (LOGIN_REQUIRED), the cached session is
/// the suspect: reset it and walk once more with a freshly planted session —
/// a stored jar can go stale while still looking young inside its TTL.
pub async fn resolve(
    it: &mut InnerTube,
    video_id: &str,
    pinned: Option<Client>,
) -> Result<(Client, PlayerResult)> {
    let clients = pinned.map_or_else(|| TRY_ORDER.to_vec(), |c| vec![c]);
    let mut last_http_error: Option<String> = None;
    for attempt in 0..2 {
        it.bootstrap(
            &format!("https://www.youtube.com/watch?v={video_id}&hl=en"),
            pinned.unwrap_or(clients[0]),
        )
        .await;
        let mut saw_bot_gate = false;
        let mut last: Option<(Client, PlayerResult)> = None;
        for &client in &clients {
            let response = match it.player(client, video_id).await {
                Ok(r) => r,
                Err(e) => {
                    eprintln!("  [{}] error: {e:#}", client.label());
                    last_http_error = Some(format!("[{}] {e:#}", client.label()));
                    continue;
                }
            };
            let result = parse_player(&response);
            if result.status == "OK"
                && (!result.streams.is_empty() || !result.video_streams.is_empty())
            {
                return Ok((client, result));
            }
            eprintln!(
                "  [{}] {}",
                client.label(),
                if result.streams.is_empty()
                    && result.video_streams.is_empty()
                    && result.status == "OK"
                {
                    "OK but no fetchable streams".to_string()
                } else {
                    format!("{} {}", result.status, result.reason)
                }
            );
            if result.status == "LOGIN_REQUIRED" {
                saw_bot_gate = true;
            }
            last = Some((client, result));
        }
        if attempt == 0 && saw_bot_gate && pinned.is_none() {
            it.reset_session();
            continue;
        }
        match last {
            Some((_, result)) => bail!(
                "all clients failed for {video_id}: last status {} - {}",
                result.status,
                result.reason
            ),
            // Every call errored at the HTTP level — report the cause, not a
            // bare "no client could be reached".
            None => bail!(
                "no client could be reached for {video_id}: {}",
                last_http_error.unwrap_or_else(|| "no attempts made".to_string())
            ),
        };
    }
    unreachable!("resolve loop always returns")
}

const CHUNK: u64 = 10 * 1024 * 1024;

/// googlevideo 403s Range-less and open-ended GETs for third-party client
/// URLs (2026 enforcement); only bounded chunk requests answer.
pub async fn download(
    http: &reqwest::Client,
    url: &str,
    path: &str,
    total: Option<u64>,
) -> Result<u64> {
    let tmp = format!("{path}.part");
    match download_into(http, url, &tmp, total).await {
        // Atomic completion: the target only ever sees a fully written file.
        Ok(written) => {
            tokio::fs::rename(&tmp, path)
                .await
                .with_context(|| format!("renaming {tmp} to {path}"))?;
            Ok(written)
        }
        Err(e) => {
            let _ = std::fs::remove_file(&tmp);
            Err(e)
        }
    }
}

async fn download_into(
    http: &reqwest::Client,
    url: &str,
    tmp: &str,
    total: Option<u64>,
) -> Result<u64> {
    let mut file = File::create(tmp)
        .await
        .with_context(|| format!("creating {tmp}"))?;
    let mut written = 0u64;
    let mut start = 0u64;
    let mut declared_total: Option<u64> = None;
    let mut stdout = std::io::stdout();
    loop {
        let end = match total {
            Some(t) => (start + CHUNK - 1).min(t.saturating_sub(1)),
            None => start + CHUNK - 1,
        };
        let mut resp = None;
        for attempt in 0..3u32 {
            let sent = http
                .get(url)
                .header(reqwest::header::RANGE, format!("bytes={start}-{end}"))
                .send()
                .await;
            match sent {
                Ok(r) => {
                    let status = r.status().as_u16();
                    if status == 416 {
                        break; // requested past EOF: the file is complete
                    }
                    if status == 403 {
                        bail!(
                            "stream rejected (403) at byte {start}: URL expired or identity mismatch, re-run"
                        );
                    }
                    if status == 429 || (500..600).contains(&status) {
                        tokio::time::sleep(Duration::from_secs(1 << attempt)).await;
                        continue;
                    }
                    resp = Some((r, status));
                    break;
                }
                Err(e) => {
                    if attempt == 2 {
                        bail!("stream fetch failed at byte {start}: {e}");
                    }
                    tokio::time::sleep(Duration::from_secs(1 << attempt)).await;
                }
            }
        }
        let Some((resp, status)) = resp else { break };
        // A server that ignores Range and answers 200 sends the whole body.
        // That is only safe as the first (and only) request of the run.
        if status == 200 && start != 0 {
            bail!("server ignored Range at byte {start}; refusing to append a full body");
        }
        // Trust but verify: a 206 whose Content-Range starts somewhere other
        // than the requested offset would append misplaced bytes silently, and
        // its total lets an unknown-length download be validated at the end.
        if status == 206
            && let Some(cr) = resp
                .headers()
                .get(reqwest::header::CONTENT_RANGE)
                .and_then(|v| v.to_str().ok())
            && let Some((range, t)) = cr.split_once('/')
        {
            if total.is_none() {
                declared_total = t.trim().parse::<u64>().ok();
            }
            let got_start = range
                .split_whitespace()
                .last()
                .unwrap_or_default()
                .split('-')
                .next()
                .unwrap_or_default();
            if got_start
                .parse::<u64>()
                .ok()
                .filter(|s| *s == start)
                .is_none()
            {
                bail!("server answered range {cr}, expected it to start at {start}");
            }
        } else if status == 200 {
            declared_total = resp.content_length();
        }
        let mut got = 0u64;
        let mut stream = resp.bytes_stream();
        while let Some(chunk) = stream.next().await {
            let bytes = chunk?;
            file.write_all(&bytes).await?;
            got += bytes.len() as u64;
            written += bytes.len() as u64;
        }
        // CLI progress dots; embedders simply see them in their stdout log.
        print!(".");
        stdout.flush()?;
        if status == 200 {
            break; // complete body already written
        }
        if got < end - start + 1 {
            break; // short 206: treat as end of data
        }
        start = end + 1;
    }
    println!();
    let expected = total.or(declared_total);
    if let Some(t) = expected
        && written != t
    {
        bail!("incomplete download: got {written} of {t} bytes");
    }
    Ok(written)
}

/// InnerTube text nodes come in four shapes depending on renderer and era:
/// `{simpleText}`, `{runs:[{text}]}`, and both nested under `.text`. Try all
/// of them everywhere instead of guessing per-field.
fn text_of(node: &Value) -> Option<&str> {
    node["simpleText"]
        .as_str()
        .or_else(|| node["runs"][0]["text"].as_str())
        .or_else(|| node["text"]["simpleText"].as_str())
        .or_else(|| node["text"]["runs"][0]["text"].as_str())
}

/// One search row from any of the renderers the search endpoint emits.
fn parse_search_row(v: &serde_json::Map<String, Value>) -> Option<SearchRow> {
    let id = v.get("videoId")?.as_str()?.to_string();
    let title = ["title", "shortVideoTitle"]
        .iter()
        .find_map(|key| v.get(*key).and_then(text_of))
        .unwrap_or("?")
        .to_string();
    let author = ["ownerText", "longBylineText", "shortBylineText"]
        .iter()
        .find_map(|key| v.get(*key).and_then(text_of))
        .unwrap_or("?")
        .to_string();
    // videoRenderer/compactVideoRenderer carry lengthText directly (as runs);
    // thumbnailOverlayTimeStatusRenderer lives inside the thumbnailOverlays
    // *array* — reading it as a direct key never matched.
    let duration = ["lengthText", "thumbnailOverlayTimeStatusRenderer"]
        .iter()
        .find_map(|key| v.get(*key).and_then(text_of))
        .or_else(|| {
            v.get("thumbnailOverlays")?
                .as_array()?
                .iter()
                .find_map(|o| text_of(&o["thumbnailOverlayTimeStatusRenderer"]["text"]))
        })
        .unwrap_or("?")
        .to_string();
    Some(SearchRow {
        id,
        title,
        author,
        duration,
    })
}

/// Fetch the raw search response for a query (bootstraps the session first).
pub async fn search_response(it: &mut InnerTube, query: &str) -> Result<Value> {
    it.bootstrap("https://www.youtube.com/", Client::VisionOs)
        .await;
    it.search(Client::VisionOs, query).await
}

/// Parse the search endpoint's response into rows. `None` means the response
/// had neither the two-column nor the flat/legacy shape (schema drift).
pub fn parse_search_response(response: &Value) -> Option<Vec<SearchRow>> {
    let two_column = &response["contents"]["twoColumnSearchResultsRenderer"]["primaryContents"]["sectionListRenderer"]
        ["contents"];
    let flat = &response["contents"]["sectionListRenderer"]["contents"];
    let sections = match (two_column.as_array(), flat.as_array()) {
        (Some(arr), _) => arr,
        (None, Some(arr)) => arr,
        _ => return None,
    };
    let mut rows: Vec<SearchRow> = Vec::new();
    for section in sections {
        // 2026-10: both shapes wrap items in itemSectionRenderer; the legacy
        // flat shape carried contents directly. Try the wrapper first, then
        // the direct form, per section.
        let items = section["itemSectionRenderer"]["contents"]
            .as_array()
            .or_else(|| section["contents"].as_array());
        for item in items.map(Vec::as_slice).unwrap_or_default() {
            let renderer = [
                "videoRenderer",
                "compactVideoRenderer",
                "playlistVideoRenderer",
            ]
            .iter()
            .find_map(|key| item.get(*key).and_then(|v| v.as_object()));
            if let Some(v) = renderer
                && let Some(row) = parse_search_row(v)
            {
                rows.push(row);
            }
        }
    }
    Some(rows)
}

/// One-shot search with a fresh session: the convenience entry point for
/// embedders that do not keep a long-lived [`InnerTube`].
pub async fn search(query: &str) -> Result<Vec<SearchRow>> {
    let mut it = InnerTube::new()?;
    let response = search_response(&mut it, query).await?;
    Ok(parse_search_response(&response).unwrap_or_default())
}

/// Resolve and download the best ad-free audio for a video into
/// `<output_base>.<ext>`, returning the file path and stream metadata.
pub async fn download_best_audio(
    video_id_input: &str,
    output_base: &str,
) -> Result<DownloadedAudio> {
    let video_id = normalize_video_id(video_id_input)?;
    let mut it = InnerTube::new()?;
    let (client, result) = resolve(&mut it, &video_id, None).await?;
    if result.is_live {
        bail!(
            "'{}' is a live stream; segment-based playback is out of scope",
            result.title
        );
    }
    let stream = best_audio(&result)
        .ok_or_else(|| anyhow::anyhow!("no directly-usable audio stream found"))?;
    let path = format!("{output_base}.{}", extension_for(&stream.mime));
    let http = stream_client(client.user_agent())?;
    let mime = stream.mime.clone();
    let bitrate = stream.bitrate;
    let audio_quality = stream.audio_quality.clone();
    let bytes = download(&http, &stream.url, &path, total_size(stream)).await?;
    Ok(DownloadedAudio {
        video_id,
        title: result.title,
        path,
        mime,
        bitrate,
        audio_quality,
        bytes,
    })
}

/// One row from a music-scoped search (Songs/Videos/Albums/Artists/Playlists).
#[derive(Debug, Clone, serde::Serialize)]
pub struct SearchItem {
    /// "song" | "video" | "album" | "artist" | "playlist"
    pub kind: String,
    /// Primary id: videoId for songs/videos, playlistId for albums and
    /// playlists (VL-stripped), browseId (UC…) for artists.
    pub id: String,
    /// Album page browseId when the row carries one (MPREb…).
    #[serde(skip_serializing_if = "Option::is_none")]
    pub browse_id: Option<String>,
    pub title: String,
    pub author: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub duration: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub plays: Option<String>,
}

/// Music search scopes. Params are the base64 filter protobufs the YouTube
/// Music web client sends (constant since 2020, re-verify against the shelf
/// title in `parse_music_search` when results drift).
#[derive(Debug, Clone, Copy, PartialEq, clap::ValueEnum)]
pub enum MusicFilter {
    Songs,
    Videos,
    Albums,
    Artists,
    Playlists,
}

impl MusicFilter {
    fn params(self) -> &'static str {
        match self {
            MusicFilter::Songs => "EgWKAQIIAWoKEAkQBRAKEAMQBA==",
            MusicFilter::Videos => "EgWKAQIQAWoKEAkQChAFEAMQBA==",
            MusicFilter::Albums => "EgWKAQIYAWoKEAkQChAFEAMQBA==",
            MusicFilter::Artists => "EgWKAQIgAWoKEAkQChAFEAMQBA==",
            MusicFilter::Playlists => "EgeKAQIoAWoKEAkQChAFEAMQBA==",
        }
    }

    fn kind(self) -> &'static str {
        match self {
            MusicFilter::Songs => "song",
            MusicFilter::Videos => "video",
            MusicFilter::Albums => "album",
            MusicFilter::Artists => "artist",
            MusicFilter::Playlists => "playlist",
        }
    }

    fn shelf_title(self) -> &'static str {
        match self {
            MusicFilter::Songs => "Songs",
            MusicFilter::Videos => "Videos",
            MusicFilter::Albums => "Albums",
            MusicFilter::Artists => "Artists",
            MusicFilter::Playlists => "Playlists",
        }
    }
}

/// Music-scoped search via the YouTube Music (WEB_REMIX) client. Returns the
/// rows of the first shelf; an empty shelf title mismatch means the filter
/// params drifted — verify with `examples/probe_shapes.rs`.
pub async fn music_search(query: &str, filter: MusicFilter) -> Result<Vec<SearchItem>> {
    let it = InnerTube::new()?;
    let response = it
        .search_params(Client::WebRemix, query, Some(filter.params()))
        .await?;
    parse_music_search(&response, filter)
}

pub fn parse_music_search(response: &Value, filter: MusicFilter) -> Result<Vec<SearchItem>> {
    let shelf = find_music_shelf(response, filter)?;
    let rows = shelf["contents"]
        .as_array()
        .ok_or_else(|| anyhow::anyhow!("music shelf has no contents"))?;
    let mut items = Vec::new();
    for row in rows {
        if let Some(item) = parse_music_row(&row["musicResponsiveListItemRenderer"], filter) {
            items.push(item);
        }
    }
    Ok(items)
}

/// First musicShelfRenderer whose title matches the expected filter scope.
fn find_music_shelf<'a>(response: &'a Value, filter: MusicFilter) -> Result<&'a Value> {
    let mut found: Option<&Value> = None;
    fn walk<'a>(o: &'a Value, want: &str, found: &mut Option<&'a Value>) {
        if found.is_some() {
            return;
        }
        if let Some(shelf) = o.get("musicShelfRenderer") {
            let title = shelf["title"]["simpleText"]
                .as_str()
                .or_else(|| shelf["title"]["runs"][0]["text"].as_str())
                .unwrap_or("");
            if title == want {
                *found = Some(shelf);
                return;
            }
        }
        if let Some(obj) = o.as_object() {
            for v in obj.values() {
                walk(v, want, found);
            }
        } else if let Some(arr) = o.as_array() {
            for v in arr {
                walk(v, want, found);
            }
        }
    }
    walk(response, filter.shelf_title(), &mut found);
    found.ok_or_else(|| {
        anyhow::anyhow!(
            "no '{}' music shelf in response (filter params drifted?)",
            filter.shelf_title()
        )
    })
}

/// Pull the first text + its navigation endpoint out of a flex column.
fn flex_runs(row: &Value, index: usize) -> Vec<&Value> {
    row["flexColumns"]
        .get(index)
        .and_then(|c| c["musicResponsiveListItemFlexColumnRenderer"]["text"]["runs"].as_array())
        .map(|runs| runs.iter().collect())
        .unwrap_or_default()
}

fn run_text(run: &Value) -> &str {
    run["text"].as_str().unwrap_or("")
}

fn parse_music_row(row: &Value, filter: MusicFilter) -> Option<SearchItem> {
    let first = flex_runs(row, 0).into_iter().next()?;
    let title = run_text(first).trim().to_string();
    if title.is_empty() {
        return None;
    }
    let watch = &first["navigationEndpoint"]["watchEndpoint"];
    let browse = &first["navigationEndpoint"]["browseEndpoint"];
    let video_id = watch["videoId"].as_str().map(String::from);
    let row_browse_id = browse["browseId"]
        .as_str()
        .or_else(|| row["navigationEndpoint"]["browseEndpoint"]["browseId"].as_str())
        .map(String::from);

    // Second column: author (UC… browse), album (MPREb…), duration runs.
    let runs2 = flex_runs(row, 1);
    let mut author = String::new();
    let mut album_browse: Option<String> = None;
    let mut duration: Option<String> = None;
    for run in &runs2 {
        let text = run_text(run);
        let b = run["navigationEndpoint"]["browseEndpoint"]["browseId"]
            .as_str()
            .unwrap_or("");
        if b.starts_with("UC") && author.is_empty() {
            author = text.trim().to_string();
        } else if b.starts_with("MPREb") && album_browse.is_none() {
            album_browse = Some(b.to_string());
        }
        if duration.is_none()
            && let Some(mmss) = text.trim().split_once(':')
            && mmss.0.chars().all(|c| c.is_ascii_digit())
            && !mmss.0.is_empty()
        {
            duration = Some(text.trim().to_string());
        }
    }
    let plays = flex_runs(row, 2)
        .into_iter()
        .next()
        .map(run_text)
        .map(str::trim)
        .filter(|t| !t.is_empty())
        .map(String::from);

    let (id, browse_id) = match filter {
        MusicFilter::Songs | MusicFilter::Videos => (video_id?, None),
        MusicFilter::Albums => {
            // Album rows carry the playable album playlist in the play-button
            // overlay (OLAK5uy…); the browseId fallback is the album page
            // (MPREb…), which is not directly streamable.
            let overlay_playlist = row["overlay"]["musicItemThumbnailOverlayRenderer"]["content"]
                ["musicPlayButtonRenderer"]["playNavigationEndpoint"]["watchPlaylistEndpoint"]
                ["playlistId"]
                .as_str()
                .map(String::from);
            let playlist = overlay_playlist
                .or_else(|| {
                    row_browse_id
                        .clone()
                        .filter(|b| b.starts_with("VL") || b.starts_with("OLAK5uy"))
                })
                .map(|b| b.trim_start_matches("VL").to_string());
            (playlist?, album_browse.or(row_browse_id))
        }
        MusicFilter::Artists => (row_browse_id?, None),
        MusicFilter::Playlists => {
            let playlist = watch["playlistId"].as_str().map(String::from).or_else(|| {
                row_browse_id
                    .clone()
                    .map(|b| b.trim_start_matches("VL").to_string())
            });
            (playlist?, None)
        }
    };

    Some(SearchItem {
        kind: filter.kind().to_string(),
        id,
        browse_id,
        title,
        author,
        duration,
        plays,
    })
}

/// A browsed playlist: metadata + up to `MAX_PLAYLIST_PAGES * 20` tracks.
#[derive(Debug, Clone, serde::Serialize)]
pub struct Playlist {
    pub id: String,
    pub title: String,
    pub author: String,
    pub tracks: Vec<SearchRow>,
}

const MAX_PLAYLIST_PAGES: usize = 20;

/// Browse a playlist (accepts a bare id, a VL-prefixed browseId, an
/// OLAK5uy… album id, or a full music.youtube.com/youtube.com playlist URL).
pub async fn playlist(playlist_input: &str) -> Result<Playlist> {
    let id = normalize_playlist_id(playlist_input)?;
    let it = InnerTube::new()?;
    let mut all: Vec<SearchRow> = Vec::new();
    let mut title = String::new();
    let mut author = String::new();
    let mut continuation: Option<String> = Some(id.clone());
    let mut first = true;
    for _ in 0..MAX_PLAYLIST_PAGES {
        let Some(token) = continuation else { break };
        let body = if first {
            json!({ "browseId": format!("VL{token}") })
        } else {
            json!({ "continuation": token })
        };
        first = false;
        let response = it.browse(Client::WebRemix, body).await?;
        if title.is_empty() {
            if let Some(h) = find_renderer(&response, "playlistHeaderRenderer") {
                title = text_of(&h["title"]).unwrap_or("").to_string();
                author = text_of(&h["ownerText"]).unwrap_or("").to_string();
            }
        }
        let mut page_continuation = None;
        for row in walk_renderers(&response, "playlistVideoRenderer") {
            if let Some(track) = parse_playlist_video(row) {
                all.push(track);
            }
        }
        for cont in walk_renderers(&response, "continuationItemRenderer") {
            if let Some(t) = cont["continuationEndpoint"]["continuationCommand"]["token"].as_str() {
                page_continuation = Some(t.to_string());
            }
        }
        continuation = page_continuation;
        if continuation.is_none() {
            break;
        }
    }
    if all.is_empty() {
        anyhow::bail!("playlist {id}: no tracks parsed (empty or private?)");
    }
    Ok(Playlist {
        id,
        title,
        author,
        tracks: all,
    })
}

/// Accepts PL/OLAK5uy/RD/UU/LL ids, VL-prefixed browse ids and playlist URLs.
pub fn normalize_playlist_id(input: &str) -> Result<String> {
    let s = input.trim();
    let from_query = s.split(['?', '&']).find_map(|p| p.strip_prefix("list="));
    let candidate = from_query.unwrap_or(s).trim_start_matches("VL");
    if candidate.is_empty() {
        bail!("'{input}' is not a playlist id or URL")
    }
    Ok(candidate.to_string())
}

/// An artist page: the display name plus the albums/singles shelves, each
/// browsable through [`playlist`].
#[derive(Debug, Clone, serde::Serialize)]
pub struct ArtistPage {
    pub browse_id: String,
    pub name: String,
    /// Top songs from the artist carousel (videoId-bearing rows).
    pub songs: Vec<SearchRow>,
    /// (title, playlist_id) — OLAK5uy/VL ids stripped of any prefix, feed
    /// into [`playlist`].
    pub albums: Vec<(String, String)>,
}

pub async fn artist(browse_id: &str) -> Result<ArtistPage> {
    let browse_id = browse_id.trim_start_matches("VL").to_string();
    anyhow::ensure!(
        browse_id.starts_with("UC"),
        "not an artist browseId: {browse_id}"
    );
    let it = InnerTube::new()?;
    let response = it
        .browse(Client::WebRemix, json!({ "browseId": browse_id }))
        .await?;

    // Music artist page: immersive header + carousels (top songs, albums…).
    let name = find_renderer(&response, "musicImmersiveHeaderRenderer")
        .and_then(|h| text_of(&h["title"]).map(String::from))
        .or_else(|| {
            find_renderer(&response, "c4TabbedHeaderRenderer")
                .and_then(|h| text_of(&h["title"]).map(String::from))
        })
        .unwrap_or_default();

    let mut songs: Vec<SearchRow> = Vec::new();
    for row in walk_renderers(&response, "musicResponsiveListItemRenderer") {
        let video_id = row["playlistItemData"]["videoId"].as_str().or_else(|| {
            row["flexColumns"][0]["musicResponsiveListItemFlexColumnRenderer"]["text"]["runs"]
                    [0]["navigationEndpoint"]["watchEndpoint"]["videoId"]
                    .as_str()
        });
        let Some(id) = video_id else { continue };
        let runs0 =
            &row["flexColumns"][0]["musicResponsiveListItemFlexColumnRenderer"]["text"]["runs"];
        let title = runs0[0]["text"].as_str().unwrap_or("").to_string();
        if title.is_empty() || songs.iter().any(|s| s.id == id) {
            continue;
        }
        let runs1 =
            &row["flexColumns"][1]["musicResponsiveListItemFlexColumnRenderer"]["text"]["runs"];
        let author = runs1[0]["text"].as_str().unwrap_or("").to_string();
        let duration = (0..runs1.as_array().map(Vec::len).unwrap_or(0))
            .filter_map(|i| runs1[i]["text"].as_str())
            .find(|t| {
                let Some((m, _)) = t.trim().split_once(':') else {
                    return false;
                };
                !m.is_empty() && m.chars().all(|c| c.is_ascii_digit())
            })
            .unwrap_or("?")
            .to_string();
        if songs.len() < 10 {
            songs.push(SearchRow {
                id: id.to_string(),
                title,
                author,
                duration,
            });
        }
    }

    let mut albums: Vec<(String, String)> = Vec::new();
    for row in walk_renderers(&response, "musicTwoRowItemRenderer") {
        let nav = &row["navigationEndpoint"];
        let playlist = nav["watchPlaylistEndpoint"]["playlistId"]
            .as_str()
            .map(String::from)
            .or_else(|| {
                let params = nav["browseEndpoint"]["params"].as_str()?;
                let decoded = base64_decode_lenient(params)?;
                let needle = b"OLAK5uy_";
                let pos = decoded.windows(needle.len()).position(|w| w == needle)?;
                Some(
                    String::from_utf8_lossy(&decoded[pos..pos + 33 + 8])
                        .chars()
                        .take_while(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
                        .collect::<String>(),
                )
            })
            .map(|id| id.trim_start_matches("VL").to_string());
        let title = row["title"]["runs"][0]["text"]
            .as_str()
            .unwrap_or("")
            .to_string();
        let Some(playlist) = playlist else { continue };
        if !title.is_empty() && !albums.iter().any(|(_, i)| i == &playlist) {
            albums.push((title, playlist));
        }
    }

    // Older web-ish artist variant: albums as compact playlists.
    for row in walk_renderers(&response, "compactPlaylistRenderer") {
        let title = text_of(&row["title"]).unwrap_or("").to_string();
        let Some(id) = row["navigationEndpoint"]["browseEndpoint"]["browseId"]
            .as_str()
            .map(|b| b.trim_start_matches("VL").to_string())
        else {
            continue;
        };
        if !title.is_empty() && !albums.iter().any(|(_, i)| i == &id) {
            albums.push((title, id));
        }
    }

    if name.is_empty() || (songs.is_empty() && albums.is_empty()) {
        anyhow::bail!("artist page for {browse_id} parsed to nothing (shape drift?)");
    }
    Ok(ArtistPage {
        browse_id,
        name,
        songs,
        albums,
    })
}

/// Minimal lenient base64 (standard alphabet); non-alphabet chars are
/// skipped and padding is not required. Enough for InnerTube params blobs.
fn base64_decode_lenient(input: &str) -> Option<Vec<u8>> {
    fn val(b: u8) -> Option<u32> {
        match b {
            b'A'..=b'Z' => Some((b - b'A') as u32),
            b'a'..=b'z' => Some((b - b'a') as u32 + 26),
            b'0'..=b'9' => Some((b - b'0') as u32 + 52),
            b'+' => Some(62),
            b'/' => Some(63),
            _ => None,
        }
    }
    let bytes: Vec<u8> = input
        .bytes()
        .filter(|b| val(*b).is_some() || *b == b'=')
        .collect();
    let mut out = Vec::with_capacity(bytes.len() / 4 * 3);
    for chunk in bytes.chunks(4) {
        let mut acc: u32 = 0;
        let mut n = 0;
        for &b in chunk {
            if b == b'=' {
                break;
            }
            acc = (acc << 6) | val(b)?;
            n += 1;
        }
        if n < 2 {
            return None;
        }
        out.push((acc >> 16) as u8);
        if n > 2 {
            out.push((acc >> 8) as u8);
        }
        if n > 3 {
            out.push(acc as u8);
        }
    }
    Some(out)
}

// ---- shared response walking helpers ----

fn find_renderer<'a>(response: &'a Value, name: &str) -> Option<&'a Value> {
    if let Some(obj) = response.as_object() {
        if let Some(v) = obj.get(name) {
            return Some(v);
        }
        for v in obj.values() {
            if let Some(found) = find_renderer(v, name) {
                return Some(found);
            }
        }
    } else if let Some(arr) = response.as_array() {
        for v in arr {
            if let Some(found) = find_renderer(v, name) {
                return Some(found);
            }
        }
    }
    None
}

fn walk_renderers<'a>(response: &'a Value, name: &str) -> Vec<&'a Value> {
    let mut out = Vec::new();
    fn walk<'a>(o: &'a Value, name: &str, out: &mut Vec<&'a Value>) {
        if let Some(obj) = o.as_object() {
            if let Some(v) = obj.get(name) {
                out.push(v);
            }
            for v in obj.values() {
                walk(v, name, out);
            }
        } else if let Some(arr) = o.as_array() {
            for v in arr {
                walk(v, name, out);
            }
        }
    }
    walk(response, name, &mut out);
    out
}

/// playlistVideoRenderer → track row (same renderer family as search rows).
fn parse_playlist_video(row: &Value) -> Option<SearchRow> {
    let id = row["videoId"].as_str()?.to_string();
    if id.is_empty() {
        return None;
    }
    Some(SearchRow {
        id,
        title: text_of(&row["title"]).unwrap_or("?").to_string(),
        author: text_of(&row["shortBylineText"])
            .or_else(|| text_of(&row["longBylineText"]))
            .or_else(|| text_of(&row["ownerText"]))
            .unwrap_or("?")
            .to_string(),
        duration: text_of(&row["lengthText"]).unwrap_or("?").to_string(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn normalizes_video_ids() {
        assert_eq!(normalize_video_id("dQw4w9WgXcQ").unwrap(), "dQw4w9WgXcQ");
        assert_eq!(
            normalize_video_id("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1s").unwrap(),
            "dQw4w9WgXcQ"
        );
        assert_eq!(
            normalize_video_id("https://youtu.be/dQw4w9WgXcQ?si=x").unwrap(),
            "dQw4w9WgXcQ"
        );
        assert_eq!(
            normalize_video_id("https://www.youtube.com/shorts/dQw4w9WgXcQ").unwrap(),
            "dQw4w9WgXcQ"
        );
        assert!(normalize_video_id("not a video").is_err());
        assert!(normalize_video_id("https://example.com/watch?v=short").is_err());
    }

    #[test]
    fn normalizes_playlist_ids() {
        assert_eq!(normalize_playlist_id("PLabc123").unwrap(), "PLabc123");
        assert_eq!(normalize_playlist_id("VLPLabc123").unwrap(), "PLabc123");
        assert_eq!(
            normalize_playlist_id("https://music.youtube.com/playlist?list=OLAK5uy_abc").unwrap(),
            "OLAK5uy_abc"
        );
        assert_eq!(
            normalize_playlist_id("https://youtube.com/watch?v=x&list=PLxyz&si=1").unwrap(),
            "PLxyz"
        );
        assert!(normalize_playlist_id("").is_err());
    }

    #[test]
    fn parses_music_row_columns() {
        let row = json!({
            "flexColumns": [
                {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [
                    {"text": "One More Time", "navigationEndpoint": {"watchEndpoint": {"videoId": "FGBhQbmPwH8", "playlistId": "RDAMVMFGBhQbmPwH8"}}}
                ]}}},
                {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [
                    {"text": "Daft Punk", "navigationEndpoint": {"browseEndpoint": {"browseId": "UCRr1xG_2WIDs18a6cIiCxeA"}}},
                    {"text": " • "},
                    {"text": "Discovery", "navigationEndpoint": {"browseEndpoint": {"browseId": "MPREb_abc"}}},
                    {"text": " • "},
                    {"text": "5:21"}
                ]}}},
                {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "1.2B plays"}]}}}
            ],
            "overlay": {"musicItemThumbnailOverlayRenderer": {"content": {"musicPlayButtonRenderer": {
                "playNavigationEndpoint": {"watchPlaylistEndpoint": {"playlistId": "OLAK5uy_album"}}
            }}}}
        });
        let song = parse_music_row(&row, MusicFilter::Songs).unwrap();
        assert_eq!(song.id, "FGBhQbmPwH8");
        assert_eq!(song.title, "One More Time");
        assert_eq!(song.author, "Daft Punk");
        assert_eq!(song.duration.as_deref(), Some("5:21"));
        assert_eq!(song.plays.as_deref(), Some("1.2B plays"));
        let album = parse_music_row(&row, MusicFilter::Albums).unwrap();
        assert_eq!(album.id, "OLAK5uy_album"); // play-button overlay playlistId
    }

    #[test]
    fn parses_playlist_video_rows() {
        let row = json!({
            "videoId": "FGBhQbmPwH8",
            "title": {"runs": [{"text": "One More Time"}]},
            "shortBylineText": {"runs": [{"text": "Daft Punk"}]},
            "lengthText": {"simpleText": "5:21"}
        });
        let t = parse_playlist_video(&row).unwrap();
        assert_eq!(t.id, "FGBhQbmPwH8");
        assert_eq!(t.title, "One More Time");
        assert_eq!(t.duration, "5:21");
    }

    #[test]
    fn parses_two_column_search_response() {
        let response = json!({
            "contents": {
                "twoColumnSearchResultsRenderer": {
                    "primaryContents": {
                        "sectionListRenderer": {
                            "contents": [{
                                "itemSectionRenderer": {
                                    "contents": [{
                                        "videoRenderer": {
                                            "videoId": "dQw4w9WgXcQ",
                                            "title": {"runs": [{"text": "Never Gonna Give You Up"}]},
                                            "ownerText": {"runs": [{"text": "Rick Astley"}]},
                                            "lengthText": {"simpleText": "3:33"}
                                        }
                                    }]
                                }
                            }]
                        }
                    }
                }
            }
        });
        let rows = parse_search_response(&response).expect("shape should parse");
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0].id, "dQw4w9WgXcQ");
        assert_eq!(rows[0].title, "Never Gonna Give You Up");
        assert_eq!(rows[0].author, "Rick Astley");
        assert_eq!(rows[0].duration, "3:33");
    }

    #[test]
    fn unknown_search_shape_is_none() {
        assert!(parse_search_response(&json!({})).is_none());
    }
}

/// The `manifest` JSON contract shared by the `yt-extract manifest` CLI and
/// the in-process Flutter bridge. `video_id` accepts a bare id, watch URL,
/// shorts/embed/live link or `youtu.be` link.
///
/// `probe` runs one ranged GET per audio stream to fill `fetchable`. Embedders
/// that only need the stream rows (and re-validate while playing) can pass
/// `false`; `fetchable` then reports `true` without a network check.
pub async fn manifest_value(
    it: &mut InnerTube,
    video_id: &str,
    pinned: Option<Client>,
    probe: bool,
) -> Result<Value> {
    let video_id = normalize_video_id(video_id)?;
    let (client, result) = resolve(it, &video_id, pinned).await?;
    let fetchable: Vec<bool> = if probe {
        let http = stream_client(client.user_agent())?;
        join_all(result.streams.iter().map(|s| probe_url(&http, &s.url))).await
    } else {
        vec![true; result.streams.len()]
    };
    let streams: Vec<Value> = result
        .streams
        .iter()
        .zip(fetchable)
        .map(|(s, fetchable)| {
            json!({
                "itag": s.itag,
                "mime": s.mime,
                "bitrate": s.bitrate,
                "audioQuality": s.audio_quality,
                "contentLength": s.content_length,
                "audioTrack": s.is_default_track,
                "audioTrackId": s.audio_track_id,
                "isDrc": s.is_drc,
                "throttledN": s.throttled_n,
                "needsDecipher": s.needs_decipher,
                "fetchable": fetchable,
                "url": s.url,
            })
        })
        .collect();
    let video_streams: Vec<Value> = result
        .video_streams
        .iter()
        .map(|v| {
            json!({
                "itag": v.itag,
                "mime": v.mime,
                "bitrate": v.bitrate,
                "width": v.width,
                "height": v.height,
                "fps": v.fps,
                "videoCodec": v.video_codec,
                "audioCodec": v.audio_codec,
                "hasVideo": v.has_video,
                "hasAudio": v.has_audio,
                "muxed": v.muxed,
                "isStillCover": v.is_still_cover(),
                "contentLength": v.content_length,
                "throttledN": v.throttled_n,
                "needsDecipher": v.needs_decipher,
                "url": v.url,
            })
        })
        .collect();
    Ok(json!({
        "videoId": video_id,
        "title": result.title,
        "isLive": result.is_live,
        "client": client.label(),
        "streams": streams,
        "videoStreams": video_streams,
    }))
}

/// `search` rows as JSON (the `search --json` contract). `None` means the
/// response had neither known shape (schema drift); the caller decides
/// whether that is an error or an empty result.
pub async fn search_rows(it: &mut InnerTube, query: &str) -> Result<Option<Vec<SearchRow>>> {
    let response = search_response(it, query).await?;
    Ok(parse_search_response(&response))
}
