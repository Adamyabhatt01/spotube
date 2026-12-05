import 'dart:async';

import 'package:riverpod/riverpod.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/database/database.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/services/metadata/library_snapshot.dart';
import 'package:spotube/services/metadata/metadata.dart';

class MetadataPluginAuthenticatedNotifier extends AsyncNotifier<bool> {
  @override
  FutureOr<bool> build() async {
    final defaultPluginConfig = ref.watch(metadataPluginsProvider);
    if (defaultPluginConfig.asData?.value.defaultMetadataPluginConfig?.abilities
            .contains(PluginAbilities.authentication) !=
        true) {
      return false;
    }

    final defaultPlugin = await ref.watch(metadataPluginProvider.future);
    if (defaultPlugin == null) {
      return false;
    }

    // The plugin reads its stored credentials asynchronously, and until it
    // has, `isAuthenticated()` answers false. Publishing that as the truth
    // and correcting it a moment later rebuilt every provider that watches
    // this one — the saved lists among them — which re-read the whole
    // library for nothing and threw away whatever the library sync was in
    // the middle of.
    //
    // So wait for the credentials to land before answering. The wait is
    // short (the plugin reads them from local storage) and bounded: a
    // plugin that never says is treated as "loaded", which is the older,
    // less careful behaviour.
    //
    // The first published answer is *settled*, never a transient `false`
    // corrected a moment later: see [_settledAuthenticated].
    await _awaitCredentials(defaultPlugin);

    final sub = defaultPlugin.auth.authStateStream.listen((event) {
      // Account boundary: cached library snapshots belong to whoever was
      // signed in before, so drop them on explicit login/logout. "recovered"
      // and "refreshed" keep the same account and must not evict them.
      if (event is Map &&
          (event['type'] == 'login' || event['type'] == 'logout')) {
        unawaited(clearLibrarySnapshots(ref.read(databaseProvider)));
      }

      // Only a change of the *answer* is a change.
      //
      // A token refresh ("refreshed") and a recovered session ("recovered")
      // re-emit the same value, and writing it again rebuilds every provider
      // that watches this one — the saved lists among them. That re-reads
      // the whole library for nothing, and on a rejected token it loops:
      // read → 401 → refresh the token → rebuild → read → 401 → …
      // The library never settled, and never got the new rows.
      final authenticated = _readAuthenticated(defaultPlugin);
      if (state.value != authenticated) {
        state = AsyncData(authenticated);
      }
    });

    ref.onDispose(() {
      sub.cancel();
    });

    return _settledAuthenticated(defaultPlugin);
  }

  /// Reads the plugin's answer without ever letting it throw.
  ///
  /// `MetadataAuthEndpoint.isAuthenticated` already maps a throwing plugin to
  /// `false`, but this is defence in depth for the listener path: a plugin
  /// whose `isAuthenticated()` raises (e.g. a corrupt stored token) must not
  /// become an unhandled async error, it is simply "not authenticated".
  bool _readAuthenticated(MetadataPlugin plugin) {
    try {
      return plugin.auth.isAuthenticated();
    } catch (_) {
      return false;
    }
  }

  /// The answer to publish once the plugin has read its stored credentials.
  ///
  /// A stored access token that is expired *or* corrupt must not surface as a
  /// transient signed-out that a moment later corrects itself, nor as a
  /// permanently signed-out state when the session is actually recoverable.
  /// The plugin tries to re-mint from stored cookies on its own; we wait,
  /// briefly, for that to settle, and if it still isn't authenticated we ask
  /// once, explicitly. Failure is honest `false`, never a throw.
  Future<bool> _settledAuthenticated(MetadataPlugin plugin) async {
    if (_readAuthenticated(plugin)) return true;

    // (a) The plugin may already be running its own startup
    //     `refreshCredentials()`. Wait, bounded, for `recovered`/`refreshed`.
    final fromPlugin = await _awaitAuthEvent(plugin, _settleCeiling);
    if (fromPlugin) return true;

    // (b) The plugin could not self-heal — e.g. its own `isExpired()` rejected
    //     a corrupt stored token before starting a refresh. Ask once; if it
    //     still can't, the session is genuinely not authenticated.
    try {
      await plugin.auth.refresh();
    } catch (_) {
      // honest signed-out below; never a throw
    }
    return _readAuthenticated(plugin);
  }

  static const _settleCeiling = Duration(seconds: 2);

  /// Resolves `true` on a `recovered`/`refreshed` auth event that leaves the
  /// plugin authenticated, `false` on `logout`, or `false` at [ceiling].
  Future<bool> _awaitAuthEvent(MetadataPlugin plugin, Duration ceiling) async {
    if (_readAuthenticated(plugin)) return true;

    final completer = Completer<bool>();
    final sub = plugin.auth.authStateStream.listen((event) {
      if (event is! Map) return;
      final type = event['type'];
      if (type != 'recovered' && type != 'refreshed' && type != 'logout') {
        return;
      }
      if (!completer.isCompleted) {
        completer.complete(_readAuthenticated(plugin));
      }
    });

    try {
      return await completer.future.timeout(ceiling, onTimeout: () => false);
    } finally {
      sub.cancel();
    }
  }

  /// Waits until the plugin has read its stored credentials.
  ///
  /// Bounded: a plugin that never answers is treated as loaded, which is the
  /// older and less careful behaviour — but a hang here would hold the whole
  /// library hostage.
  Future<void> _awaitCredentials(MetadataPlugin plugin) async {
    const step = Duration(milliseconds: 50);
    const ceiling = Duration(seconds: 3);

    var waited = Duration.zero;
    while (waited < ceiling) {
      if (plugin.auth.isCredentialsLoaded()) return;
      await Future<void>.delayed(step);
      waited += step;
    }
  }
}

final metadataPluginAuthenticatedProvider =
    AsyncNotifierProvider<MetadataPluginAuthenticatedNotifier, bool>(
  MetadataPluginAuthenticatedNotifier.new,
);

/// The account the app is signed in as — and nothing else.
///
/// The saved lists watch this rather than
/// [metadataPluginAuthenticatedProvider] itself. The auth provider's *state*
/// goes "unknown" for a moment every time the plugin is reloaded — which
/// happens at startup, when the bundled plugins are seeded and the default
/// handover runs — and every one of those flaps rebuilt the saved lists.
/// A rebuild re-read the whole library for nothing, and it threw away
/// whatever the library sync was in the middle of, so the sync never landed.
///
/// This provider answers with the last *settled* answer, so it changes only
/// when the account does.
class MetadataAccountNotifier extends Notifier<bool> {
  bool _last = false;

  @override
  bool build() {
    final auth = ref.watch(metadataPluginAuthenticatedProvider);

    // A state that is not a settled answer is not an answer: keep the last
    // one rather than flapping to "signed out" and back.
    final settled = auth.whenOrNull(data: (value) => value);
    if (settled != null) _last = settled;

    return _last;
  }
}

final metadataAccountProvider = NotifierProvider<MetadataAccountNotifier, bool>(
    MetadataAccountNotifier.new);

class AudioSourcePluginAuthenticatedNotifier extends AsyncNotifier<bool> {
  @override
  FutureOr<bool> build() async {
    final defaultPluginConfig = ref.watch(metadataPluginsProvider);
    if (defaultPluginConfig
            .asData?.value.defaultAudioSourcePluginConfig?.abilities
            .contains(PluginAbilities.authentication) !=
        true) {
      return false;
    }

    final defaultPlugin = await ref.watch(audioSourcePluginProvider.future);
    if (defaultPlugin == null) {
      return false;
    }

    final sub = defaultPlugin.auth.authStateStream.listen((event) {
      state = AsyncData(defaultPlugin.auth.isAuthenticated());
    });

    ref.onDispose(() {
      sub.cancel();
    });

    return defaultPlugin.auth.isAuthenticated();
  }
}

final audioSourcePluginAuthenticatedProvider =
    AsyncNotifierProvider<AudioSourcePluginAuthenticatedNotifier, bool>(
  AudioSourcePluginAuthenticatedNotifier.new,
);
