// User-configurable shortcuts: the serialized form, the combo captured from a
// real key event, and the recorder widget that captures it.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/l10n/l10n.dart';
import 'package:spotube/models/shortcut/key_shortcut.dart';
import 'package:spotube/modules/settings/shortcut_recorder.dart';

void main() {
  group('KeyShortcut', () {
    test('round-trips through key ids', () {
      const shortcut = KeyShortcut([
        LogicalKeyboardKey.control,
        LogicalKeyboardKey.shift,
        LogicalKeyboardKey.keyL,
      ]);

      expect(KeyShortcut.fromKeyIds(shortcut.keyIds), shortcut);
      expect(shortcut.keyIds, [
        LogicalKeyboardKey.control.keyId,
        LogicalKeyboardKey.shift.keyId,
        LogicalKeyboardKey.keyL.keyId,
      ]);
    });

    test('normalizes side-specific modifiers and sorts them', () {
      final shortcut = KeyShortcut.fromKeyIds([
        LogicalKeyboardKey.keyL.keyId,
        LogicalKeyboardKey.shiftRight.keyId,
        LogicalKeyboardKey.controlLeft.keyId,
      ]);

      expect(
        shortcut,
        const KeyShortcut([
          LogicalKeyboardKey.control,
          LogicalKeyboardKey.shift,
          LogicalKeyboardKey.keyL,
        ]),
      );
    });

    test('rejects unusable payloads', () {
      expect(KeyShortcut.fromKeyIds(const [1, 2, 3]), isNull,
          reason: 'unknown key ids');
      expect(
        KeyShortcut.fromKeyIds([LogicalKeyboardKey.keyL.keyId]),
        isNull,
        reason: 'a bare key would steal typing everywhere',
      );
      expect(
        KeyShortcut.fromKeyIds([
          LogicalKeyboardKey.control.keyId,
          LogicalKeyboardKey.keyL.keyId,
          LogicalKeyboardKey.keyK.keyId,
        ]),
        isNull,
        reason: 'one shortcut has one regular key',
      );
    });

    test('labels modifiers and the key', () {
      expect(
        const KeyShortcut([LogicalKeyboardKey.control, LogicalKeyboardKey.keyG])
            .label,
        'Ctrl + G',
      );
    });
  });

  group('ShortcutRecorder', () {
    Future<void> pumpRecorder(
      WidgetTester tester,
      ValueChanged<KeyShortcut> onChanged, {
      KeyShortcut shortcut = KeyShortcut.clearThemeDefault,
    }) {
      return tester.pumpWidget(
        ShadcnApp(
          localizationsDelegates: const [AppLocalizations.delegate],
          supportedLocales: L10n.all,
          home: Scaffold(
            child: ShortcutRecorder(
              shortcut: shortcut,
              onChanged: onChanged,
            ),
          ),
        ),
      );
    }

    Future<void> record(
        WidgetTester tester, List<LogicalKeyboardKey> keys) async {
      await tester.tap(find.byType(Button));
      await tester.pump();
      for (final key in keys) {
        await tester.sendKeyDownEvent(key);
      }
      await tester.pump();
      for (final key in keys.reversed) {
        await tester.sendKeyUpEvent(key);
      }
    }

    testWidgets('captures the pressed combo', (tester) async {
      KeyShortcut? recorded;
      await pumpRecorder(tester, (shortcut) => recorded = shortcut);

      await record(tester, [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyL,
      ]);

      expect(
        recorded,
        const KeyShortcut([
          LogicalKeyboardKey.control,
          LogicalKeyboardKey.keyL,
        ]),
      );
    });

    testWidgets('Escape cancels without recording', (tester) async {
      KeyShortcut? recorded;
      await pumpRecorder(tester, (shortcut) => recorded = shortcut);

      await record(tester, [LogicalKeyboardKey.escape]);

      expect(recorded, isNull);
      expect(find.text('Ctrl + G'), findsOneWidget);
    });

    testWidgets('a bare key is refused with a hint', (tester) async {
      KeyShortcut? recorded;
      await pumpRecorder(tester, (shortcut) => recorded = shortcut);

      await record(tester, [LogicalKeyboardKey.keyL]);

      expect(recorded, isNull);
      expect(
        find.text('Hold Ctrl, Shift, Alt or Super and press a key'),
        findsOneWidget,
      );
    });
  });
}
