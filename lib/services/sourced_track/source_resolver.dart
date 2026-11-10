import 'dart:async';

// ignore: depend_on_referenced_packages
import 'package:meta/meta.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/services/metadata/errors/exceptions.dart';
import 'package:spotube/services/metadata/metadata.dart';
import 'package:spotube/services/sourced_track/exceptions.dart';
import 'package:spotube/services/sourced_track/source_dependencies.dart';
import 'package:spotube/services/sourced_track/sourced_track.dart';
import 'package:spotube/services/youtube_engine/newpipe_engine.dart';
import 'package:spotube/services/youtube_engine/youtube_engine.dart';
import 'package:spotube/services/youtube_engine/ytdlp_flutter_engine.dart';
import 'package:spotube/services/youtube_engine/youtube_explode_engine.dart';
import 'package:spotube/services/youtube_engine/yt_dlp_engine.dart';
import 'package:spotube/utils/perf_counters.dart';

/// A single source candidate: one audio-source plugin paired with one
/// YouTube engine. Plugin instances are created lazily per (config, engine)
/// and cached via [SourceDependencies.pluginCache], scoped to its lifecycle.
class SourceCandidate {
  final PluginConfiguration config;
  final YouTubeEngine engine;

  SourceCandidate(this.config, this.engine);

  /// Stable identity used for the per-(config, engine) plugin cache. The
  /// version is part of the key so a plugin update can never reuse the VM
  /// compiled from the previous version's bytecode.
  String get key => '${config.slug}@${config.version}:${engine.runtimeType}';
}

/// One attempt in the resolution cascade: resolve [track] through
/// [candidate]. Signature-identical to [SourceResolver.resolve] on purpose —
/// see the note on [SourceResolver.resolveFirstAvailable].
typedef SourceResolutionAttempt = Future<SourcedTrack> Function(
  SourceCandidate candidate,
  SpotubeFullTrackObject track,
);

/// Wall-clock ceiling for one candidate: a search across query variants plus
/// one manifest fetch. ~10x the 1.456–1.806 s a healthy manifest takes
/// (`.ai/PERFORMANCE.md`), so on a working network this never fires.
///
/// A timeout abandons the Dart future. For yt-dlp the process layer kills the
/// child it started (`YtDlpProcess`, R-11); for the other engines the CLI
/// process or isolate keeps running to its own completion, since those
/// packages expose no handle.
const sourceCandidateBudget = Duration(seconds: 20);

/// Ordered, lazy source resolution for a track. This is the single source
/// of truth for candidate ordering across downloads and playback fallbacks,
/// so fallback logic is never duplicated. Plugin construction is deferred
/// until a candidate is actually attempted, and reused within one resolver.
class SourceResolver {
  final SourceDependencies deps;

  SourceResolver(this.deps);

  /// The primary candidate, computed once per resolver.
  ///
  /// `_pluginFor` re-derives it for every candidate just to compare keys, so
  /// without this a fallback cascade of N candidates pays N identical plugin
  /// + engine orderings. Instances are short-lived (one resolve or cascade),
  /// so no invalidation story is needed: a plugin switch creates a new
  /// resolver through a fresh provider read.
  SourceCandidate? _primaryMemo;

  /// Audio-source plugins in priority order. Honors the user's configured
  /// [sourcePriority] (list of plugin slugs) when present; otherwise the
  /// selected default first, then every other installed audio-source plugin
  /// by slug.
  Future<List<PluginConfiguration>> _orderedPlugins() async {
    final snapshot = await deps.pluginSnapshot();
    final priority = deps.sourcePriority;

    final audioSourcePlugins = snapshot.plugins
        .where((p) => p.abilities.contains(PluginAbilities.audioSource))
        .toList();

    if (priority.isNotEmpty) {
      final ordered = <PluginConfiguration>[];
      for (final slug in priority) {
        ordered.addAll(audioSourcePlugins.where((p) => p.slug == slug));
      }
      ordered.addAll(
        audioSourcePlugins.where((p) => !priority.contains(p.slug)),
      );
      return ordered.toSet().toList();
    }

    final defaultConfig = snapshot.defaultAudioSourcePluginConfig;
    return [
      if (defaultConfig != null) defaultConfig,
      ...audioSourcePlugins.where(
        (p) => defaultConfig == null || p.slug != defaultConfig.slug,
      ),
    ];
  }

  /// Engines in priority order. Honors the user's configured [sourcePriority]
  /// (list of engine labels) when present; otherwise the user-selected engine
  /// first, then every other platform-available engine.
  List<YoutubeClientEngine> _orderedEngineModes() {
    final priority = deps.sourcePriority;
    final userPref = deps.youtubeClientEngine;

    List<YoutubeClientEngine> modes;
    if (priority.isNotEmpty) {
      modes = [];
      for (final label in priority) {
        modes.addAll(
          YoutubeClientEngine.values.where((m) => m.label == label),
        );
      }
      modes.addAll(
        YoutubeClientEngine.values.where(
          (m) => !priority.contains(m.label),
        ),
      );
    } else {
      modes = [userPref, ...YoutubeClientEngine.values];
    }

    return modes
        .where((mode) => mode.isAvailableForPlatform())
        // ytdlpFlutter's getStreamManifest always returns an empty manifest
        // and searchVideos returns empty, so it can never resolve a source —
        // keeping it in the order only burns a fallback-cascade slot and an
        // engine init per attempt. It stays a selectable preference value;
        // it is just never scheduled as a candidate until it can answer.
        .where((mode) => mode != YoutubeClientEngine.ytdlpFlutter)
        .toSet()
        .toList();
  }

  List<YouTubeEngine> _orderedEngines() {
    return _orderedEngineModes().map(_buildEngine).toList();
  }

  /// The engine order the cascade walks, as a stable signature.
  ///
  /// The negative source-match cache is stamped with it: a cached "this
  /// track has no source" only describes the engine order that produced it,
  /// so any change to the engine set or to its order invalidates the
  /// answer instead of letting it suppress the newly selected engine.
  String get engineOrderSignature =>
      _orderedEngineModes().map((mode) => mode.label).join('>');

  YouTubeEngine _buildEngine(YoutubeClientEngine mode) {
    return switch (mode) {
      YoutubeClientEngine.newPipe => NewPipeEngine(),
      YoutubeClientEngine.ytDlp => YtDlpEngine(),
      YoutubeClientEngine.youtubeExplode => YouTubeExplodeEngine(),
      YoutubeClientEngine.ytdlpFlutter => YtdlpFlutterEngine(),
    };
  }

  /// The candidate the normal path uses: default audio-source plugin on the
  /// user's configured engine.
  ///
  /// Any caller that has to recognise a candidate as "the primary" must build
  /// its key here. A hand-assembled key looked similar but was not
  /// (`slug:YoutubeClientEngine` vs `slug@version:NewPipeEngine`), so
  /// [playbackFallbackUrls] never skipped the primary: it re-searched the
  /// engine that had just failed and burned one of its three fallback slots.
  Future<SourceCandidate> primaryCandidate() async {
    final memo = _primaryMemo;
    if (memo != null) return memo;
    final plugins = await _orderedPlugins();
    final engines = _orderedEngines();
    if (plugins.isEmpty || engines.isEmpty) {
      throw MetadataPluginException.noDefaultAudioSourcePlugin();
    }
    return _primaryMemo = SourceCandidate(plugins.first, engines.first);
  }

  /// Lazily builds (and caches via provider) a live plugin for a config, bound
  /// to an engine. For the default plugin + default engine candidate it
  /// reuses the already-instantiated [audioSourcePluginProvider], so the
  /// most common path does not spin up a duplicate Hetu VM. Other pairs are
  /// built at most once via the provider cache.
  Future<MetadataPlugin> _pluginFor(SourceCandidate candidate) async {
    // Reuse the default plugin instance when this candidate IS the default
    // (first in priority = default plugin + user-selected engine). This
    // avoids a second Hetu VM for normal downloads/playback.
    final isDefault = candidate.key == (await primaryCandidate()).key;

    if (isDefault) {
      final defaultPlugin = await deps.defaultAudioSourcePlugin();
      if (defaultPlugin != null) {
        deps.pluginCache
            .getOrCreate(candidate.key, () => Future.value(defaultPlugin));
        return defaultPlugin;
      }
    }

    return deps.pluginCache.getOrCreate(
      candidate.key,
      () async {
        final byteCode = await deps.pluginByteCode(candidate.config);
        return MetadataPlugin.create(
          candidate.engine,
          candidate.config,
          byteCode,
        );
      },
    );
  }

  /// All candidates in resolution priority order (default engine/plugin
  /// first, then widening through other engines and plugins).
  Future<List<SourceCandidate>> candidates() async {
    final plugins = await _orderedPlugins();
    final engines = _orderedEngines();
    final result = <SourceCandidate>[];
    for (final engine in engines) {
      for (final plugin in plugins) {
        result.add(SourceCandidate(plugin, engine));
      }
    }
    return result;
  }

  /// Candidates that widen the *engine* only: [pluginSlug] paired with every
  /// available engine except [skipEngine].
  ///
  /// Crossing engines is safe to cache under one plugin slug because a source
  /// match is a video id plus its credits, which any YouTube backend can
  /// stream. Crossing plugins is not — an id from one source means nothing to
  /// another — which is why the not-found fallback widens engines only.
  Future<List<SourceCandidate>> engineFallbackCandidates({
    required String pluginSlug,
    required YoutubeClientEngine skipEngine,
  }) async {
    final plugins = (await _orderedPlugins())
        .where((plugin) => plugin.slug == pluginSlug)
        .toList();
    if (plugins.isEmpty) return const [];

    return [
      for (final mode in _orderedEngineModes())
        if (mode != skipEngine)
          for (final plugin in plugins)
            SourceCandidate(plugin, _buildEngine(mode)),
    ];
  }

  /// Runs [attempt] over [candidates] in priority order and returns the first
  /// [SourcedTrack] that resolves.
  ///
  /// The two failure kinds are kept apart on purpose: a candidate that answers
  /// "no such track" is a miss, a candidate that throws never is. If every
  /// candidate misses, [TrackNotFoundError] is rethrown so the caller may cache
  /// the absence; if any candidate threw and none resolved, that error is
  /// rethrown instead, so a rate limit or a broken backend cannot be recorded
  /// as "this track does not exist".
  ///
  /// [attempt] defaults to [resolve] and exists only so tests can drive the
  /// cascade without a plugin VM. It must stay signature-identical to
  /// [resolve]: an earlier version declared it as a one-parameter function and
  /// fell back to the two-parameter [resolve] tear-off, which made `run` a bare
  /// `Function` and `run(candidate)` a dynamic call that threw
  /// [NoSuchMethodError] on every production use — invisible to tests, because
  /// every test passed [attempt] and production never did.
  Future<SourcedTrack> resolveFirstAvailable(
    SpotubeFullTrackObject track, {
    required List<SourceCandidate> candidates,
    @visibleForTesting
    SourceResolutionAttempt? attempt,
  }) async {
    Future<SourcedTrack> run(SourceCandidate candidate) => attempt != null
        ? attempt(candidate, track)
        : resolve(candidate, track);

    TrackNotFoundError? nothingFound;
    Object? engineFailure;

    for (final candidate in candidates) {
      try {
        return await run(candidate).timeout(sourceCandidateBudget);
      } on YtDlpNotInstalledError {
        // The engine is configured but its binary is not reachable. That is a
        // skip, not a blockage: the next candidate may still answer, and a
        // missing binary must never become the reported reason — nor be
        // reported as "this track does not exist".
        PerfCounters.note('source.resolve.engineNotInstalled');
      } on TrackNotFoundError catch (error) {
        nothingFound = error;
      } on TimeoutException {
        // A hang is a blockage, never an absence: recorded as an engine failure
        // so a stalled backend cannot be written to the cache as "this track
        // does not exist".
        PerfCounters.note('source.resolve.timeout');
        engineFailure ??= TimeoutException(
          'Source candidate ${candidate.key} exceeded '
          '$sourceCandidateBudget',
          sourceCandidateBudget,
        );
      } catch (error) {
        engineFailure ??= error;
      }
    }

    if (engineFailure != null) throw engineFailure;
    throw nothingFound ?? TrackNotFoundError(track);
  }

  /// Resolves [track] through a specific candidate, returning a ready
  /// [SourcedTrack] whose stream is picked via [getStreamOfQuality]. Throws
  /// [TrackNotFoundError] when the candidate yields no matches.
  Future<SourcedTrack> resolve(
    SourceCandidate candidate,
    SpotubeFullTrackObject track,
  ) async {
    final plugin = await _pluginFor(candidate);

    final results = await SourcedTrack.matchWithQueryVariants(
      track: track,
      search: (query) => plugin.audioSource.matches(query),
    );
    if (results.isEmpty) {
      throw TrackNotFoundError(track);
    }

    final ranked = SourcedTrack.rankResults(results, track);
    final info = ranked.first;
    final sources = await plugin.audioSource.streams(info);

    return SourcedTrack(
      deps: deps,
      info: info,
      source: candidate.config.slug,
      siblings: ranked.skip(1).toList(),
      sources: sources,
      query: track,
      sourceCandidateKey: candidate.key,
    );
  }

  /// Resolves [track] to a specific sibling [match] via [candidate], without
  /// re-ranking or re-searching. Used to try alternate videos of a track
  /// when the best match's stream is unusable.
  Future<SourcedTrack> resolveMatch(
    SourceCandidate candidate,
    SpotubeFullTrackObject track,
    SpotubeAudioSourceMatchObject match,
  ) async {
    final plugin = await _pluginFor(candidate);
    final sources = await plugin.audioSource.streams(match);

    return SourcedTrack(
      deps: deps,
      info: match,
      source: candidate.config.slug,
      siblings: const [],
      sources: sources,
      query: track,
      sourceCandidateKey: candidate.key,
    );
  }
}

/// Wall-clock ceiling for building the whole fallback list on its own.
const fallbackCascadeBudget = Duration(seconds: 45);

/// Ordered, de-duplicated stream URLs to try for playback when the primary
/// URL fails. [primary] is the already-resolved default source (yielded
/// first, so the success path pays no extra work); the remaining URLs come
/// from the source cascade (other engines, other plugins, sibling matches).
///
/// Built lazily per request and only consulted on failure, so normal
/// playback latency is unaffected. Limited to top 3 fallback candidates
/// to bound network/search work.
///
/// [fallbackCascadeBudget] bounds the walk itself: a candidate that misses or
/// hangs does not count against [maxFallbacks], so the loop can still visit
/// every plugin × engine, each up to [sourceCandidateBudget] on its own.
Future<List<String>> playbackFallbackUrls(
  SourceDependencies deps,
  SourcedTrack primary,
) async {
  final urls = <String>{};

  final primaryUrl = primary.url;
  if (primaryUrl != null) urls.add(primaryUrl);

  final resolver = SourceResolver(deps);
  final candidates = await resolver.candidates();

  // Find the primary candidate key to skip it (already yielded primary.url)
  final primaryKey = primary.sourceCandidateKey ?? '';

  int fallbackCount = 0;
  const maxFallbacks = 3;
  final elapsed = Stopwatch()..start();

  for (final candidate in candidates) {
    if (fallbackCount >= maxFallbacks) break;
    if (candidate.key == primaryKey) continue;
    if (elapsed.elapsed > fallbackCascadeBudget) {
      // Slow, not stalled: hand back what was found. mpv has a shorter wait
      // for the proxy than a whole cascade takes, and a partial list still
      // gives it something to play.
      PerfCounters.note('playback.fallbackCascade.budget');
      break;
    }

    try {
      final resolved = await resolver
          .resolve(candidate, primary.query)
          .timeout(sourceCandidateBudget);
      final url = resolved.url;
      if (url != null) urls.add(url);
      fallbackCount++;

      // Only first sibling per candidate to bound work
      if (resolved.siblings.isNotEmpty && fallbackCount < maxFallbacks) {
        try {
          final siblingTrack = await resolver
              .resolveMatch(candidate, primary.query, resolved.siblings.first)
              .timeout(sourceCandidateBudget);
          final siblingUrl = siblingTrack.url;
          if (siblingUrl != null) urls.add(siblingUrl);
        } on TimeoutException {
          // A hung sibling resolve is blockage, not absence: skip it without
          // consuming urgency — the next candidate still gets its chance.
          PerfCounters.note('playback.fallbackCascade.candidateTimeout');
          AppLogger.log.d(
              () => 'fallback sibling match timed out: ${candidate.key}');
        } catch (e) {
          // A broken sibling match should not block the other candidates.
          // Isolation stays; the failure itself is counted so a plugin that
          // dies on every candidate is discoverable (debug builds only).
          PerfCounters.note('playback.fallbackCascade.candidateFailure');
          AppLogger.log.d(() => "fallback sibling match failed: $e");
        }
      }
    } on TimeoutException {
      // Same taxonomy as `resolveFirstAvailable`: a hang is engine blockage,
      // never a miss — skip without consuming a fallback slot.
      PerfCounters.note('playback.fallbackCascade.candidateTimeout');
      AppLogger.log.d(() => 'fallback candidate timed out: ${candidate.key}');
    } catch (e) {
      // A broken plugin/engine candidate should not block the others.
      // Isolation stays; the failure is counted, never silent.
      PerfCounters.note('playback.fallbackCascade.candidateFailure');
      AppLogger.log.d(() => "fallback candidate failed: $e");
    }
  }

  PerfCounters.time('playback.fallbackCascade', elapsed.elapsed);
  return urls.toList();
}
