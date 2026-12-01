// The theme reload seam.
//
// A theme switch is not a single atomic state change: the selected plugin
// changes in the database, the static payload / shell palette re-resolve, and
// a `getUi()` theme may still be booting its VM. Reading the definition and
// the UI document independently made every intermediate combination visible
// (old palette + built-in chrome, new palette + old chrome, then a fade).
//
// `activeThemeProvider` is the one place that decides a new theme is whole.
// These tests pin that contract: hold the old pair while either side is
// loading, swap once both settle, clear immediately when the user really has
// no theme, and keep the retained instance for an equal no-op re-resolve.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/services/theme_definition_cache.dart';
import 'package:spotube/utils/built_in_theme_colors.dart';

ThemeDefinition _theme({String? background}) => ThemeDefinition(
      specVersion: 4,
      light: builtInLightThemeColors(),
      dark: builtInDarkThemeColors(),
      background: ThemeBackground(
        source: background == null
            ? ThemeBackgroundSource.none
            : ThemeBackgroundSource.shell,
      ),
    );

const _uiA = ThemeUiDocument(slots: {
  'sidebar.header': ThemeUiSlot(children: [
    {'type': 'text', 'text': 'THEME A'},
  ]),
});

const _uiB = ThemeUiDocument(slots: {
  'sidebar.header': ThemeUiSlot(children: [
    {'type': 'text', 'text': 'THEME B'},
  ]),
});

Future<void> _until(bool Function() done, String what) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!done() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  if (!done()) fail('$what did not happen');
}

void main() {
  test('a new theme waits for its UI document before replacing the pair',
      () async {
    final first = _theme();
    final second = _theme(background: 'shell');
    final nextDefinition = Completer<ThemeDefinition?>();
    final nextUi = Completer<ThemeUiDocument?>();
    final phase = StateProvider<int>((ref) => 0);

    final container = ProviderContainer(
      overrides: [
        themeDefinitionProvider.overrideWith((ref) async {
          if (ref.watch(phase) == 0) return first;
          return nextDefinition.future;
        }),
        themeUiProvider.overrideWith((ref) async {
          if (ref.watch(phase) == 0) return _uiA;
          return nextUi.future;
        }),
        cachedThemeDefinitionProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await _until(
      () => container.read(activeThemeProvider)?.definition == first,
      'the first pair to settle',
    );
    expect(container.read(activeThemeProvider)?.ui, _uiA);

    // The switch starts. Both sides go loading; the old pair must stay.
    container.read(phase.notifier).state = 1;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(
      container.read(activeThemeProvider)?.definition,
      same(first),
      reason: 'a loading definition must not blank the theme',
    );
    expect(container.read(activeThemeProvider)?.ui, _uiA);

    // The palette lands first. Chrome is still old (or would be native if
    // the definition had been swapped alone), so hold the pair.
    nextDefinition.complete(second);
    await _until(
      () => container.read(themeDefinitionProvider).valueOrNull == second,
      'the second definition to settle',
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(
      container.read(activeThemeProvider)?.definition,
      same(first),
      reason: 'palette and chrome must swap together, not palette first',
    );
    expect(container.read(activeThemeProvider)?.ui, _uiA);

    // The UI lands: one coherent swap.
    nextUi.complete(_uiB);
    await _until(
      () => container.read(activeThemeProvider)?.definition == second,
      'the second pair to settle',
    );
    expect(container.read(activeThemeProvider)?.ui, _uiB);
    expect(container.read(activeThemeDefinitionProvider), same(second));
    expect(container.read(effectiveThemeUiProvider), _uiB);
  });

  test('an equal no-op re-resolve keeps the retained definition instance',
      () async {
    final theme = _theme();
    // A fresh, deeply-equal instance: what a shell rewrite with unchanged
    // contents (or a rebuilt static payload) produces.
    final equalCopy = ThemeDefinition.fromJson(theme.toJson());
    expect(equalCopy, theme);
    expect(identical(equalCopy, theme), isFalse);

    final phase = StateProvider<int>((ref) => 0);
    final container = ProviderContainer(
      overrides: [
        themeDefinitionProvider.overrideWith((ref) async {
          return ref.watch(phase) == 0 ? theme : equalCopy;
        }),
        themeUiProvider.overrideWith((ref) async => _uiA),
        cachedThemeDefinitionProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await _until(
      () => container.read(activeThemeProvider)?.definition == theme,
      'the first pair to settle',
    );

    container.read(phase.notifier).state = 1;
    await _until(
      () => container.read(themeDefinitionProvider).valueOrNull == equalCopy,
      'the equal copy to resolve',
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(
      container.read(activeThemeProvider)?.definition,
      same(theme),
      reason: 'an equal payload must not churn ThemeData/presentations',
    );
  });

  test('a settled null clears to the built-in shell', () async {
    final theme = _theme();
    final phase = StateProvider<int>((ref) => 0);
    final container = ProviderContainer(
      overrides: [
        themeDefinitionProvider.overrideWith((ref) async {
          return ref.watch(phase) == 0 ? theme : null;
        }),
        themeUiProvider.overrideWith((ref) async {
          return ref.watch(phase) == 0 ? _uiA : null;
        }),
        cachedThemeDefinitionProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await _until(
      () => container.read(activeThemeProvider)?.definition == theme,
      'the first pair to settle',
    );

    container.read(phase.notifier).state = 1;
    await _until(
      () => container.read(activeThemeProvider) == null,
      'the built-in state',
    );
    expect(container.read(activeThemeDefinitionProvider), isNull);
    expect(container.read(effectiveThemeUiProvider), isNull);
  });
}
