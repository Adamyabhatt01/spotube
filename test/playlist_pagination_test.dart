// Regression pins for walking a plugin playlist past its first page.
//
// A playlist is fetched 20 tracks at a time and the next page is requested
// when the list reaches its end. These tests pin the merge, the stop rules and
// the full-page continuation that keeps a plugin which under-reports
// `hasMore` from silently capping the list at 20.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:spotube/models/metadata/metadata.dart';
import 'package:spotube/provider/metadata_plugin/tracks/playlist.dart';
import 'package:spotube/provider/metadata_plugin/utils/paginated.dart';

SpotubePaginationResponseObject<String> _page(
  List<String> items, {
  required bool hasMore,
  int? nextOffset,
  int limit = 20,
}) {
  return SpotubePaginationResponseObject<String>(
    limit: limit,
    nextOffset: nextOffset,
    total: items.length,
    hasMore: hasMore,
    items: items,
  );
}

class _ScriptedList extends PaginatedAsyncNotifier<String> {
  _ScriptedList(this.initial, this.pages);

  final SpotubePaginationResponseObject<String> initial;
  final List<SpotubePaginationResponseObject<String>> pages;
  final List<(int, int)> requests = [];
  int _call = 0;

  @override
  Future<SpotubePaginationResponseObject<String>> build() async => initial;

  @override
  Future<SpotubePaginationResponseObject<String>> fetch(
    int offset,
    int limit,
  ) async {
    requests.add((offset, limit));
    return pages[_call++];
  }
}

final _listProvider = AsyncNotifierProvider<_ScriptedList,
    SpotubePaginationResponseObject<String>>(
  () => throw UnimplementedError('override with a scripted instance'),
);

Future<(_ScriptedList, ProviderContainer)> _setup(
  SpotubePaginationResponseObject<String> initial,
  List<SpotubePaginationResponseObject<String>> pages,
) async {
  final notifier = _ScriptedList(initial, pages);
  final container = ProviderContainer(
    overrides: [_listProvider.overrideWith(() => notifier)],
  );
  await container.read(_listProvider.future);
  return (notifier, container);
}

void main() {
  test('loading more appends pages past the first 20', () async {
    final (list, container) = await _setup(
      _page(List.generate(20, (i) => 't$i'), hasMore: true, nextOffset: 20),
      [
        _page(List.generate(20, (i) => 't${20 + i}'),
            hasMore: true, nextOffset: 40),
        _page(List.generate(5, (i) => 't${40 + i}'), hasMore: false),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(_listProvider).value!.items, hasLength(20));
    await list.fetchMore();
    await list.fetchMore();

    expect(container.read(_listProvider).value!.items, hasLength(45));
    expect(list.requests, [(20, 20), (40, 20)]);
  });

  test('a page that adds nothing stops the walk', () async {
    // A plugin that ignores `offset`: every page is the same 20 rows while it
    // keeps claiming there is more. The list must stop instead of asking
    // forever.
    final repeated = List.generate(20, (i) => 't$i');
    final (list, container) = await _setup(
      _page(repeated, hasMore: true, nextOffset: 20),
      [_page(repeated, hasMore: true, nextOffset: 40)],
    );
    addTearDown(container.dispose);

    await list.fetchMore();

    final value = container.read(_listProvider).value!;
    expect(value.items, hasLength(20));
    expect(value.hasMore, isFalse);
    expect(value.nextOffset, isNull);
  });

  test('hasMore without a next offset is a no-op', () async {
    final (list, container) = await _setup(
      _page(const ['a'], hasMore: true, nextOffset: null),
      const [],
    );
    addTearDown(container.dispose);

    await list.fetchMore();
    expect(list.requests, isEmpty);
  });

  test('a full last page continues the playlist', () {
    // 20 rows and hasMore:false is indistinguishable from a capped page, so
    // the playlist asks for offset 40 once more.
    final page = _page(List.generate(20, (i) => 't$i'), hasMore: false);
    final next = continueFullPage(page, offset: 20, limit: 20);

    expect(next.hasMore, isTrue);
    expect(next.nextOffset, 40);
  });

  test('a short last page is left alone', () {
    final page = _page(const ['a', 'b'], hasMore: false);
    final next = continueFullPage(page, offset: 0, limit: 20);

    expect(next.hasMore, isFalse);
    expect(next.nextOffset, isNull);
  });

  test('an already-paginated page is left alone', () {
    final page =
        _page(List.generate(20, (i) => 't$i'), hasMore: true, nextOffset: 20);
    final next = continueFullPage(page, offset: 20, limit: 20);

    expect(next.hasMore, isTrue);
    expect(next.nextOffset, 20);
  });
}
