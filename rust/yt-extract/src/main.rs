use anyhow::{Context, Result, bail};
use clap::{Parser, Subcommand};
use yt_extract::Client;
use yt_extract::engine::{download, normalize_video_id, resolve, stream_client};
use yt_extract::{
    InnerTube, best_audio, best_muxed_video, best_video, extension_for, total_size,
    total_video_size, video_extension_for,
};

#[derive(Parser)]
#[command(
    name = "yt-extract",
    about = "Lightweight in-process YouTube audio extractor"
)]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Resolve stream manifests for a video across the client ladder
    Manifest {
        video_id: String,
        /// Pin a single client identity instead of walking the ladder
        #[arg(short, long)]
        client: Option<Client>,
    },
    /// Download the best ad-free audio stream to a file
    Audio {
        video_id: String,
        #[arg(short, long, default_value = "out")]
        output: String,
        #[arg(short, long)]
        client: Option<Client>,
    },
    /// Download the best video stream to a file (muxed preferred; a separate
    /// audio stream is NOT merged unless `--muxed-only`, then no file without
    /// an embedded-audio row)
    Video {
        video_id: String,
        #[arg(short, long, default_value = "out")]
        output: String,
        #[arg(short, long)]
        client: Option<Client>,
        /// Only accept a progressive muxed (audio+video) row; don't download
        /// a silent video-only stream.
        #[arg(long)]
        muxed_only: bool,
    },
    /// Stream the best ad-free audio and play it through mpv or ffplay
    Play {
        video_id: String,
        #[arg(short, long)]
        client: Option<Client>,
    },
    /// Search YouTube and print candidate tracks
    Search {
        query: String,
        #[arg(long)]
        json: bool,
    },
    /// Music-scoped search (YouTube Music filters: songs/videos/…)
    Music {
        query: String,
        #[arg(short, long, value_enum)]
        filter: yt_extract::engine::MusicFilter,
        #[arg(short, long)]
        json: bool,
    },
    /// Browse a playlist (id or URL) and print its tracks
    Playlist {
        playlist: String,
        #[arg(short, long)]
        json: bool,
    },
    /// Browse an artist page: top songs + albums
    Artist {
        browse_id: String,
        #[arg(short, long)]
        json: bool,
    },
}

/// Hand the downloaded file to the first available CLI player and wait for
/// it to finish, so Ctrl-C in the terminal stops playback, not the tool.
fn play_file(path: &str) -> Result<()> {
    let players = [
        ("mpv", vec!["--no-video", "--really-quiet"]),
        ("ffplay", vec!["-nodisp", "-autoexit", "-loglevel", "quiet"]),
    ];
    for (bin, args) in players {
        if which(bin).is_none() {
            continue;
        }
        let status = std::process::Command::new(bin)
            .args(args)
            .arg(path)
            .status()
            .with_context(|| format!("spawning {bin}"))?;
        return match status.code() {
            Some(0) => Ok(()),
            other => bail!("{bin} exited with status {other:?}"),
        };
    }
    bail!("no player found (install mpv or ffmpeg/ffplay); file kept at {path}")
}

fn which(bin: &str) -> Option<std::path::PathBuf> {
    std::env::split_paths(&std::env::var_os("PATH")?)
        .map(|dir| dir.join(bin))
        .find(|p| p.is_file())
}

#[tokio::main]
async fn main() -> Result<()> {
    let cli = Cli::parse();
    let mut it = InnerTube::new()?;

    match cli.command {
        Command::Manifest { video_id, client } => {
            let video_id = normalize_video_id(&video_id)?;
            eprintln!("resolving {video_id}...");
            // Shared `manifest` contract; probing is one ranged GET per
            // audio stream, done together inside `manifest_value`.
            let value =
                yt_extract::engine::manifest_value(&mut it, &video_id, client, true).await?;
            println!("{value}");
        }
        Command::Audio {
            video_id,
            output,
            client,
        } => {
            let video_id = normalize_video_id(&video_id)?;
            eprintln!("resolving {video_id}...");
            let (client, result) = resolve(&mut it, &video_id, client).await?;
            if result.is_live {
                bail!(
                    "'{}' is a live stream; segment-based playback is out of scope",
                    result.title
                );
            }
            let stream = best_audio(&result)
                .ok_or_else(|| anyhow::anyhow!("no directly-usable audio stream found"))?;
            let path = format!("{output}.{}", extension_for(&stream.mime));
            eprintln!(
                "title={} client={} itag={} {}kbps quality={} -> {path}",
                result.title,
                client.label(),
                stream.itag,
                stream.bitrate / 1000,
                stream.audio_quality
            );
            let http = stream_client(client.user_agent())?;
            let bytes = download(&http, &stream.url, &path, total_size(stream)).await?;
            println!("wrote {bytes} bytes");
        }
        Command::Video {
            video_id,
            output,
            client,
            muxed_only,
        } => {
            let video_id = normalize_video_id(&video_id)?;
            eprintln!("resolving {video_id}...");
            let (client, result) = resolve(&mut it, &video_id, client).await?;
            if result.is_live {
                bail!(
                    "'{}' is a live stream; segment-based playback is out of scope",
                    result.title
                );
            }
            let stream = if muxed_only {
                best_muxed_video(&result)
            } else {
                best_video(&result)
            }
            .ok_or_else(|| anyhow::anyhow!("no directly-usable video stream found"))?;
            let path = format!("{output}.{}", video_extension_for(&stream.mime));
            eprintln!(
                "title={} client={} itag={} {}x{} {}kbps muxed={} -> {path}",
                result.title,
                client.label(),
                stream.itag,
                stream.width.unwrap_or(0),
                stream.height.unwrap_or(0),
                stream.bitrate / 1000,
                stream.has_audio,
            );
            if !stream.has_audio && !muxed_only {
                eprintln!("note: video-only stream; no audio track is included");
            }
            let http = stream_client(client.user_agent())?;
            let bytes = download(&http, &stream.url, &path, total_video_size(stream)).await?;
            println!("wrote {bytes} bytes");
        }
        Command::Play { video_id, client } => {
            let video_id = normalize_video_id(&video_id)?;
            eprintln!("resolving {video_id}...");
            let (client, result) = resolve(&mut it, &video_id, client).await?;
            if result.is_live {
                bail!(
                    "'{}' is a live stream; segment-based playback is out of scope",
                    result.title
                );
            }
            let stream = best_audio(&result)
                .ok_or_else(|| anyhow::anyhow!("no directly-usable audio stream found"))?;
            // video_id is validated here; the pid suffix keeps the path
            // unpredictable in shared /tmp.
            let path = format!(
                "/tmp/yt-extract-{video_id}-{}.{}",
                std::process::id(),
                extension_for(&stream.mime)
            );
            eprintln!(
                "playing '{}' ({} kbps via {})...",
                result.title,
                stream.bitrate / 1000,
                client.label()
            );
            let http = stream_client(client.user_agent())?;
            download(&http, &stream.url, &path, total_size(stream)).await?;
            let played = play_file(&path);
            let _ = std::fs::remove_file(&path);
            played?;
        }
        Command::Search { query, json } => {
            let rows = match yt_extract::engine::search_rows(&mut it, &query).await? {
                Some(rows) => rows,
                None => {
                    eprintln!("no video results parsed (unexpected response shape)");
                    return Ok(());
                }
            };
            if rows.is_empty() {
                eprintln!("no video results parsed");
            } else if json {
                println!("{}", serde_json::to_string_pretty(&rows)?);
            } else {
                for row in &rows {
                    println!(
                        "{}  {:>8}  {} — {}",
                        row.id, row.duration, row.author, row.title
                    );
                }
            }
        }
        Command::Music {
            query,
            filter,
            json,
        } => {
            let items = yt_extract::engine::music_search(&query, filter).await?;
            if json {
                println!("{}", serde_json::to_string_pretty(&items)?);
            } else {
                for i in &items {
                    println!(
                        "{}  {:>8}  {} — {}",
                        i.id,
                        i.duration.as_deref().unwrap_or("-"),
                        i.author,
                        i.title
                    );
                }
            }
        }
        Command::Playlist { playlist, json } => {
            let pl = yt_extract::engine::playlist(&playlist).await?;
            if json {
                println!("{}", serde_json::to_string_pretty(&pl)?);
            } else {
                eprintln!("{} by {} — {} tracks", pl.title, pl.author, pl.tracks.len());
                for t in &pl.tracks {
                    println!("{}  {:>8}  {} — {}", t.id, t.duration, t.author, t.title);
                }
            }
        }
        Command::Artist { browse_id, json } => {
            let page = yt_extract::engine::artist(&browse_id).await?;
            if json {
                println!("{}", serde_json::to_string_pretty(&page)?);
            } else {
                eprintln!("{} ({} albums)", page.name, page.albums.len());
                for s in &page.songs {
                    println!("{}  {:>8}  {} — {}", s.id, s.duration, s.author, s.title);
                }
                for (title, id) in &page.albums {
                    eprintln!("album: {title} [{id}]");
                }
            }
        }
    }
    Ok(())
}
