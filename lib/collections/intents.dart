import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotube/collections/routes.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/modules/player/player_controls.dart';
import 'package:spotube/modules/search/search_term.dart';
import 'package:spotube/provider/audio_player/audio_player_port.dart';
import 'package:spotube/provider/audio_player/querying_track_info.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';
import 'package:spotube/utils/platform.dart';

class PlayPauseIntent extends Intent {
  final WidgetRef ref;
  const PlayPauseIntent(this.ref);
}

class PlayPauseAction extends Action<PlayPauseIntent> {
  @override
  invoke(PlayPauseIntent intent) async {
    if (PlayerControls.focusNode.canRequestFocus) {
      PlayerControls.focusNode.requestFocus();
    }

    final player = intent.ref.read(audioPlayerPortProvider);
    if (!player.isPlaying) {
      await player.resume();
    } else {
      await player.pause();
    }
    return null;
  }
}

class NavigationIntent extends Intent {
  final AppRouter router;
  final String path;
  const NavigationIntent(this.router, this.path);
}

class NavigationAction extends Action<NavigationIntent> {
  @override
  invoke(intent) {
    intent.router.navigateNamed(intent.path);
    return null;
  }
}

enum HomeTabs {
  browse,
  search,

  lyrics,
  userPlaylists,
  userArtists,
  userAlbums,
  userLocalLibrary,
  userDownloads,
}

class HomeTabIntent extends Intent {
  final AppRouter router;
  final HomeTabs tab;
  final WidgetRef? ref;
  const HomeTabIntent(this.router, {required this.tab, this.ref});
}

class HomeTabAction extends Action<HomeTabIntent> {
  @override
  invoke(intent) {
    final router = intent.router;
    switch (intent.tab) {
      case HomeTabs.browse:
        router.navigate(const HomeRoute());
        break;
      case HomeTabs.search:
        // No Search page anymore: reveal Browse and ask its search field
        // for focus (counter, so repeated presses re-fire). Without a ref
        // (unfocused-context invocation) this degrades to plain Browse.
        router.navigate(const HomeRoute());
        final ref = intent.ref;
        if (ref != null) {
          ref.read(homeSearchFocusRequestProvider.notifier).state++;
        }
        break;
      case HomeTabs.lyrics:
        router.navigate(const LyricsRoute());
        break;
      case HomeTabs.userPlaylists:
        router.navigate(const UserPlaylistsRoute());
        break;
      case HomeTabs.userArtists:
        router.navigate(const UserArtistsRoute());
        break;
      case HomeTabs.userAlbums:
        router.navigate(const UserAlbumsRoute());
        break;
      case HomeTabs.userLocalLibrary:
        router.navigate(const UserLocalLibraryRoute());
        break;
      case HomeTabs.userDownloads:
        router.navigate(const UserDownloadsRoute());
        break;
    }
    return null;
  }
}

class SeekIntent extends Intent {
  final WidgetRef ref;
  final bool forward;
  const SeekIntent(this.ref, this.forward);
}

class SeekAction extends Action<SeekIntent> {
  @override
  invoke(intent) async {
    final isResolvingActiveTrack =
        intent.ref.read(isResolvingActiveTrackProvider);
    if (isResolvingActiveTrack) {
      DirectionalFocusAction().invoke(
        DirectionalFocusIntent(
          intent.forward ? TraversalDirection.right : TraversalDirection.left,
        ),
      );
      return null;
    }
    final player = intent.ref.read(audioPlayerPortProvider);
    final position = player.position.inSeconds;
    await player.seek(
      Duration(
        seconds: intent.forward ? position + 5 : position - 5,
      ),
    );
    return null;
  }
}

class ToggleSidebarIntent extends Intent {
  final WidgetRef ref;
  const ToggleSidebarIntent(this.ref);
}

class ToggleSidebarAction extends Action<ToggleSidebarIntent> {
  @override
  invoke(ToggleSidebarIntent intent) {
    final notifier = intent.ref.read(userPreferencesProvider.notifier);
    final collapsed = intent.ref.read(userPreferencesProvider).sidebarCollapsed;
    notifier.setSidebarCollapsed(!collapsed);
    return null;
  }
}

class ToggleAsideIntent extends Intent {
  final WidgetRef ref;
  const ToggleAsideIntent(this.ref);
}

class ToggleAsideAction extends Action<ToggleAsideIntent> {
  @override
  invoke(ToggleAsideIntent intent) {
    final notifier = intent.ref.read(userPreferencesProvider.notifier);
    final open = intent.ref.read(userPreferencesProvider).asideOpen;
    notifier.setAsideOpen(!open);
    return null;
  }
}

class ClearThemeIntent extends Intent {
  final WidgetRef ref;
  const ClearThemeIntent(this.ref);
}

/// Unselects the active theme plugin and falls back to the built-in shell.
///
/// The shortcut only deselects: the plugin row and its files stay installed,
/// so picking the theme again in Settings is all it takes to restore it.
class ClearThemeAction extends Action<ClearThemeIntent> {
  @override
  Future<void> invoke(ClearThemeIntent intent) async {
    await intent.ref
        .read(metadataPluginsProvider.notifier)
        .clearDefaultThemePlugin();
  }
}

class CloseAppIntent extends Intent {}

class CloseAppAction extends Action<CloseAppIntent> {
  @override
  invoke(intent) {
    if (kIsDesktop) {
      exit(0);
    } else {
      SystemNavigator.pop();
    }
    return null;
  }
}
