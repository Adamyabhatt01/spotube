import 'dart:math' as math;

import 'package:flutter/widgets.dart' show IconData;

/// One row the settings search can return.
///
/// [onOpen] is the hub's action and is ignored by the matcher, so ranking can
/// be tested without a widget tree.
class SettingsSearchItem {
  const SettingsSearchItem({
    required this.id,
    required this.sectionId,
    required this.sectionTitle,
    required this.label,
    this.keywords = const [],
    this.icon,
    this.onOpen,
  });

  final String id;
  final String sectionId;
  final String sectionTitle;
  final String label;
  final List<String> keywords;
  final IconData? icon;
  final void Function()? onOpen;
}

/// Lowercases, trims and collapses whitespace so matching is predictable for
/// every locale the app ships.
String normalizeSettingsQuery(String value) =>
    value.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');

/// Ranks [items] against [query].
///
/// Every query token must appear somewhere in the item (label, section title
/// or a keyword); the score then prefers a label that starts with the query
/// over one that merely contains it, and a keyword match last. Ties keep the
/// caller's order, so the result is deterministic.
List<SettingsSearchItem> searchSettings(
  String query,
  List<SettingsSearchItem> items,
) {
  final normalized = normalizeSettingsQuery(query);
  if (normalized.isEmpty) return const [];
  final tokens = normalized.split(' ');

  final matches = <(int, SettingsSearchItem, int)>[];
  for (var index = 0; index < items.length; index++) {
    final item = items[index];
    final label = normalizeSettingsQuery(item.label);
    final section = normalizeSettingsQuery(item.sectionTitle);
    final haystack = [
      label,
      section,
      ...item.keywords.map(normalizeSettingsQuery),
    ].join(' ');
    if (!tokens.every(haystack.contains)) continue;
    matches.add((index, item, _score(label, section, tokens, item)));
  }

  matches.sort((a, b) {
    final byScore = b.$3.compareTo(a.$3);
    return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
  });

  return [for (final match in matches) match.$2];
}

int _score(
  String label,
  String section,
  List<String> tokens,
  SettingsSearchItem item,
) {
  final query = tokens.join(' ');
  var score = 0;

  if (label == query) {
    score = 120;
  } else if (label.startsWith(query)) {
    score = 100;
  } else if (label.split(' ').any((word) => word.startsWith(query))) {
    score = 80;
  } else if (label.contains(query)) {
    score = 60;
  } else if (section.startsWith(query)) {
    score = 10;
  }

  for (final keyword in item.keywords) {
    final normalized = normalizeSettingsQuery(keyword);
    if (normalized == query) {
      score = math.max(score, 50);
    } else if (normalized.startsWith(query)) {
      score = math.max(score, 40);
    } else if (normalized.contains(query)) {
      score = math.max(score, 20);
    }
  }

  // A small edge when every token lands in the label itself, not just in
  // scattered keywords.
  if (tokens.every(label.contains)) score += 5;
  return score;
}
