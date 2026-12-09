import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart' show PlaylistMode;
import 'package:shadcn_flutter/shadcn_flutter.dart';

import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/components/dialogs/prompt_dialog.dart';
import 'package:spotube/components/track_presentation/presentation_props.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/models/equalizer/equalizer.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/models/radio/radio_station.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/modules/playlist/liked_playlist_synthetic.dart';
import 'package:spotube/modules/root/region_scope.dart';
import 'package:spotube/modules/theme_ui/theme_pins.dart';
import 'package:spotube/modules/theme_ui/theme_ui_action.dart';
import 'package:spotube/modules/theme_ui/theme_ui_bindings.dart';
import 'package:spotube/modules/theme_ui/theme_ui_screen_stack.dart';
import 'package:spotube/modules/theme_shell/theme_navigation.dart';
import 'package:spotube/provider/audio_player/audio_player.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/audio_player/state.dart';
import 'package:spotube/provider/crossfade_duration_provider.dart';
import 'package:spotube/provider/download_manager_provider.dart';
import 'package:spotube/provider/download_manager/download_tasks.dart';
import 'package:spotube/provider/metadata_plugin/library/library_refresh.dart';
import 'package:spotube/provider/metadata_plugin/library/playlists.dart';
import 'package:spotube/provider/metadata_plugin/library/tracks.dart';
import 'package:spotube/provider/metadata_plugin/core/user.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/provider/metadata_plugin/playlist/playlist.dart';
import 'package:spotube/provider/lyrics/synced.dart';
import 'package:spotube/provider/radio/favorites.dart';
import 'package:spotube/provider/radio/radio_playback.dart';
import 'package:spotube/provider/radio/stations.dart';
import 'package:spotube/provider/video_player/video_session.dart';
import 'package:spotube/provider/player/player_actions_service.dart';
import 'package:spotube/provider/sleep_timer_provider.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';
import 'package:spotube/provider/volume_provider.dart';
import 'package:spotube/services/logger/logger.dart';

/// Executes a theme action against the host.
///
/// This is the only place a plugin's action vocabulary meets real services,
/// which is why every verb is explicit and every argument is clamped or
/// whitelisted here. A theme can ask for the app's features; it cannot pass a
/// route object, a file path or an arbitrary callback through.
Future<void> dispatchThemeUiAction(
  BuildContext context,
  ProviderContainer ref,
  ThemeUiAction action,
) async {
  try {
    switch (action.type) {
      case 'playPause':
      case 'next':
      case 'previous':
      case 'seek':
      case 'setVolume':
      case 'like':
        // Transport verbs live in PlayerActionsService: a spoken command asks
        // for the same thing and must not get a second, diverging copy of the
        // guards and clamping below.
        await _transport(ref, action);
      case 'setShuffle':
        await _setShuffle(ref, action.args);
      case 'setLoopMode':
        await _setLoopMode(ref, action.args);
      case 'download':
        _download(ref);
      case 'openSettings':
        context.navigateTo(const SettingsRoute());
      case 'openLyrics':
        context.navigateTo(const LyricsRoute());
      case 'prefetchLyrics':
        await _prefetchLyrics(ref, action.args);
      case 'openQueue':
        context.pushRoute(const PlayerQueueRoute());
      case 'openVideo':
        _openVideo(context, ref);
      case 'openDownloads':
        context.navigateTo(const UserDownloadsRoute());
      case 'navigate':
        await _navigate(context, ref, action.args);
      case 'openPage':
        await _openPage(context, ref, action.args);
      case 'closePage':
        _closePage(context);
      case 'toast':
        _toast(context, action.args);
      case 'plugin':
        await _askPlugin(ref, action.args);
      case 'playItem':
        await _playItem(ref, action.args);
      case 'playCollection':
        await _playCollection(context, ref, action.args);
      case 'openItem':
        _openItem(context, action.args);
      case 'likeItem':
        await _likeItem(ref, action.args);
      case 'downloadItem':
        _downloadItem(ref, action.args);
      case 'pinItem':
        _setPinnedItem(context, ref, action.args, pinned: true);
      case 'unpinItem':
        _setPinnedItem(context, ref, action.args, pinned: false);
      case 'setQuery':
        _setQuery(ref, action.args);
      case 'clearQuery':
        _clearQuery(ref, action.args);
      case 'setSetting':
        await _setSetting(ref, action.args);
      case 'toggleSetting':
        await _toggleSetting(ref, action.args);
      case 'setLocal':
        _setLocal(ref, action.args);
      case 'toggleLocal':
        _toggleLocal(ref, action.args);
      case 'clearLocal':
        _clearLocal(ref, action.args);
      case 'copy':
        await _copy(ref, action.args);
      case 'refresh':
        await _refresh(ref, action.args);
      case 'loadMore':
        _loadMore(context);
      case 'toggleSidebar':
        _toggleSidebar(ref);
      case 'toggleAside':
        _toggleAside(ref);
      case 'toggleRegion':
        _toggleRegion(context, ref, action.args);
      case 'setBass':
        _setEqBand(ref, action.args, band: 0);
      case 'setTreble':
        _setEqBand(ref, action.args, band: kEqualizerBandCount - 1);
      case 'setNormalization':
        _setNormalization(ref, action.args);
      case 'setCrossfade':
        await _setCrossfade(ref, action.args);
      case 'setSleepTimer':
        _setSleepTimer(ref, action.args);
      case 'setSpeed':
        await _setSpeed(ref, action.args);
      case 'setMuted':
        await _setMuted(ref, action.args);
      case 'createPlaylist':
        await _createPlaylist(ref, action.args);
      case 'renamePlaylist':
        await _renamePlaylist(ref, action.args);
      case 'deletePlaylist':
        await _deletePlaylist(context, ref, action.args);
      case 'addToPlaylist':
        await _addToPlaylist(ref, action.args);
      case 'playStation':
        await _playStation(ref, action.args);
      case 'toggleStationFavorite':
        await _toggleStationFavorite(ref, action.args);
    }
  } catch (e, stack) {
    AppLogger.reportError(e, stack, 'themeUiAction:${action.type}');
  }
}

/// Hands a transport verb to the shared player-actions service.
///
/// The args travel as a map because that is what a theme's JSON gives; the
/// service does the parsing.
Future<void> _transport(ProviderContainer ref, ThemeUiAction action) async {
  final actions = ref.read(playerActionsServiceProvider);
  switch (action.type) {
    case 'playPause':
      await actions.playPause();
    case 'next':
      await actions.next();
    case 'previous':
      await actions.previous();
    case 'seek':
      await actions.seek(action.args);
    case 'setVolume':
      await actions.setVolume(action.args);
    case 'like':
      await actions.like();
  }
}

Future<void> _setShuffle(
    ProviderContainer ref, Map<String, dynamic> args) async {
  final current = ref.read(audioPlayerProvider).shuffled;
  final raw = args['value'] ?? args['shuffle'];
  final target = raw is bool ? raw : !current;
  await ref.read(audioPlayerProvider.notifier).setShuffle(target);
}

Future<void> _setLoopMode(
    ProviderContainer ref, Map<String, dynamic> args) async {
  final player = ref.read(audioPlayerPortProvider);
  final raw = args['mode'] ?? args['value'];
  final mode = switch (raw) {
    'off' || 'none' => PlaylistMode.none,
    'all' || 'loop' => PlaylistMode.loop,
    'one' || 'single' || 'track' => PlaylistMode.single,
    _ => switch (ref.read(audioPlayerProvider).loopMode) {
        PlaylistMode.none => PlaylistMode.loop,
        PlaylistMode.loop => PlaylistMode.single,
        _ => PlaylistMode.none,
      },
  };
  await player.setLoopMode(mode);
}

/// Writes one equalizer band from a theme slider. Bass is band 0 and treble the
/// last; the value is a dB gain, clamped to ±12 and snapped to 0.5 by the
/// notifier. Enabling a disabled equalizer is what makes the slider audible —
/// a gain stored against `enabled: false` composes to silence. Writing a band
/// never touches `normalizeAudio`, so bass and normalization coexist.
void _setEqBand(
  ProviderContainer ref,
  Map<String, dynamic> args, {
  required int band,
}) {
  final raw = args['value'];
  if (raw is! num || !raw.isFinite) return;
  final notifier = ref.read(userPreferencesProvider.notifier);
  if (!ref.read(userPreferencesProvider).equalizerEnabled) {
    notifier.setEqualizerEnabled(true);
  }
  notifier.setEqualizerGain(
    band,
    raw.toDouble().clamp(kEqualizerMinGain, kEqualizerMaxGain).toDouble(),
  );
}

/// Turns loudness normalization on or off; a non-bool value toggles it.
void _setNormalization(ProviderContainer ref, Map<String, dynamic> args) {
  final raw = args['value'];
  final current = ref.read(userPreferencesProvider).normalizeAudio;
  final target = raw is bool ? raw : !current;
  ref.read(userPreferencesProvider.notifier).setNormalizeAudio(target);
}

/// Stores the requested crossfade length in seconds (clamped to 0–15). The
/// audible overlap lands with a backend that can schedule the next track early;
/// this persists and binds the setting the theme controls today.
Future<void> _setCrossfade(
    ProviderContainer ref, Map<String, dynamic> args) async {
  final raw = args['value'];
  if (raw is! num || !raw.isFinite) return;
  await ref.read(crossfadeProvider.notifier).setSeconds(raw.toDouble());
}

/// Arms or cancels the sleep timer. `value` is whole minutes; zero, negative or
/// a malformed value cancels. The 12-hour ceiling keeps a bad argument from
/// arming the scheduled shutdown for an absurd span.
void _setSleepTimer(ProviderContainer ref, Map<String, dynamic> args) {
  final raw = args['value'];
  final notifier = ref.read(sleepTimerProvider.notifier);
  if (raw is! num || !raw.isFinite || raw <= 0) {
    notifier.cancelSleepTimer();
    return;
  }
  notifier.setSleepTimer(
    Duration(minutes: raw.toDouble().clamp(1, 720).toInt()),
  );
}

/// Playback rate, clamped to the range a listener can actually follow.
Future<void> _setSpeed(ProviderContainer ref, Map<String, dynamic> args) async {
  final raw = args['value'];
  if (raw is! num || !raw.isFinite) return;
  final speed = raw.toDouble().clamp(0.25, 4.0).toDouble();
  await ref.read(audioPlayerPortProvider).setSpeed(speed);
}

/// Silences or restores the output. A non-bool value toggles from the audible
/// state. Mute is runtime only — the stored volume keeps the user's level.
Future<void> _setMuted(ProviderContainer ref, Map<String, dynamic> args) async {
  final raw = args['value'];
  final current = ref.read(volumeProvider);
  final muted = raw is bool ? raw : current > 0;
  await ref.read(volumeProvider.notifier).setMuted(muted);
}

void _download(ProviderContainer ref) {
  final track = ref.read(audioPlayerProvider).activeTrack;
  if (track is! SpotubeFullTrackObject) return;
  ref.read(downloadManagerProvider.notifier).addToQueue(track);
}

/// Plays a row from a theme's `list`.
///
/// The renderer injects the typed item and the collection it came from, so a
/// row click starts the surrounding list — not a one-track queue that ends
/// after the song the user picked.
Future<void> _playItem(ProviderContainer ref, Map<String, dynamic> args) async {
  final raw = _typedItem(args['item']);
  if (raw is! SpotubeTrackObject) return;

  final notifier = ref.read(audioPlayerProvider.notifier);
  final queue = ref.read(audioPlayerProvider);
  if (AudioPlayerState.listContainsTrack(queue.tracks, raw) &&
      await notifier.jumpToTrack(raw)) {
    return;
  }

  final items = args['items'] is List
      ? (args['items'] as List).whereType<SpotubeTrackObject>().toList()
      : const <SpotubeTrackObject>[];
  if (items.length > 1) {
    final toLoad =
        items.any((track) => track.id == raw.id) ? items : [...items, raw];
    await notifier.load(
      toLoad,
      startAt: raw,
      autoPlay: true,
    );
    return;
  }
  await notifier.load([raw], autoPlay: true);
}

/// Plays the collection a page owns.
///
/// A content slot replaces the host's play button, so the theme needs a verb
/// for "play the thing this page is about". The page bindings carry the typed
/// list (`collection.tracks` or `artist.topTracks`); reading them at tap time
/// keeps the action from carrying data through the node tree.
Future<void> _playCollection(
  BuildContext context,
  ProviderContainer ref,
  Map<String, dynamic> args,
) async {
  final page = ThemeUiPageBindings.read(context);
  if (page == null) return;
  final raw = page['collection.tracks'] ?? page['artist.topTracks'];
  if (raw is! List) return;
  final tracks = raw.whereType<SpotubeTrackObject>().toList();
  if (tracks.isEmpty) return;

  // A collection header's shuffle button is "play this collection, shuffled",
  // not just "toggle shuffle": the queue starts on a random track instead of
  // the first one.
  final shuffle = args['shuffle'] == true;

  await ref.read(audioPlayerProvider.notifier).load(
        tracks,
        initialIndex: shuffle ? Random().nextInt(tracks.length) : 0,
        autoPlay: true,
      );

  // The mode is set *after* the load: a queue replacement starts unshuffled
  // (the shuffle belongs to the queue it was applied to), so setting it
  // before would be cancelled by the load.
  if (shuffle) {
    await ref.read(audioPlayerProvider.notifier).setShuffle(true);
  }
}

void _openItem(BuildContext context, Map<String, dynamic> args) {
  final raw = _typedItem(args['item']);
  switch (raw) {
    case SpotubeTrackObject track:
      context.navigateTo(TrackRoute(trackId: track.id));
    case SpotubeFullAlbumObject album:
      context.navigateTo(
        AlbumRoute(id: album.id, album: _simpleAlbum(album)),
      );
    case SpotubeSimpleAlbumObject album:
      context.navigateTo(AlbumRoute(id: album.id, album: album));
    case SpotubeFullArtistObject artist:
      context.navigateTo(ArtistRoute(artistId: artist.id));
    case SpotubeSimpleArtistObject artist:
      context.navigateTo(ArtistRoute(artistId: artist.id));
    case SpotubeFullPlaylistObject playlist:
      context.navigateTo(
        PlaylistRoute(id: playlist.id, playlist: _simplePlaylist(playlist)),
      );
    case SpotubeSimplePlaylistObject playlist:
      context.navigateTo(
        PlaylistRoute(id: playlist.id, playlist: playlist),
      );
    case DownloadTask task:
      context.navigateTo(TrackRoute(trackId: task.track.id));
    default:
      // A row that carried no typed entry (a malformed theme action or an
      // item the host does not know) used to fail silently; log it so the
      // next dead row is diagnosable from the app log.
      AppLogger.logEvent(
        '[themeUi] openItem: unsupported item ${raw.runtimeType}',
      );
  }
}

Future<void> _likeItem(ProviderContainer ref, Map<String, dynamic> args) async {
  final raw = _typedItem(args['item']);
  if (raw is! SpotubeTrackObject) return;
  await ref
      .read(metadataPluginSavedTracksProvider.notifier)
      .toggleFavorite(raw);
}

void _downloadItem(ProviderContainer ref, Map<String, dynamic> args) {
  final raw = _typedItem(args['item']);
  final track = raw is DownloadTask ? raw.track : raw;
  if (track is! SpotubeFullTrackObject) return;
  ref.read(downloadManagerProvider.notifier).addToQueue(track);
}

/// The typed object an `item` argument names.
///
// Collection bindings (`library.*`, `library.pins`, `radio.stations`,
/// `queue.*`) publish display maps; the row's typed object rides inside the
/// map under `object` so actions act on the entity, not the map. Rows from
// `list` nodes already arrive typed — this is a pass-through for them.
Object? _typedItem(Object? raw) {
  if (raw is Map) return raw['object'] ?? raw;
  return raw;
}

/// The id of the playlist an `item` argument names, if it names one.
String? _playlistId(Object? raw) {
  raw = _typedItem(raw);
  if (raw is SpotubeSimplePlaylistObject) return raw.id;
  if (raw is SpotubeFullPlaylistObject) return raw.id;
  if (raw is Map && raw['id'] is String) return raw['id'] as String;
  return null;
}

/// The target a pin action names, validated against the theme's declaration.
///
/// An omitted target means the sidebar, but only when the theme still declares
/// it. A theme that replaced the sidebar with custom bars must name one.
String? _pinTarget(BuildContext context, Map<String, dynamic> args) {
  final declared = context.layout.pinTargets;
  final allowed = declared.isEmpty
      ? const {'sidebar'}
      : {for (final target in declared) target.id};
  final raw = args['target'];
  if (raw is! String || raw.isEmpty) {
    return allowed.contains('sidebar') ? 'sidebar' : null;
  }
  return allowed.contains(raw) ? raw : null;
}

void _setPinnedItem(
  BuildContext context,
  ProviderContainer ref,
  Map<String, dynamic> args, {
  required bool pinned,
}) {
  final id = _playlistId(args['item']);
  if (id == null) return;
  final target = _pinTarget(context, args);
  if (target == null) return;

  if (target == 'sidebar') {
    final ids = ref.read(userPreferencesProvider).pinnedPlaylistIds;
    if (ids.contains(id) == pinned) return;
    ref.read(userPreferencesProvider.notifier).togglePinnedPlaylist(id);
    return;
  }
  ref.read(themePinsProvider.notifier).setPinned(target, id, pinned: pinned);
}

/// The active theme's declared capabilities gate the writes it may perform.
///
/// The authoring validator enforces the full capability table, but an installed
/// plugin need not have been built by it, so the host itself refuses a write
/// the document did not ask for: `library.write` for the account mutations,
/// `settings.write` and `clipboard.write` for the two that reach the user's own
/// machine. `pinItem`/`unpinItem` are deliberately not gated here: a pin is
/// local ordering state, not an account write, and gating it would regress
/// themes that pin without asking for `library.write`.
Future<bool> _grants(ProviderContainer ref, String capability) async {
  final ui = await ref.read(themeUiProvider.future);
  return ui?.capabilities.contains(capability) ?? false;
}

const _playlistNameMax = 100;
const _playlistDescriptionMax = 500;
const _playlistAddTracksMax = 50;

/// A playlist id from either an object the renderer injected or a bare id the
/// theme hard-coded.
String? _playlistRef(Object? raw) {
  if (raw is String && raw.isNotEmpty) return raw;
  return _playlistId(raw);
}

/// A trimmed, length-capped string, or null when [raw] is absent/blank.
String? _cappedString(Object? raw, int max) {
  if (raw is! String) return null;
  final value = raw.trim();
  if (value.isEmpty) return null;
  return value.length > max ? value.substring(0, max) : value;
}

Future<void> _createPlaylist(
    ProviderContainer ref, Map<String, dynamic> args) async {
  if (!await _grants(ref, 'library.write')) return;
  final name = _cappedString(args['name'], _playlistNameMax);
  if (name == null) return;
  await ref.read(metadataPluginPlaylistProvider('').notifier).create(
        name: name,
        description:
            _cappedString(args['description'], _playlistDescriptionMax),
        public: args['public'] is bool ? args['public'] as bool : null,
        collaborative: args['collaborative'] is bool
            ? args['collaborative'] as bool
            : null,
      );
}

Future<void> _renamePlaylist(
    ProviderContainer ref, Map<String, dynamic> args) async {
  if (!await _grants(ref, 'library.write')) return;
  final id = _playlistRef(args['playlist'] ?? args['item']);
  final name = _cappedString(args['name'], _playlistNameMax);
  if (id == null || name == null) return;
  final notifier = ref.read(metadataPluginPlaylistProvider(id).notifier);
  // modify() skips its local mirror update unless the playlist is loaded, and
  // delete() refuses outright; wait for the fetch before writing.
  await ref.read(metadataPluginPlaylistProvider(id).future);
  await notifier.modify(name: name);
}

Future<void> _deletePlaylist(
  BuildContext context,
  ProviderContainer ref,
  Map<String, dynamic> args,
) async {
  if (!await _grants(ref, 'library.write')) return;
  final id = _playlistRef(args['playlist'] ?? args['item']);
  if (id == null) return;
  if (!context.mounted) return;
  final confirmed = await showPromptDialog(
    context: context,
    title: 'Delete playlist',
    message:
        'This removes the playlist from your library and cannot be undone.',
    okText: 'Delete',
    destructive: true,
  );
  if (!confirmed || !context.mounted) return;
  final notifier = ref.read(metadataPluginPlaylistProvider(id).notifier);
  await ref.read(metadataPluginPlaylistProvider(id).future);
  await notifier.delete();
}

Future<void> _addToPlaylist(
    ProviderContainer ref, Map<String, dynamic> args) async {
  if (!await _grants(ref, 'library.write')) return;
  final playlistId = _playlistRef(args['playlist'] ?? args['id']);
  if (playlistId == null) return;
  final trackIds = _trackIdsFromArgs(args);
  if (trackIds.isEmpty) return;
  await ref
      .read(metadataPluginSavedPlaylistsProvider.notifier)
      .addTracks(playlistId, trackIds);
}

/// Collects track ids from a single `track`/`item` or a `tracks`/`trackIds`
/// list, deduplicated and capped. A theme names the thing it is adding; the
/// host only ever sees ids, never the caller's objects.
List<String> _trackIdsFromArgs(Map<String, dynamic> args) {
  final ids = <String>{};
  void add(Object? raw) {
    if (ids.length >= _playlistAddTracksMax) return;
    final id = switch (_typedItem(raw)) {
      final String value when value.isNotEmpty => value,
      final DownloadTask task => task.track.id,
      final SpotubeTrackObject track => track.id,
      _ => null,
    };
    if (id != null) ids.add(id);
  }

  add(args['track'] ?? args['trackId'] ?? args['item']);
  final list = args['tracks'] ?? args['trackIds'];
  if (list is List) {
    for (final entry in list) {
      add(entry);
    }
  }
  return ids.toList();
}

/// The station a radio action names, by `favoriteKey` (`provider:id`) or bare
/// id. The browse family is keyed by query and a theme has no query of its
/// own, so the popular default page is the resolution set — the same page the
/// `radio.stations` binding publishes. `.future` waits for the fetch, so a
/// tap before the Radio page ever opened still resolves.
Future<RadioStation?> _stationFromArgs(
  ProviderContainer ref,
  Map<String, dynamic> args,
) async {
  final raw = args['id'] ?? args['favoriteKey'] ?? args['item'];
  final key = raw is String
      ? raw
      : raw is Map
          ? (raw['favoriteKey'] ?? raw['id']) as String?
          : raw is RadioStation
              ? raw.favoriteKey
              : null;
  if (key == null || key.isEmpty) return null;
  final page = await ref.read(
    radioStationsProvider((tag: null, country: null, search: null)).future,
  );
  for (final station in page.items) {
    if (station.favoriteKey == key || station.id == key) return station;
  }
  return null;
}

Future<void> _playStation(
  ProviderContainer ref,
  Map<String, dynamic> args,
) async {
  final station = await _stationFromArgs(ref, args);
  if (station == null) return;
  await ref.read(radioPlaybackControllerProvider.notifier).play(station);
}

/// A favorite is a local database bookmark, not an account mutation on a
/// metadata plugin, so — like `playItem` — this verb is ungated by
/// capabilities. The controller owns the stream; the favorites notifier owns
/// the bookmark.
Future<void> _toggleStationFavorite(
  ProviderContainer ref,
  Map<String, dynamic> args,
) async {
  final station = await _stationFromArgs(ref, args);
  if (station == null) return;
  await ref.read(radioFavoritesProvider.notifier).toggle(station);
}

SpotubeSimpleAlbumObject _simpleAlbum(SpotubeFullAlbumObject album) {
  return SpotubeSimpleAlbumObject(
    id: album.id,
    name: album.name,
    externalUri: album.externalUri,
    artists: album.artists,
    images: album.images,
    albumType: album.albumType,
    releaseDate: album.releaseDate,
  );
}

SpotubeSimplePlaylistObject _simplePlaylist(
    SpotubeFullPlaylistObject playlist) {
  return SpotubeSimplePlaylistObject(
    id: playlist.id,
    name: playlist.name,
    description: playlist.description,
    externalUri: playlist.externalUri,
    owner: playlist.owner,
    images: playlist.images,
  );
}

Future<void> _navigate(
  BuildContext context,
  ProviderContainer ref,
  Map<String, dynamic> args,
) async {
  final target = args['target'];
  if (target is! String || target.isEmpty) return;

  if (target.startsWith('screen:')) {
    final id = target.substring('screen:'.length);
    if (id.isEmpty || !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id)) return;
    pushThemeUiScreenContainer(ref, id);
    return;
  }

  if (target.startsWith('page:')) {
    await _openPage(context, ref, {'id': target.substring('page:'.length)});
    return;
  }

  if (target == 'library/liked') {
    // The synthetic Liked Songs entry needs a playlist object the route
    // requires, resolved the same way the playlists host widget does. The
    // display strings are read before the await so the context is not held
    // across the async gap.
    final name = context.l10n.liked_tracks;
    final description = context.l10n.liked_tracks_description;
    final me = await ref.read(metadataPluginUserProvider.future);
    final liked = resolveLikedTracksPlaylist(
      name: name,
      description: description,
      me: me,
      authenticated: me != null,
    );
    if (liked == null || !context.mounted) return;
    context.navigateTo(LikedPlaylistRoute(playlist: liked));
    return;
  }

  final route = switch (target) {
    'home' => const HomeRoute(),
    'search' => const SearchRoute(),
    'radio' => const RadioRoute(),
    'stats' => const StatsRoute(),
    'library' => const LibraryRoute(),
    // Library sections: a theme's sidebar/library chips name the tab they
    // want, e.g. `library/artists`. These are nested routes under
    // `LibraryRoute`; navigating to them selects the matching tab.
    'library/playlists' => const UserPlaylistsRoute(),
    'library/artists' => const UserArtistsRoute(),
    'library/albums' => const UserAlbumsRoute(),
    'library/stations' => const UserRadioStationsRoute(),
    'library/local' => const UserLocalLibraryRoute(),
    'library/downloads' => const UserDownloadsRoute(),
    'lyrics' => const LyricsRoute(),
    'queue' => const PlayerQueueRoute(),
    'downloads' => const UserDownloadsRoute(),
    'settings' => const SettingsRoute(),
    'profile' => const ProfileRoute(),
    _ => null,
  };
  if (route == null) return;
  context.navigateTo(route);
}

/// Opens a theme page as a route.
///
/// The page must exist in the active document, be visible, and name a host
/// section as its parent — the same gate every other entry point uses, so a
/// rejected page is unreachable even though it stays in the document.
Future<void> _openPage(
  BuildContext context,
  ProviderContainer ref,
  Map<String, dynamic> args,
) async {
  final id = args['id'];
  if (id is! String || id.isEmpty) return;
  final ui = await ref.read(themeUiProvider.future);
  final page = routableThemePage(ui, id);
  if (page == null || !context.mounted) return;
  context.pushRoute(ThemeRoute(pageId: page.id));
}

void _closePage(BuildContext context) {
  unawaited(context.router.maybePop());
}

void _toast(BuildContext context, Map<String, dynamic> args) {
  final raw = args['message'];
  if (raw is! String) return;
  final message = raw.trim();
  if (message.isEmpty) return;
  showToast(
    context: context,
    builder: (context, overlay) {
      return SurfaceCard(
        child: Text(message.length > 300 ? message.substring(0, 300) : message),
      );
    },
  );
}

Future<void> _askPlugin(
    ProviderContainer ref, Map<String, dynamic> args) async {
  final id = args['id'];
  if (id is! String || id.isEmpty || id.length > 64) return;
  // A static payload that declares no `onUiAction()` means the theme
  // cannot answer; the VM stays unbooted instead of answering "nothing".
  final staticPayload = await ref.read(themeStaticPayloadProvider.future);
  if (staticPayload != null && !staticPayload.needsVmForActions) return;
  final payload = args['payload'];
  final result = await ref
      .read(themePluginProvider.future)
      .then((plugin) => plugin?.theme.onUiAction(
            id,
            payload is Map ? payload.cast<String, dynamic>() : const {},
          ));
  if (result != null) {
    ref.read(themeUiOverrideProvider.notifier).state = result;
  }
}

final _queryScopePattern = RegExp(r'^[A-Za-z0-9_-]{1,32}$');
final _settingKeyPattern = RegExp(r'^[A-Za-z][A-Za-z0-9_.-]{0,63}$');

/// Writes one search field's text.
///
/// The scope is the surface the field belongs to (`sidebar`, a region id);
/// omitted means the default field. A malformed scope or a non-string value
/// drops the action instead of guessing.
void _setQuery(ProviderContainer ref, Map<String, dynamic> args) {
  final value = args['value'];
  if (value is! String) return;
  final scope = args['scope'];
  if (scope != null &&
      (scope is! String || !_queryScopePattern.hasMatch(scope))) {
    return;
  }
  ref.read(themeUiQueryProvider.notifier).set(
        scope is String ? scope : '',
        value.length > 512 ? value.substring(0, 512) : value,
      );
}

void _clearQuery(ProviderContainer ref, Map<String, dynamic> args) {
  final scope = args['scope'];
  if (scope != null &&
      (scope is! String || !_queryScopePattern.hasMatch(scope))) {
    return;
  }
  ref.read(themeUiQueryProvider.notifier).clear(scope is String ? scope : '');
}

/// Writes a theme-owned setting. Only scalar values are accepted; a theme
/// cannot smuggle a nested object into the binding map through an action.
Future<void> _setSetting(
    ProviderContainer ref, Map<String, dynamic> args) async {
  if (!await _grants(ref, 'settings.write')) return;
  final key = args['key'];
  if (key is! String || !_settingKeyPattern.hasMatch(key)) return;
  final value = args['value'];
  if (value is String) {
    ref.read(themeUiSettingsProvider.notifier).set(
          key,
          value.length > 1024 ? value.substring(0, 1024) : value,
        );
    return;
  }
  if (value is num || value is bool || value == null) {
    ref.read(themeUiSettingsProvider.notifier).set(key, value);
  }
}

Future<void> _toggleSetting(
    ProviderContainer ref, Map<String, dynamic> args) async {
  if (!await _grants(ref, 'settings.write')) return;
  final key = args['key'];
  if (key is! String || !_settingKeyPattern.hasMatch(key)) return;
  ref.read(themeUiSettingsProvider.notifier).toggle(key);
}

/// Writes one ephemeral theme-local value (`state.<key>`).
///
/// Unlike `setSetting` this never persists and needs no capability: it is
/// dialog/expanded-section/whatever-local state, so a theme can close its own
/// overlay (`openBind: "state.dialogOpen"` + `setLocal{key: dialogOpen,
/// value: false}`) without routing through the user's preferences. Scalars
/// only, like `setSetting` — a nested object cannot be smuggled in.
void _setLocal(ProviderContainer ref, Map<String, dynamic> args) {
  final key = args['key'];
  if (key is! String || !_settingKeyPattern.hasMatch(key)) return;
  final value = args['value'];
  final notifier = ref.read(themeUiLocalStateProvider.notifier);
  if (value is String) {
    notifier.set(key, value.length > 1024 ? value.substring(0, 1024) : value);
  } else if (value is num || value is bool || value == null) {
    notifier.set(key, value);
  }
}

void _toggleLocal(ProviderContainer ref, Map<String, dynamic> args) {
  final key = args['key'];
  if (key is! String || !_settingKeyPattern.hasMatch(key)) return;
  ref.read(themeUiLocalStateProvider.notifier).toggle(key);
}

void _clearLocal(ProviderContainer ref, Map<String, dynamic> args) {
  final key = args['key'];
  if (key != null && (key is! String || !_settingKeyPattern.hasMatch(key))) {
    return;
  }
  ref.read(themeUiLocalStateProvider.notifier).clear(key as String?);
}

void _toggleSidebar(ProviderContainer ref) {
  final collapsed = ref.read(userPreferencesProvider).sidebarCollapsed;
  ref.read(userPreferencesProvider.notifier).setSidebarCollapsed(!collapsed);
}

void _toggleAside(ProviderContainer ref) {
  final open = ref.read(userPreferencesProvider).asideOpen;
  ref.read(userPreferencesProvider.notifier).setAsideOpen(!open);
}

/// `toggleRegion` names a shell region instead of a specific control, so a
/// theme's own chrome can wire both toggles through one verb. Unknown ids are
/// ignored rather than guessed at.
///
/// `sidebar` and `aside` keep their preference-backed toggles; any other id is
/// resolved against the active shell tree and must name a `collapsible` leaf.
void _toggleRegion(
  BuildContext context,
  ProviderContainer ref,
  Map<String, dynamic> args,
) {
  final id = args['id'];
  if (id is! String || id.isEmpty) return;
  switch (id) {
    case 'sidebar':
      _toggleSidebar(ref);
      return;
    case 'aside':
      _toggleAside(ref);
      return;
  }

  final shell = context.layout.shell;
  if (shell == null) return;
  for (final leaf in shell.root.leaves) {
    if (leaf.effectiveId != id || !leaf.collapsible) continue;
    final key = regionStorageKey(id: id, storageKey: leaf.storageKey);
    final collapsed =
        ref.read(regionCollapseProvider)[key] ?? storedRegionCollapsed(key);
    final next = !collapsed;
    ref.read(regionCollapseProvider.notifier).update(
          (states) => {...states, key: next},
        );
    persistRegionCollapsed(key, next);
    return;
  }
}

Future<void> _copy(ProviderContainer ref, Map<String, dynamic> args) async {
  if (!await _grants(ref, 'clipboard.write')) return;
  final text = args['text'];
  if (text is! String || text.isEmpty) return;
  await Clipboard.setData(
    ClipboardData(
      text: text.length > 8192 ? text.substring(0, 8192) : text,
    ),
  );
}

/// Warms the lyrics cache so a track opens with its lyrics ready.
///
/// A row carrying an `item` warms that track (the renderer's `list` item
/// injection makes this the hover/pre-play verb). Without an item, `scope`
/// picks from the queue: `current`, `next`, or `upcoming` (the next
/// `count` tracks, clamped 1..5, default 3); no scope warms the current
/// and next tracks. All failures are swallowed by the prefetch API — a
/// theme asking early must never fail loudly for a track with no lyrics.
/// Opens the video page for the active track (the theme's "watch video"
/// button). `watchTrack` is decoupled from the audio source; the route key is
/// `track-<id>`, the same one the inline surface and the fullscreen page use.
void _openVideo(BuildContext context, ProviderContainer ref) {
  final track = ref.read(audioPlayerProvider).activeTrack;
  if (track == null) return;
  unawaited(ref.read(videoPlaybackProvider.notifier).watchTrack(track));
  context.navigateTo(VideoRoute(videoId: routeKeyForTrack(track)));
}

Future<void> _prefetchLyrics(
  ProviderContainer ref,
  Map<String, dynamic> args,
) async {
  final raw = _typedItem(args['item']);
  if (raw is SpotubeTrackObject) {
    await prefetchLyrics(ref.read, raw);
    return;
  }

  final queue = ref.read(audioPlayerProvider);
  switch (args['scope']) {
    case 'current':
      await prefetchLyrics(ref.read, queue.activeTrack);
    case 'next':
      await prefetchLyrics(ref.read, queue.trackAtOffset(1));
    case 'upcoming':
      final rawCount = args['count'];
      final count = rawCount is num ? rawCount.toInt().clamp(1, 5) : 3;
      await prefetchLyricsForTracks(ref.read, [
        for (var i = 1; i <= count; i++) queue.trackAtOffset(i),
      ]);
    default:
      await prefetchLyricsForTracks(ref.read, [
        queue.activeTrack,
        queue.trackAtOffset(1),
      ]);
  }
}

/// Re-reads the lists a page owns.
///
/// `library` goes through the saved-library refresher, which owns the
/// signed-in/network guards and the rate-limit budget. `theme` re-resolves
/// the theme payload. Any other scope is a no-op: a theme cannot use a
/// refresh action to invalidate an arbitrary provider.
Future<void> _refresh(ProviderContainer ref, Map<String, dynamic> args) async {
  final scope = args['scope'];
  final target = scope is String && scope.isNotEmpty ? scope : 'library';
  switch (target) {
    case 'library':
    case 'all':
      await ref.read(savedLibraryRefreshProvider).refreshAll();
    case 'theme':
      ref.invalidate(themeDefinitionProvider);
      ref.invalidate(themeUiProvider);
  }
}

/// Asks the collection page for its next page of tracks.
///
/// The host's own track list paginates as it scrolls; a theme that fills
/// `collection.content` renders `collection.tracks` itself, and
/// `onEndReached: {type: loadMore}` is its only way to grow that list. The
/// gates mirror the host list: no next page or a fetch already in flight is a
/// no-op. Outside a collection page there is no scope, so the verb does
/// nothing rather than fail.
void _loadMore(BuildContext context) {
  final pagination = TrackPresentationOptions.maybeOf(context)?.pagination;
  if (pagination == null) return;
  if (!pagination.hasNextPage || pagination.isLoading) return;
  // The end latch fires while a row is building, and fetching more mutates the
  // tracks provider. Do it after the frame: a state write during build is
  // rejected in debug and would leave the list stuck at its first page.
  WidgetsBinding.instance.addPostFrameCallback((_) => pagination.onFetchMore());
}
