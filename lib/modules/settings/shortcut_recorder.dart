import 'package:flutter/services.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/models/shortcut/key_shortcut.dart';

/// Button that records the next key combination the user presses.
///
/// Recording takes keyboard focus and swallows every key event, so pressing
/// the shortcut being edited cannot fire the app-wide action behind it.
/// Modifier-only presses keep it waiting; Escape cancels; losing focus
/// cancels too. A regular key without a modifier is refused - a global
/// bare-key shortcut would steal typing from every text field.
class ShortcutRecorder extends StatefulWidget {
  const ShortcutRecorder({
    super.key,
    required this.shortcut,
    required this.onChanged,
  });

  final KeyShortcut shortcut;
  final ValueChanged<KeyShortcut> onChanged;

  @override
  State<ShortcutRecorder> createState() => _ShortcutRecorderState();
}

class _ShortcutRecorderState extends State<ShortcutRecorder> {
  final _focusNode = FocusNode(debugLabel: 'shortcut-recorder');
  bool _recording = false;
  bool _needsModifier = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _start() {
    setState(() {
      _recording = true;
      _needsModifier = false;
    });
    _focusNode.requestFocus();
  }

  void _stop() {
    if (!_recording) return;
    setState(() {
      _recording = false;
      _needsModifier = false;
    });
    _focusNode.unfocus();
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (!_recording) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.handled;

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _stop();
      return KeyEventResult.handled;
    }

    final shortcut = KeyShortcut.fromKeyEvent(event);
    if (shortcut == null) {
      // A modifier alone is the first half of a combo: keep waiting. A
      // regular key with no modifier is refused with a hint.
      if (!KeyShortcut.isModifier(event.logicalKey)) {
        setState(() => _needsModifier = true);
      }
      return KeyEventResult.handled;
    }

    _stop();
    widget.onChanged(shortcut);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final text = _recording
        ? (_needsModifier
            ? context.l10n.shortcut_hold_modifier
            : context.l10n.shortcut_press_keys)
        : widget.shortcut.label;

    return Focus(
      focusNode: _focusNode,
      onKeyEvent: _onKeyEvent,
      onFocusChange: (hasFocus) {
        if (!hasFocus) _stop();
      },
      child: Button(
        style: ButtonVariance.outline,
        onPressed: _start,
        child: Text(text),
      ),
    );
  }
}
