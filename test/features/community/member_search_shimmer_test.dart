import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/community/data/models/community_member_response_model.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/community_member_controller.dart';

/// Member API answered by the test (nothing is sent to the server).
class _FakeService implements CommunityService {
  final calls =
      <({String? search, Completer<CommunityMemberResponseModel> c})>[];

  @override
  Future<CommunityMemberResponseModel> getCommunityMembers({
    required String communityId,
    required int page,
    required int limit,
    String? searchTerm,
  }) {
    final c = Completer<CommunityMemberResponseModel>();
    calls.add((search: searchTerm, c: c));
    return c.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CommunityMemberResponseModel _members(List<String> names) =>
    CommunityMemberResponseModel.fromJson({
      'data': [
        for (final n in names)
          {
            '_id': n,
            'user': {'_id': n, 'name': n},
            'addedVia': 'qr',
          },
      ],
      'meta': {'total': names.length, 'page': 1, 'limit': 20},
    });

void main() {
  late _FakeService api;
  late CommunityMemberController controller;

  setUp(() async {
    Get.testMode = true;
    api = _FakeService();
    controller = Get.put(CommunityMemberController(api));
    final open = controller.init(communityId: 'c1');
    api.calls.single.c.complete(_members(['Alex', 'Noyon Khan', 'Sam']));
    await open;
    api.calls.clear();
  });
  tearDown(Get.reset);

  test('shimmer shows from the first keystroke until results arrive', () async {
    controller.onSearchChanged('noyon');
    expect(controller.isSearching.value, isTrue); // before the debounce fires

    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(api.calls.single.search, 'noyon');
    expect(controller.isSearching.value, isTrue); // request in flight

    api.calls.single.c.complete(_members(['Noyon Khan']));
    await pumpEventQueue();
    expect(controller.isSearching.value, isFalse);
    expect(controller.members.map((m) => m.user.name), ['Noyon Khan']);
  });

  test('a failed search ends the shimmer', () async {
    controller.onSearchChanged('x');
    await Future<void>.delayed(const Duration(milliseconds: 450));
    api.calls.single.c.completeError(Exception('Network error'));
    await pumpEventQueue();
    expect(controller.isSearching.value, isFalse);
    expect(controller.errorMessage.value, 'Network error');
  });

  test('typing back to the current search does not shimmer', () async {
    controller.onSearchChanged('a');
    controller.onSearchChanged('');
    expect(controller.isSearching.value, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(api.calls, isEmpty);
  });

  test('only the newest search ends the shimmer', () async {
    controller.onSearchChanged('al');
    await Future<void>.delayed(const Duration(milliseconds: 450));
    controller.onSearchChanged('alex');
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(api.calls, hasLength(2));

    api.calls[0].c.complete(_members(['Alex', 'Alan'])); // stale
    await pumpEventQueue();
    expect(controller.isSearching.value, isTrue);

    api.calls[1].c.complete(_members(['Alex']));
    await pumpEventQueue();
    expect(controller.isSearching.value, isFalse);
    expect(controller.members.map((m) => m.user.name), ['Alex']);
  });

  test('clearing the search shimmers while the full list reloads', () async {
    controller.onSearchChanged('sam');
    await Future<void>.delayed(const Duration(milliseconds: 450));
    api.calls.removeAt(0).c.complete(_members(['Sam']));
    await pumpEventQueue();

    controller.clearSearch();
    expect(controller.isSearching.value, isTrue);
    api.calls.single.c.complete(_members(['Alex', 'Noyon Khan', 'Sam']));
    await pumpEventQueue();
    expect(controller.isSearching.value, isFalse);
    expect(controller.members, hasLength(3));
  });

  test('pull-to-refresh keeps the list (no shimmer)', () async {
    final refresh = controller.refreshMembers();
    expect(controller.isSearching.value, isFalse);
    api.calls.single.c.complete(_members(['Alex', 'Noyon Khan', 'Sam']));
    await refresh;
  });
}
