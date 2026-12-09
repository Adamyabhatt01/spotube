// The action vocabulary is closed at parse time: an installed theme is not
// validated against this checkout, so an unknown verb must never reach the
// dispatcher. A verb the dispatcher handles but `knownTypes` forgets is
// silently dead in the UI - `openVideo` was exactly that.
import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/modules/theme_ui/theme_ui_action.dart';

void main() {
  test('every verb the shell uses parses', () {
    for (final type in [
      'openQueue',
      'openVideo',
      'openLyrics',
      'toggleAside',
      'playPause',
      'loadMore',
    ]) {
      final action = ThemeUiAction.tryParse({'type': type});
      expect(action, isNotNull, reason: type);
      expect(action!.type, type);
    }
  });

  test('an unknown verb is dropped, not passed through', () {
    expect(ThemeUiAction.tryParse({'type': 'openHologram'}), isNull);
    expect(ThemeUiAction.tryParse({'type': 42}), isNull);
    expect(ThemeUiAction.tryParse(const {}), isNull);
  });
}
