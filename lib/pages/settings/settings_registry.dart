import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart' show IconData, Widget;
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/l10n/l10n.dart';
import 'package:spotube/pages/settings/sections/about.dart';
import 'package:spotube/pages/settings/sections/accounts.dart';
import 'package:spotube/pages/settings/sections/appearance.dart';
import 'package:spotube/pages/settings/sections/desktop.dart';
import 'package:spotube/pages/settings/sections/developers.dart';
import 'package:spotube/pages/settings/sections/downloads.dart';
import 'package:spotube/pages/settings/sections/language_region.dart';
import 'package:spotube/pages/settings/sections/playback.dart';
import 'package:spotube/pages/settings/sections/plugins.dart';
import 'package:spotube/pages/settings/sections/sidebar.dart';
import 'package:spotube/utils/platform.dart';

/// Nested settings destinations a search entry can open directly.
enum SettingsDestination {
  metadataProvider,
  scrobbling,
  equalizer,
  blacklist,
  logs,
  aboutSpotube,
}

/// One settings section: its row on the settings hub and the body of its own
/// page (`/settings/sections/:sectionId`).
class SettingsSectionDef {
  const SettingsSectionDef({
    required this.id,
    required this.icon,
    required this.title,
    required this.keywords,
    required this.builder,
    this.desktopOnly = false,
    this.hiddenOnWeb = false,
  });

  final String id;
  final IconData icon;
  final String Function(AppLocalizations l10n) title;

  /// Extra terms the hub search matches for this section.
  final List<String> keywords;

  /// The section body. Pages pass `showHeading: false` because the titlebar
  /// already names the section.
  final Widget Function() builder;

  final bool desktopOnly;
  final bool hiddenOnWeb;

  bool get available =>
      (!desktopOnly || kIsDesktop) && (!hiddenOnWeb || !kIsWeb);
}

/// Every host settings section, in the order the app offers them by default.
/// A theme's `layout.settings` block reorders or trims this list.
final List<SettingsSectionDef> settingsSections = <SettingsSectionDef>[
  SettingsSectionDef(
    id: 'accounts',
    icon: SpotubeIcons.user,
    title: (l10n) => l10n.account,
    keywords: const [
      'account',
      'login',
      'logout',
      'last.fm',
      'lastfm',
      'scrobble',
      'scrobbling',
    ],
    builder: () => const SettingsAccountSection(showHeading: false),
  ),
  SettingsSectionDef(
    id: 'plugins',
    icon: SpotubeIcons.extensions,
    title: (l10n) => l10n.plugins,
    keywords: const [
      'plugins',
      'plugin system',
      'extensions',
      'metadata',
      'provider',
      'audio source',
      'theme',
      'radio',
      'spotify',
      'install',
      'update',
      'uninstall',
    ],
    builder: () => const SettingsPluginsSection(showHeading: false),
  ),
  SettingsSectionDef(
    id: 'language_region',
    icon: SpotubeIcons.language,
    title: (l10n) => l10n.language_region,
    keywords: const [
      'language',
      'locale',
      'translation',
      'region',
      'market',
      'country',
    ],
    builder: () => const SettingsLanguageRegionSection(showHeading: false),
  ),
  SettingsSectionDef(
    id: 'appearance',
    icon: SpotubeIcons.palette,
    title: (l10n) => l10n.appearance,
    keywords: const [
      'appearance',
      'theme',
      'dark',
      'light',
      'color',
      'accent',
      'layout',
      'splash',
      'transparency',
      'context menu',
    ],
    builder: () => const SettingsAppearanceSection(showHeading: false),
  ),
  SettingsSectionDef(
    id: 'sidebar',
    icon: SpotubeIcons.list,
    title: (l10n) => l10n.sidebar,
    keywords: const [
      'sidebar',
      'navigation',
      'order',
      'pin',
      'pinned',
      'playlist',
    ],
    builder: () => const SettingsSidebarSection(showHeading: false),
  ),
  SettingsSectionDef(
    id: 'playback',
    icon: SpotubeIcons.play,
    title: (l10n) => l10n.playback,
    keywords: const [
      'playback',
      'player',
      'audio',
      'quality',
      'engine',
      'equalizer',
      'visualizer',
      'cache',
      'connect',
    ],
    builder: () => const SettingsPlaybackSection(showHeading: false),
  ),
  SettingsSectionDef(
    id: 'downloads',
    icon: SpotubeIcons.download,
    title: (l10n) => l10n.downloads,
    keywords: const [
      'download',
      'downloads',
      'folder',
      'location',
      'vpn',
    ],
    builder: () => const SettingsDownloadsSection(showHeading: false),
  ),
  SettingsSectionDef(
    id: 'desktop',
    icon: SpotubeIcons.monitor,
    title: (l10n) => l10n.desktop,
    keywords: const [
      'desktop',
      'window',
      'tray',
      'title bar',
      'volume',
      'discord',
      'close',
    ],
    desktopOnly: true,
    builder: () => const SettingsDesktopSection(showHeading: false),
  ),
  SettingsSectionDef(
    id: 'developers',
    icon: SpotubeIcons.logs,
    title: (l10n) => l10n.developers,
    keywords: const ['developers', 'logs', 'debug', 'diagnostics'],
    hiddenOnWeb: true,
    builder: () => const SettingsDevelopersSection(showHeading: false),
  ),
  SettingsSectionDef(
    id: 'about',
    icon: SpotubeIcons.info,
    title: (l10n) => l10n.about,
    keywords: const [
      'about',
      'update',
      'version',
      'donate',
      'sponsor',
      'support',
    ],
    builder: () => const SettingsAboutSection(showHeading: false),
  ),
];

SettingsSectionDef? settingsSectionById(String id) {
  for (final section in settingsSections) {
    if (section.id == id) return section;
  }
  return null;
}

String? settingsSectionTitle(String id, AppLocalizations l10n) =>
    settingsSectionById(id)?.title(l10n);

/// One searchable setting. [destination] null means "open the section page";
/// otherwise the hub opens the nested page directly.
class SettingsSearchEntry {
  const SettingsSearchEntry({
    required this.sectionId,
    required this.label,
    this.keywords = const [],
    this.destination,
    this.icon,
  });

  final String sectionId;
  final String Function(AppLocalizations l10n) label;
  final List<String> keywords;
  final SettingsDestination? destination;
  final IconData? icon;
}

/// The flat index the hub searches. Labels are localized at match time;
/// [keywords] stay English so search keeps working in every locale.
final List<SettingsSearchEntry> settingsSearchEntries = <SettingsSearchEntry>[
  // Plugins
  SettingsSearchEntry(
    sectionId: 'plugins',
    label: (l10n) => l10n.plugins,
    keywords: const [
      'plugins',
      'extensions',
      'metadata',
      'provider',
      'spotify',
      'install',
    ],
    destination: SettingsDestination.metadataProvider,
    icon: SpotubeIcons.extensions,
  ),
  // Account
  SettingsSearchEntry(
    sectionId: 'accounts',
    label: (l10n) => l10n.audio_scrobblers,
    keywords: const ['scrobble', 'scrobbling', 'last.fm', 'lastfm', 'listen'],
    destination: SettingsDestination.scrobbling,
    icon: SpotubeIcons.lastFm,
  ),
  // Language & region
  SettingsSearchEntry(
    sectionId: 'language_region',
    label: (l10n) => l10n.language,
    keywords: const ['language', 'locale', 'translation', 'english'],
  ),
  SettingsSearchEntry(
    sectionId: 'language_region',
    label: (l10n) => l10n.market_place_region,
    keywords: const ['market', 'region', 'country', 'recommendations'],
  ),
  // Appearance
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.layout_mode,
    keywords: const ['layout', 'compact', 'extended', 'adaptive', 'responsive'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.theme,
    keywords: const ['theme', 'dark', 'light', 'system', 'mode', 'brightness'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.accent_color,
    keywords: const ['accent', 'color', 'colour', 'scheme', 'palette'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.theme_transition,
    keywords: const ['transition', 'animation', 'fade'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.theme_transition_duration,
    keywords: const ['transition', 'duration', 'speed'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (_) => 'Featured carousel',
    keywords: const ['featured', 'carousel', 'home', 'fan', 'covers'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.splash_animation,
    keywords: const ['splash', 'animation', 'startup', 'launch'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.splash_duration,
    keywords: const ['splash', 'duration', 'startup', 'launch'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.splash_themed_background,
    keywords: const ['splash', 'background', 'theme', 'startup'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.splash_custom_logo,
    keywords: const ['splash', 'logo', 'image', 'custom', 'startup'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.splash_custom_background,
    keywords: const ['splash', 'background', 'image', 'custom', 'startup'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.context_menu,
    keywords: const ['context', 'menu', 'right click', 'items'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.theme_settings,
    keywords: const ['theme', 'settings', 'plugin'],
  ),
  // Sidebar
  SettingsSearchEntry(
    sectionId: 'sidebar',
    label: (l10n) => l10n.sidebar_order,
    keywords: const ['sidebar', 'order', 'reorder', 'navigation'],
  ),
  SettingsSearchEntry(
    sectionId: 'sidebar',
    label: (l10n) => l10n.pinned_playlists,
    keywords: const ['sidebar', 'pin', 'pinned', 'playlists', 'stations'],
  ),
  SettingsSearchEntry(
    sectionId: 'sidebar',
    label: (l10n) => l10n.reset_sidebar,
    keywords: const ['sidebar', 'reset', 'restore', 'default'],
  ),
  // Playback
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.youtube_engine,
    keywords: const ['engine', 'youtube', 'yt-dlp', 'newpipe', 'extractor'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.source_priority,
    keywords: const ['source', 'priority', 'order', 'plugin', 'engine'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.player_position,
    keywords: const ['player', 'position', 'dock', 'bottom bar', 'layout'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.player_visualizer,
    keywords: const ['visualizer', 'spectrum', 'bars', 'player'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.player_visualizer_style,
    keywords: const ['visualizer', 'style', 'bars', 'wave', 'dots'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.player_visualizer_brightness,
    keywords: const ['visualizer', 'brightness', 'opacity'],
  ),
  SettingsSearchEntry(
    sectionId: 'appearance',
    label: (l10n) => l10n.player_visualizer_fade,
    keywords: const ['visualizer', 'fade', 'gradient'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.streaming_music_format,
    keywords: const ['streaming', 'format', 'container', 'codec'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.streaming_music_quality,
    keywords: const ['streaming', 'quality', 'bitrate'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.download_music_format,
    keywords: const ['download', 'format', 'container', 'codec'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.download_music_quality,
    keywords: const ['download', 'quality', 'bitrate'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.auto_download_quality,
    keywords: const ['download', 'quality', 'automatic', 'auto'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.cache_music,
    keywords: const ['cache', 'offline', 'storage', 'disk'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (_) => 'Music cache limit',
    keywords: const ['cache', 'limit', 'size', 'storage', 'cleanup'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.blacklist,
    keywords: const ['blacklist', 'block', 'hide', 'exclude'],
    destination: SettingsDestination.blacklist,
    icon: SpotubeIcons.playlistRemove,
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.normalize_audio,
    keywords: const ['normalize', 'volume', 'loudness', 'audio'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.equalizer,
    keywords: ['equalizer', 'eq', 'bass', 'treble', 'audio', 'spatial', 'mono'],
    destination: SettingsDestination.equalizer,
    icon: SpotubeIcons.equalizer,
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.endless_playback,
    keywords: const ['endless', 'autoplay', 'queue', 'radio', 'repeat'],
  ),
  SettingsSearchEntry(
    sectionId: 'playback',
    label: (l10n) => l10n.enable_connect,
    keywords: const ['connect', 'remote', 'port', 'server', 'device'],
  ),
  // Downloads
  SettingsSearchEntry(
    sectionId: 'downloads',
    label: (l10n) => l10n.download_location,
    keywords: const ['download', 'location', 'folder', 'directory', 'path'],
  ),
  SettingsSearchEntry(
    sectionId: 'downloads',
    label: (l10n) => l10n.automatic_vpn,
    keywords: const ['vpn', 'automatic', 'tunnel', 'network'],
  ),
  SettingsSearchEntry(
    sectionId: 'downloads',
    label: (l10n) => l10n.vpn_connection,
    keywords: const ['vpn', 'connection', 'tunnel', 'device'],
  ),
  SettingsSearchEntry(
    sectionId: 'downloads',
    label: (l10n) => l10n.vpn_auto_disconnect,
    keywords: const ['vpn', 'disconnect', 'automatic'],
  ),
  // Desktop
  SettingsSearchEntry(
    sectionId: 'desktop',
    label: (l10n) => l10n.close_behavior,
    keywords: const ['close', 'tray', 'minimize', 'window'],
  ),
  SettingsSearchEntry(
    sectionId: 'desktop',
    label: (l10n) => l10n.volume_control,
    keywords: const ['volume', 'control', 'slider', 'hover'],
  ),
  SettingsSearchEntry(
    sectionId: 'desktop',
    label: (l10n) => l10n.show_tray_icon,
    keywords: const ['tray', 'icon', 'system tray'],
  ),
  SettingsSearchEntry(
    sectionId: 'desktop',
    label: (l10n) => l10n.use_system_title_bar,
    keywords: const ['title bar', 'window', 'system', 'native'],
  ),
  SettingsSearchEntry(
    sectionId: 'desktop',
    label: (l10n) => l10n.discord_rich_presence,
    keywords: const ['discord', 'presence', 'rich presence', 'status'],
  ),
  SettingsSearchEntry(
    sectionId: 'desktop',
    label: (l10n) => l10n.shortcut_clear_theme,
    keywords: const [
      'shortcut',
      'keyboard',
      'key',
      'ctrl',
      'theme',
      'clear',
      'unselect',
    ],
  ),
  // Developers
  SettingsSearchEntry(
    sectionId: 'developers',
    label: (l10n) => l10n.logs,
    keywords: const ['logs', 'debug', 'diagnostics', 'errors'],
    destination: SettingsDestination.logs,
    icon: SpotubeIcons.logs,
  ),
  // About
  SettingsSearchEntry(
    sectionId: 'about',
    label: (l10n) => l10n.check_for_updates,
    keywords: const ['update', 'updates', 'version', 'check'],
  ),
  SettingsSearchEntry(
    sectionId: 'about',
    label: (l10n) => l10n.about_spotube,
    keywords: const ['about', 'version', 'credits', 'license'],
    destination: SettingsDestination.aboutSpotube,
    icon: SpotubeIcons.info,
  ),
  SettingsSearchEntry(
    sectionId: 'about',
    label: (l10n) => l10n.please_sponsor,
    keywords: const ['donate', 'sponsor', 'support', 'opencollective', 'heart'],
  ),
];
