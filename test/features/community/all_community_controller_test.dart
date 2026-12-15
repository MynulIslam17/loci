import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/community/data/models/community_response_model.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/all_community_controller.dart';

/// Fake API: each call is answered by the test through [pending].
class _FakeService implements CommunityService {
  final List<({int page, String search, Completer<CommunityResponseModel> c})>
  pending = [];

  @override
  Future<CommunityResponseModel> getCommunities({
    required int page,
    required int limit,
    String? search,
  }) {
    final c = Completer<CommunityResponseModel>();
    pending.add((page: page, search: search ?? '', c: c));
    return c.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CommunityResponseModel _page({
  List<String> joined = const [],
  List<String> available = const [],
  bool hasNext = false,
}) {
  Map<String, dynamic> c(String name) => {'id': name, 'name': name};
  return CommunityResponseModel.fromJson({
    'data': {
      'joined': [for (final n in joined) c(n)],
      'available': {
        'data': [for (final n in available) c(n)],
        'meta': {'hasNextPage': hasNext, 'page': 1, 'limit': 10, 'total': 0},
      },
    },
  });
}

List<String> _names(RxList list) => [for (final c in list) c.name as String];

void main() {
  late _FakeService api;
  late AllCommunityController controller;

  setUp(() async {
    Get.testMode = true;
    api = _FakeService();
    controller = Get.put(AllCommunityController(api));
    // First load: one request fills both lists.
    expect(api.pending, hasLength(1));
    api.pending
        .removeAt(0)
        .c
        .complete(
          _page(joined: ['Mine A', 'Mine B'], available: ['Open A', 'Open B']),
        );
    await pumpEventQueue();
  });
  tearDown(Get.reset);

  test('first load fills both tabs from one request', () {
    expect(_names(controller.joined), ['Mine A', 'Mine B']);
    expect(_names(controller.available), ['Open A', 'Open B']);
  });

  test('searching My communities leaves Discover untouched', () async {
    final search = controller.searchJoined('mine b');
    expect(api.pending.single.search, 'mine b');
    api.pending
        .removeAt(0)
        .c
        .complete(_page(joined: ['Mine B'], available: ['Unrelated']));
    await search;
    expect(_names(controller.joined), ['Mine B']);
    expect(_names(controller.available), ['Open A', 'Open B']);
    expect(controller.availableQuery.value, '');
  });

  test('searching Discover leaves My communities untouched', () async {
    final search = controller.searchAvailable('rusty');
    api.pending
        .removeAt(0)
        .c
        .complete(_page(joined: [], available: ['Rusty Anchor']));
    await search;
    expect(_names(controller.available), ['Rusty Anchor']);
    expect(_names(controller.joined), ['Mine A', 'Mine B']);
  });

  test('a slower, older search response is ignored', () async {
    final older = controller.searchAvailable('ru');
    final newer = controller.searchAvailable('rusty');
    // Newer answers first, then the older one arrives late.
    api.pending.removeAt(1).c.complete(_page(available: ['Rusty Anchor']));
    await newer;
    api.pending
        .removeAt(0)
        .c
        .complete(_page(available: ['Rural Cafe', 'Rusty Anchor']));
    await older;
    expect(_names(controller.available), ['Rusty Anchor']);
    expect(controller.availableLoading.value, isFalse);
  });

  test('next page keeps the search and skips duplicates', () async {
    final search = controller.searchAvailable('cafe');
    api.pending
        .removeAt(0)
        .c
        .complete(_page(available: ['Cafe 1', 'Cafe 2'], hasNext: true));
    await search;
    final more = controller.loadMoreCommunities();
    expect(api.pending.single.page, 2);
    expect(api.pending.single.search, 'cafe');
    api.pending.removeAt(0).c.complete(_page(available: ['Cafe 2', 'Cafe 3']));
    await more;
    expect(_names(controller.available), ['Cafe 1', 'Cafe 2', 'Cafe 3']);
  });

  test('a page that arrives after a new search is dropped', () async {
    final search = controller.searchAvailable('');
    api.pending
        .removeAt(0)
        .c
        .complete(_page(available: ['Open A', 'Open B'], hasNext: true));
    await search;
    final more = controller.loadMoreCommunities();
    final next = controller.searchAvailable('yoga');
    // Search answers first; the old page 2 arrives afterwards.
    api.pending.removeAt(1).c.complete(_page(available: ['Yoga Studio']));
    await next;
    api.pending.removeAt(0).c.complete(_page(available: ['Open C']));
    await more;
    expect(_names(controller.available), ['Yoga Studio']);
  });

  test('refresh keeps each tab\'s own search', () async {
    final a = controller.searchJoined('mine');
    api.pending.removeAt(0).c.complete(_page(joined: ['Mine A', 'Mine B']));
    await a;
    final b = controller.searchAvailable('open');
    api.pending.removeAt(0).c.complete(_page(available: ['Open A']));
    await b;

    final refresh = controller.refreshCommunities();
    expect(api.pending.map((p) => p.search).toSet(), {'mine', 'open'});
    for (final p in List.of(api.pending)) {
      p.c.complete(
        p.search == 'mine'
            ? _page(joined: ['Mine A'], available: ['x'])
            : _page(joined: ['y'], available: ['Open B']),
      );
    }
    api.pending.clear();
    await refresh;
    expect(_names(controller.joined), ['Mine A']);
    expect(_names(controller.available), ['Open B']);
  });

  test('a failed search shows an error only on that tab', () async {
    final search = controller.searchJoined('x');
    api.pending.removeAt(0).c.completeError(Exception('Network down'));
    await search;
    expect(controller.joinedError.value, 'Network down');
    expect(controller.availableError.value, isNull);
    expect(controller.hasFatalLoadError, isFalse);
  });
}
