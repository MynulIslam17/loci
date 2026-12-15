import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/event/data/models/event_list_model.dart';
import 'package:loci/features/explore_activity/data/models/attendee_page.dart';
import 'package:loci/features/explore_activity/presentation/controllers/explore_activity_actions_controller.dart';
import 'package:loci/features/explore_activity/presentation/controllers/paged_attendee_controller.dart';
import 'package:loci/features/explore_activity/presentation/widgets/explore_activity_status_badge.dart';
import 'package:loci/features/raffles/data/models/raffle_list_model.dart';

/// Serves 45 names (`n0`..`n44`) in pages; search filters by substring.
class _FakePaged extends PagedAttendeeController<String> {
  final calls = <String>[];
  Completer<void>? gate;

  @override
  Future<AttendeePage<String>> fetchPage({
    required int page,
    required int limit,
    String? search,
  }) async {
    calls.add('$page:${search ?? ''}');
    await gate?.future;
    final all = [
      for (var i = 0; i < 45; i++) 'n$i',
    ].where((n) => (search ?? '').isEmpty || n.contains(search!)).toList();
    final start = (page - 1) * limit;
    final items = all.skip(start).take(limit).toList();
    return AttendeePage(
      items: items,
      total: all.length,
      hasNextPage: start + items.length < all.length,
    );
  }
}

void main() {
  setUp(() => Get.testMode = true);

  group('AttendeePage.fromBody', () {
    test('reads data and meta', () {
      final page = AttendeePage.fromBody({
        'data': [
          {'n': 'a'},
          {'n': 'b'},
        ],
        'meta': {
          'total': 41,
          'page': 1,
          'limit': 20,
          'totalPages': 3,
          'hasNextPage': true,
        },
      }, (j) => j['n'] as String);
      expect(page.items, ['a', 'b']);
      expect(page.total, 41);
      expect(page.hasNextPage, isTrue);
    });

    test('falls back to page < totalPages without hasNextPage', () {
      final page = AttendeePage.fromBody({
        'data': <Map<String, dynamic>>[],
        'meta': {'total': '30', 'page': 2, 'totalPages': 2},
      }, (j) => j);
      expect(page.total, 30);
      expect(page.hasNextPage, isFalse);
    });

    test('without meta the list is complete', () {
      final page = AttendeePage.fromBody({
        'data': [
          {'n': 'a'},
        ],
      }, (j) => j['n'] as String);
      expect(page.total, 1);
      expect(page.hasNextPage, isFalse);
    });
  });

  group('PagedAttendeeController', () {
    test('loads 20 at a time and stops at the end', () async {
      final c = _FakePaged();
      await c.loadFirstPage();
      expect(c.items.length, 20);
      expect(c.totalCount, 45);
      expect(c.hasMore, isTrue);

      await c.loadMore();
      await c.loadMore();
      expect(c.items.length, 45);
      expect(c.hasMore, isFalse);

      await c.loadMore();
      expect(c.calls, ['1:', '2:', '3:']);
    });

    test('search refetches page 1 from the server', () async {
      final c = _FakePaged();
      await c.loadFirstPage();
      c.onSearchChanged('n4');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(c.calls.last, '1:n4');
      // n4, n40..n44
      expect(c.items, ['n4', 'n40', 'n41', 'n42', 'n43', 'n44']);
      expect(c.totalCount, 6);
      expect(c.hasMore, isFalse);
    });

    test('a stale page is dropped after a new search', () async {
      final c = _FakePaged();
      await c.loadFirstPage();
      c.gate = Completer<void>();
      final more = c.loadMore();
      final reload = c.loadFirstPage();
      c.gate!.complete();
      await Future.wait([more, reload]);
      expect(c.items.length, 20);
      expect(c.items.first, 'n0');
    });

    test('resetList clears everything', () async {
      final c = _FakePaged();
      await c.loadFirstPage();
      c.resetList();
      expect(c.items, isEmpty);
      expect(c.totalCount, 0);
      expect(c.hasLoaded, isFalse);
    });
  });

  group('activity status actions', () {
    test('draft can be published or deleted', () {
      expect(ExploreActivityActionsController.actionsFor('draft'), [
        ExploreActivityAction.publish,
        ExploreActivityAction.delete,
      ]);
    });

    test('published can move to drafts, be archived or deleted', () {
      expect(ExploreActivityActionsController.actionsFor('Published'), [
        ExploreActivityAction.unpublish,
        ExploreActivityAction.archive,
        ExploreActivityAction.delete,
      ]);
    });

    test('archived (cancelled) can only be deleted', () {
      expect(ExploreActivityActionsController.actionsFor('cancelled'), [
        ExploreActivityAction.delete,
      ]);
    });

    test('cancelled shows as Archived', () {
      expect(ExploreActivityStatusBadge.labelFor('cancelled'), 'Archived');
      expect(ExploreActivityStatusBadge.labelFor('draft'), 'Draft');
    });

    test('list models read status', () {
      final event = EventModel.fromJson({'_id': 'e1', 'status': 'draft'});
      expect(event.status, 'draft');
      expect(event.copyWith(title: 'x').status, 'draft');
      final raffle = RaffleModel.fromJson({'_id': 'r1', 'status': 'cancelled'});
      expect(raffle.status, 'cancelled');
      expect(raffle.copyWith(title: 'x').status, 'cancelled');
    });
  });
}
