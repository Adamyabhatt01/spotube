import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/shortcut/key_shortcut.dart';
import 'package:spotube/services/kv_store/kv_store.dart';

/// The shortcut that unselects the active theme plugin.
///
/// Persisted in the KV store, so a change applies immediately (the app's
/// `Shortcuts` map watches this provider) and survives a restart.
class ClearThemeShortcutNotifier extends Notifier<KeyShortcut> {
  @override
  KeyShortcut build() {
    final stored = KVStoreService.clearThemeShortcut;
    if (stored == null) return KeyShortcut.clearThemeDefault;
    return KeyShortcut.fromKeyIds(stored) ?? KeyShortcut.clearThemeDefault;
  }

  Future<void> set(KeyShortcut shortcut) async {
    state = shortcut;
    await KVStoreService.setClearThemeShortcut(shortcut.keyIds);
  }

  Future<void> reset() async {
    state = KeyShortcut.clearThemeDefault;
    await KVStoreService.setClearThemeShortcut(const []);
  }
}

final clearThemeShortcutProvider =
    NotifierProvider<ClearThemeShortcutNotifier, KeyShortcut>(
  ClearThemeShortcutNotifier.new,
);
