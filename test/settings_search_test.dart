import 'package:flutter_test/flutter_test.dart';
import 'package:spotube/pages/settings/settings_registry.dart';
import 'package:spotube/pages/settings/settings_search.dart';

SettingsSearchItem item(
  String label, {
  String section = 'playback',
  String sectionTitle = 'Playback',
  List<String> keywords = const [],
}) {
  return SettingsSearchItem(
    id: label,
    sectionId: section,
    sectionTitle: sectionTitle,
    label: label,
    keywords: keywords,
  );
}

void main() {
  group('searchSettings', () {
    test('an empty query returns no rows', () {
      expect(searchSettings('', [item('Equalizer')]), isEmpty);
      expect(searchSettings('   ', [item('Equalizer')]), isEmpty);
    });

    test('every query token must match', () {
      final items = [
        item('Music cache limit', keywords: ['cache', 'storage'])
      ];
      expect(searchSettings('music cache', items), hasLength(1));
      expect(searchSettings('music vpn', items), isEmpty);
    });

    test('a label prefix outranks a keyword-only match', () {
      final items = [
        item('Cache music', keywords: ['offline']),
        item('Download location', keywords: ['cache']),
      ];
      expect(searchSettings('cache', items).first.label, 'Cache music');
    });

    test('keyword aliases are searchable', () {
      final items = [
        item('Equalizer', keywords: ['bass', 'treble'])
      ];
      expect(searchSettings('treble', items).single.label, 'Equalizer');
    });

    test('matching is case and whitespace insensitive', () {
      final items = [item('Discord Rich Presence')];
      expect(searchSettings('  DISCORD   rich ', items), hasLength(1));
    });

    test('ties keep the given order', () {
      final items = [item('Alpha'), item('Alpine'), item('Beta')];
      expect(
        searchSettings('al', items).map((e) => e.label),
        ['Alpha', 'Alpine'],
      );
    });
  });

  group('settings registry', () {
    test('section ids are unique', () {
      final ids = settingsSections.map((s) => s.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('every search entry targets a registered section', () {
      final ids = settingsSections.map((s) => s.id).toSet();
      for (final entry in settingsSearchEntries) {
        expect(ids, contains(entry.sectionId), reason: entry.sectionId);
      }
    });
  });
}
