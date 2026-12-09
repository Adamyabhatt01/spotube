use serde_json::Value;

#[derive(Debug, Clone)]
pub struct AudioStream {
    pub itag: u32,
    pub url: String,
    pub mime: String,
    pub bitrate: u64,
    pub audio_quality: String,
    pub needs_decipher: bool,
    pub throttled_n: bool,
    /// format.contentLength — googlevideo serves exactly this many bytes.
    pub content_length: Option<u64>,
    /// audioTrack.audioIsDefault; None when the manifest carries no track info.
    pub is_default_track: Option<bool>,
    /// audioTrack.id — distinguishes same-itag dub/original variants.
    pub audio_track_id: Option<String>,
    pub is_drc: bool,
}

/// One video-bearing format row. `muxed` formats carry embedded audio
/// (`has_audio`); adaptive `adaptiveFormats` video-only rows need a separate
/// `AudioStream`. Still-cover uploads (square, tiny) can be detected with
/// `is_still_cover`.
#[derive(Debug, Clone)]
pub struct VideoStream {
    pub itag: u32,
    pub url: String,
    pub mime: String,
    pub bitrate: u64,
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub fps: Option<u32>,
    pub video_codec: Option<String>,
    pub audio_codec: Option<String>,
    pub has_video: bool,
    pub has_audio: bool,
    /// progressive `formats` row (muxed audio+video) vs adaptive video-only
    pub muxed: bool,
    pub content_length: Option<u64>,
    pub needs_decipher: bool,
    pub throttled_n: bool,
}

impl VideoStream {
    /// Square + tiny => a still image, not footage.
    pub fn is_still_cover(&self) -> bool {
        match (self.width, self.height) {
            (Some(w), Some(h)) => w == h && h <= 360,
            _ => false,
        }
    }
}

#[derive(Debug)]
pub struct PlayerResult {
    pub status: String,
    pub reason: String,
    /// audio-only + audio-bearing rows for audio playback (unchanged contract)
    pub streams: Vec<AudioStream>,
    /// every video-bearing format (muxed + video-only); audio-only excluded
    pub video_streams: Vec<VideoStream>,
    pub title: String,
    pub is_live: bool,
}

/// The ad-bearing arrays (`adFormats`, `adSlots`, sponsor markers) are never
/// read; only `adaptiveFormats`/`formats` enter here, and anything explicitly
/// role-marked as an ad by the manifest itself is dropped too. Exact role
/// names only — a substring test on "ad" would also match legitimate roles.
fn is_advertised(fmt: &Value) -> bool {
    fmt["contentRole"]["contentRoles"]
        .as_array()
        .map(|roles| {
            roles.iter().any(|r| {
                let up = r.as_str().unwrap_or_default().to_ascii_uppercase();
                up == "CONTENT_ROLE_ADS" || up.ends_with("_ADS")
            })
        })
        .unwrap_or(false)
}

fn parse_stream(fmt: &Value) -> Option<AudioStream> {
    let url = fmt["url"].as_str()?;
    let mime = fmt["mimeType"].as_str()?.to_string();
    if !mime.contains("audio") {
        return None;
    }
    Some(AudioStream {
        itag: fmt["itag"].as_u64()? as u32,
        url: url.to_string(),
        mime,
        bitrate: fmt["bitrate"].as_u64().unwrap_or(0),
        audio_quality: fmt["audioQuality"]
            .as_str()
            .unwrap_or("AUDIO_QUALITY_LOW")
            .to_string(),
        needs_decipher: fmt["signatureCipher"].is_string() || fmt["s"].is_string(),
        throttled_n: url.split(['?', '&']).any(|param| param.starts_with("n=")),
        content_length: fmt["contentLength"].as_str().and_then(|s| s.parse().ok()),
        is_default_track: fmt["audioTrack"]["audioIsDefault"].as_bool(),
        audio_track_id: fmt["audioTrack"]["id"].as_str().map(str::to_string),
        is_drc: fmt["isDrc"].as_bool().unwrap_or(false),
    })
}

pub fn parse_player(response: &Value) -> PlayerResult {
    let playability = &response["playabilityStatus"];
    let status = playability["status"]
        .as_str()
        .unwrap_or("UNKNOWN")
        .to_string();
    let reason = playability["reason"]
        .as_str()
        .unwrap_or_default()
        .to_string();
    let title = response["videoDetails"]["title"]
        .as_str()
        .unwrap_or_default()
        .to_string();
    let is_live = response["videoDetails"]["isLiveContent"]
        .as_bool()
        .unwrap_or(false);

    let mut streams = Vec::new();
    let mut video_streams = Vec::new();
    for arr in ["adaptiveFormats", "formats"] {
        if let Some(fmts) = response["streamingData"][arr].as_array() {
            for fmt in fmts {
                if is_advertised(fmt) {
                    continue;
                }
                if let Some(s) = parse_stream(fmt) {
                    streams.push(s);
                }
                if let Some(v) = parse_video(fmt, arr == "formats") {
                    video_streams.push(v);
                }
            }
        }
    }
    use std::cmp::Reverse;
    streams.sort_by_key(|s| Reverse(s.bitrate));
    // Dedup by stream *identity*, not itag alone: manifests legitimately
    // carry same-itag variants for different language tracks or DRC levels,
    // and collapsing them here would hide the choice best_audio is supposed
    // to make. Keeping the first (highest-bitrate) entry per identity.
    let mut seen = std::collections::HashSet::new();
    streams.retain(|s| seen.insert((s.itag, s.audio_track_id.clone(), s.is_drc)));

    // Same identity dedup for video; sort best picture first.
    video_streams.sort_by_key(|v| Reverse(picture_score(v)));
    let mut vseen = std::collections::HashSet::new();
    video_streams.retain(|v| vseen.insert((v.itag, v.muxed)));

    PlayerResult {
        status,
        reason,
        streams,
        video_streams,
        title,
        is_live,
    }
}

fn picture_score(v: &VideoStream) -> u64 {
    (v.height.unwrap_or(0) as u64) * 1_000_000 + (v.width.unwrap_or(0) as u64) * 1_000 + v.bitrate
}

/// Parse a video-bearing format. `None` for audio-only or unplayable rows.
fn parse_video(fmt: &Value, progressive_formats: bool) -> Option<VideoStream> {
    let url = fmt["url"].as_str()?;
    let mime = fmt["mimeType"].as_str()?.to_string();
    if !mime.starts_with("video/") {
        return None;
    }
    let needs_decipher = fmt["signatureCipher"].is_string() || fmt["s"].is_string();
    let throttled_n = url.split(['?', '&']).any(|param| param.starts_with("n="));
    let (video_codec, audio_codec) = codecs(&mime);
    let has_audio = fmt["audioChannels"]
        .as_u64()
        .map(|n| n > 0)
        .unwrap_or(false)
        || fmt["audioQuality"].is_string()
        || audio_codec.is_some();
    Some(VideoStream {
        itag: fmt["itag"].as_u64().unwrap_or(0) as u32,
        url: url.to_string(),
        mime,
        bitrate: fmt["bitrate"].as_u64().unwrap_or(0),
        width: fmt["width"].as_u64().map(|n| n as u32),
        height: fmt["height"].as_u64().map(|n| n as u32),
        fps: fmt["fps"].as_u64().map(|n| n as u32),
        video_codec,
        audio_codec,
        has_video: true,
        has_audio,
        // `formats` rows are progressive/muxed; adaptive video is video-only.
        muxed: progressive_formats && has_audio,
        content_length: fmt["contentLength"].as_str().and_then(|s| s.parse().ok()),
        needs_decipher,
        throttled_n,
    })
}

fn codecs(mime: &str) -> (Option<String>, Option<String>) {
    let inner = mime
        .split("codecs=\"")
        .nth(1)
        .and_then(|rest| rest.split('\"').next())
        .unwrap_or_default()
        .to_string();
    let mut parts = inner.split(',').map(|c| c.trim().to_string());
    let video = parts.next().filter(|c| !c.is_empty());
    let audio = parts.next().filter(|c| !c.is_empty()).or_else(|| {
        if inner.contains("mp4a") || inner.contains("opus") || inner.contains("vorbis") {
            Some(inner.clone())
        } else {
            None
        }
    });
    (video, audio)
}

/// Best directly-usable video row: non-deciphered, highest picture, muxed
/// first as tie-break. Still-cover rows are skipped.
pub fn best_video(result: &PlayerResult) -> Option<&VideoStream> {
    result
        .video_streams
        .iter()
        .filter(|v| !v.needs_decipher && !v.is_still_cover())
        .max_by_key(|v| {
            let tier = if v.muxed { 1 } else { 0 };
            (picture_score(v), tier)
        })
}

/// Best directly-usable *muxed* (audio+video) row, else `None`.
pub fn best_muxed_video(result: &PlayerResult) -> Option<&VideoStream> {
    result
        .video_streams
        .iter()
        .filter(|v| !v.needs_decipher && v.has_audio && !v.is_still_cover())
        .max_by_key(|v| picture_score(v))
}

pub fn total_video_size(stream: &VideoStream) -> Option<u64> {
    if let Some(len) = stream.content_length {
        return Some(len);
    }
    stream
        .url
        .split(['&', '?'])
        .find_map(|p| p.strip_prefix("clen="))?
        .parse()
        .ok()
}

pub fn video_extension_for(mime: &str) -> &'static str {
    if mime.contains("webm") {
        "webm"
    } else if mime.contains("mp4") {
        "mp4"
    } else {
        "video"
    }
}

/// Stream tiering, most significant first:
/// 1. default language track beats dubs (audioTrack.audioIsDefault); when no
///    manifest carries track info every stream ties and this is inert.
/// 2. non-throttled beats throttled (`n=` in the URL): this crate has no JS
///    interpreter to solve the n challenge, so a throttled URL may buffer
///    long before it plays.
/// 3. non-DRC beats DRC: dynamic range compression is a lossy pre-process,
///    not an extra quality level.
/// 4. Opus/WebM beats AAC — better quality per bit, and the container our
///    players decode without extra negotiation.
/// 5. bitrate.
pub fn best_audio(result: &PlayerResult) -> Option<&AudioStream> {
    result
        .streams
        .iter()
        .filter(|s| !s.needs_decipher)
        .max_by_key(|s| {
            let default_tier = match s.is_default_track {
                Some(true) => 2,
                None => 1,
                Some(false) => 0,
            };
            let unthrottled_tier = u8::from(!s.throttled_n);
            let non_drc_tier = u8::from(!s.is_drc);
            let codec_tier = if s.mime.contains("opus") || s.mime.contains("webm") {
                1
            } else {
                0
            };
            (
                default_tier,
                unthrottled_tier,
                non_drc_tier,
                codec_tier,
                s.bitrate,
            )
        })
}

pub fn total_size(stream: &AudioStream) -> Option<u64> {
    if let Some(len) = stream.content_length {
        return Some(len);
    }
    // Fallback for manifests that omit contentLength: googlevideo appends the
    // exact byte count of the served representation as clen= in the URL.
    // Parameters continue after '?' as well as '&', so split on both.
    stream
        .url
        .split(['&', '?'])
        .find_map(|p| p.strip_prefix("clen="))?
        .parse()
        .ok()
}

pub fn extension_for(mime: &str) -> &'static str {
    if mime.contains("opus") || mime.contains("webm") {
        "webm"
    } else if mime.contains("mp4") {
        "m4a"
    } else {
        "audio"
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn fmt_json(itag: u32, bitrate: u32, extra: serde_json::Value) -> serde_json::Value {
        let mut f = json!({
            "itag": itag,
            "url": format!("https://googlevideo.example/{itag}?sq=ok"),
            "mimeType": "audio/webm; codecs=\"opus\"",
            "bitrate": bitrate,
        });
        if let serde_json::Value::Object(map) = extra {
            f.as_object_mut().unwrap().extend(map);
        }
        f
    }

    fn player(formats: Vec<serde_json::Value>) -> serde_json::Value {
        json!({
            "playabilityStatus": {"status": "OK"},
            "videoDetails": {"title": "t"},
            "streamingData": {"formats": [], "adaptiveFormats": formats},
        })
    }

    #[test]
    fn same_itag_variants_survive_dedup_for_the_track_preference() {
        // A/best_audio regression: dedup by itag alone kept whichever copy
        // had the higher bitrate, hiding the default-track choice.
        let p = parse_player(&player(vec![
            fmt_json(
                251,
                140_000,
                json!({"audioTrack": {"id": "dub", "audioIsDefault": false}}),
            ),
            fmt_json(
                251,
                130_000,
                json!({"audioTrack": {"id": "orig", "audioIsDefault": true}}),
            ),
            fmt_json(251, 128_000, json!({"isDrc": true})),
        ]));
        assert_eq!(p.streams.len(), 3, "distinct variants must not collapse");
        // Default track wins over the higher-bitrate dub...
        assert_eq!(best_audio(&p).unwrap().is_default_track, Some(true));
    }

    #[test]
    fn exact_dups_dedup_keeping_highest_bitrate() {
        let p = parse_player(&player(vec![
            fmt_json(140, 128_000, json!({})),
            fmt_json(140, 128_000, json!({})),
        ]));
        assert_eq!(p.streams.len(), 1);
    }

    #[test]
    fn ad_roles_drop_only_exact_ad_roles() {
        let p = parse_player(&player(vec![
            fmt_json(
                251,
                130_000,
                json!({"contentRole": {"contentRoles": ["CONTENT_ROLE_ADS"]}}),
            ),
            fmt_json(
                140,
                128_000,
                json!({"contentRole": {"contentRoles": ["CONTENT_ROLE_UNPLUGGED"]}}),
            ),
        ]));
        assert_eq!(p.streams.len(), 1);
        assert_eq!(p.streams[0].itag, 140);
    }

    #[test]
    fn total_size_prefers_content_length_then_clen_in_any_query_slot() {
        let mut s = fmt_json(251, 130_000, json!({}));
        s["contentLength"] = json!("999");
        let st = parse_stream(&s).unwrap();
        assert_eq!(total_size(&st), Some(999));

        s["contentLength"] = json!(null);
        s["url"] = json!("https://gv/x?clen=12&foo=1");
        let st = parse_stream(&s).unwrap();
        assert_eq!(total_size(&st), Some(12), "clen as first param must parse");
    }

    #[test]
    fn video_streams_parsed_muxed_and_video_only() {
        let p = parse_player(&json!({
            "playabilityStatus": {"status": "OK"},
            "videoDetails": {"title": "t"},
            "streamingData": {
                "formats": [json!({
                    "itag": 18, "url": "https://gv/18", "mimeType": "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"",
                    "bitrate": 500000, "width": 640, "height": 360, "audioChannels": 2, "audioQuality": "AUDIO_QUALITY_LOW",
                })],
                "adaptiveFormats": [
                    json!({
                        "itag": 137, "url": "https://gv/137", "mimeType": "video/mp4; codecs=\"avc1.640028\"",
                        "bitrate": 4_000_000, "width": 1920, "height": 1080, "fps": 30,
                    }),
                    json!({"itag": 140, "url": "https://gv/140", "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"", "bitrate": 128000}),
                    json!({"itag": 251, "url": "https://gv/251", "mimeType": "audio/webm; codecs=\"opus\"", "bitrate": 130000}),
                ],
            },
        }));
        assert_eq!(p.video_streams.len(), 2, "audio-only excluded");
        assert_eq!(p.streams.len(), 2);
        let v18 = p.video_streams.iter().find(|v| v.itag == 18).unwrap();
        assert!(v18.has_audio && v18.muxed);
        let v137 = p.video_streams.iter().find(|v| v.itag == 137).unwrap();
        assert!(!v137.has_audio && !v137.muxed && !v137.is_still_cover());
        // best picture first
        assert_eq!(p.video_streams[0].itag, 137);
        assert_eq!(best_video(&p).unwrap().itag, 137);
        assert_eq!(best_muxed_video(&p).unwrap().itag, 18);
    }

    #[test]
    fn still_cover_video_is_flagged() {
        let p = parse_player(&player(vec![json!({
            "itag": 18, "url": "https://gv/18", "mimeType": "video/mp4", "bitrate": 500000,
            "width": 360, "height": 360, "audioChannels": 2,
        })]));
        assert!(p.video_streams[0].is_still_cover());
        assert!(best_video(&p).is_none(), "still-cover is not footage");
    }

    #[test]
    fn decipherable_streams_are_never_selected() {
        let p = parse_player(&player(vec![
            fmt_json(251, 999_000, json!({"signatureCipher": "sig=abc"})),
            fmt_json(140, 128_000, json!({})),
        ]));
        assert_eq!(best_audio(&p).unwrap().itag, 140);
    }

    #[test]
    fn best_audio_prefers_unthrottled_over_higher_bitrate() {
        // The n param throttles the CDN response and nothing here can solve
        // the challenge: a slower URL is worth less than its bitrate.
        let mut throttled = fmt_json(251, 256_000, json!({}));
        throttled["url"] = json!("https://gv/251?n=challenge");
        let p = parse_player(&player(vec![throttled, fmt_json(140, 128_000, json!({}))]));
        assert_eq!(best_audio(&p).unwrap().itag, 140);
    }

    #[test]
    fn best_audio_prefers_non_drc_at_equal_track() {
        let p = parse_player(&player(vec![
            fmt_json(251, 256_000, json!({"isDrc": true})),
            fmt_json(251, 128_000, json!({})),
        ]));
        // Same itag but distinct identity (DRC is part of dedup), so the DRC
        // row is still a candidate and only the tiering rejects it.
        assert!(!best_audio(&p).unwrap().is_drc);
    }

    #[test]
    fn best_audio_default_track_outranks_every_quality_tier() {
        let p = parse_player(&player(vec![
            fmt_json(
                251,
                256_000,
                json!({"audioTrack": {"id": "dub", "audioIsDefault": false}}),
            ),
            fmt_json(
                140,
                64_000,
                json!({"audioTrack": {"id": "orig", "audioIsDefault": true}}),
            ),
        ]));
        assert_eq!(best_audio(&p).unwrap().audio_track_id.as_deref(), Some("orig"));
    }
}
