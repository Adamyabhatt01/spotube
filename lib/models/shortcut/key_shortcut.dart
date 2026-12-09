import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:spotube/utils/platform.dart';

/// One user-configurable keyboard shortcut.
///
/// A shortcut is a set of logical keys held together: zero or more modifiers
/// plus exactly one regular key. Left/right modifier variants are normalized
/// to the generic key, so a combo captured from a real key event compares
/// equal to the [LogicalKeySet] the app registers (which names `control`, not
/// `controlLeft`).
class KeyShortcut {
  const KeyShortcut(this.keys);

  /// Default for "unselect the active theme".
  static const clearThemeDefault = KeyShortcut([
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.keyG,
  ]);

  /// Modifiers in display order; also the order used when serializing.
  static const modifierOrder = <LogicalKeyboardKey>[
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.meta,
  ];

  /// Modifiers first, then the one regular key.
  final List<LogicalKeyboardKey> keys;

  /// The set the app's `Shortcuts` map is keyed by.
  LogicalKeySet get keySet => LogicalKeySet.fromSet(keys.toSet());

  /// Stable ids for persistence ([LogicalKeyboardKey.keyId]).
  List<int> get keyIds => [for (final key in keys) key.keyId];

  /// Human-readable form, e.g. `Ctrl + Shift + L`.
  String get label => [
        for (final key in keys) _keyLabel(key),
      ].join(' + ');

  static String _keyLabel(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.control) return 'Ctrl';
    if (key == LogicalKeyboardKey.shift) return 'Shift';
    if (key == LogicalKeyboardKey.alt) return 'Alt';
    if (key == LogicalKeyboardKey.meta) return kIsMacOS ? 'Cmd' : 'Super';
    final label = key.keyLabel.trim();
    return label.isEmpty ? (key.debugName ?? 'Key') : label;
  }

  /// Collapses the side-specific modifier keys onto their generic key.
  static LogicalKeyboardKey normalize(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight) {
      return LogicalKeyboardKey.control;
    }
    if (key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight) {
      return LogicalKeyboardKey.shift;
    }
    if (key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight) {
      return LogicalKeyboardKey.alt;
    }
    if (key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight) {
      return LogicalKeyboardKey.meta;
    }
    return key;
  }

  static bool isModifier(LogicalKeyboardKey key) =>
      modifierOrder.contains(normalize(key));

  /// The combo a key-down event completes, or null while it is still
  /// incomplete.
  ///
  /// Modifier-only presses return null so the recorder keeps waiting. A
  /// regular key with no modifier also returns null: registering it globally
  /// would steal that key from every text field. [modifierMissing] tells the
  /// caller which of the two happened.
  static KeyShortcut? fromKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return null;
    final key = normalize(event.logicalKey);
    if (isModifier(key)) return null;

    final pressed = {
      for (final held in HardwareKeyboard.instance.logicalKeysPressed)
        normalize(held),
      key,
    };
    final modifiers = [
      for (final modifier in modifierOrder)
        if (pressed.contains(modifier)) modifier,
    ];
    if (modifiers.isEmpty) return null;
    return KeyShortcut([...modifiers, key]);
  }

  /// Rebuilds a shortcut from persisted ids, or null when the payload is
  /// unusable (an unknown key id, no modifier, or more than one regular key).
  static KeyShortcut? fromKeyIds(Iterable<int> ids) {
    final modifiers = <LogicalKeyboardKey>[];
    LogicalKeyboardKey? regular;
    for (final id in ids) {
      final key = LogicalKeyboardKey.findKeyByKeyId(id);
      if (key == null) return null;
      final normalized = normalize(key);
      if (isModifier(normalized)) {
        if (!modifiers.contains(normalized)) modifiers.add(normalized);
      } else if (regular == null) {
        regular = normalized;
      } else {
        return null;
      }
    }
    if (regular == null || modifiers.isEmpty) return null;
    modifiers.sort(
      (a, b) => modifierOrder.indexOf(a).compareTo(modifierOrder.indexOf(b)),
    );
    return KeyShortcut([...modifiers, regular]);
  }

  @override
  bool operator ==(Object other) {
    if (other is! KeyShortcut) return false;
    final mine = keyIds;
    final theirs = other.keyIds;
    if (mine.length != theirs.length) return false;
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != theirs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(keyIds);
}
