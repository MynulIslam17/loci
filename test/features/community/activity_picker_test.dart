import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/enums/acitivty_ref_type.dart';
import 'package:loci/core/enums/announcement_type.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/network/network_response.dart';
import 'package:loci/features/community/data/models/activity_model.dart';
import 'package:loci/features/community/data/models/activity_search_response.dart';
import 'package:loci/features/community/data/models/single_community_response.dart';
import 'package:loci/features/community/data/repositories/community_repository.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/create_announcement_controller.dart';
import 'package:loci/features/community/presentation/controllers/my_community_controller.dart';
import 'package:loci/features/community/presentation/controllers/search_activity_controller.dart';
import 'package:loci/shared/models/pagination_model.dart';

// ---------------------------------------------------------------------------
// Fakes — nothing in this file reaches the server.
// ---------------------------------------------------------------------------

/// Scripted [CommunityService] for the picker's request ordering tests.
class _FakeService implements CommunityService {
  final searches =
      <
        ({
          String businessId,
          String type,
          String? search,
          Completer<ActivitySearchResponse> c,
        })
      >[];
  final communityAnswers = <Object>[];
  int communityLoads = 0;

  @override
  Future<ActivitySearchResponse> getBusinessActivities({
    required String businessId,
    required ActivityRefType type,
    String? search,
    required int page,
    required int limit,
  }) {
    final c = Completer<ActivitySearchResponse>();
    searches.add((
      businessId: businessId,
      type: type.name,
      search: search,
      c: c,
    ));
    return c.future;
  }

  @override
  Future<CommunityModel> getSingleCommunity(String communityId) async {
    communityLoads++;
    final a = communityAnswers.removeAt(0);
    if (a is Exception) throw a;
    return a as CommunityModel;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records requests and answers GETs from [lists] (keyed by path).
class _FakeNetwork implements NetworkCaller {
  final gets = <({String url, Map<String, dynamic> query})>[];
  final posts = <({String url, Map<String, dynamic>? body})>[];
  final lists = <String, List<Map<String, dynamic>>>{};

  @override
  Future<NetworkResponse> getRequest({
    required String url,
    Map<String, dynamic>? queryParams,
    bool isRetry = false,
  }) async {
    gets.add((url: url, query: {...?queryParams}));
    final path = Uri.parse(url).path.split('/').last;
    final data = lists[path] ?? const [];
    return NetworkResponse(
      isSuccess: true,
      statusCode: 200,
      body: {
        'success': true,
        'message': 'ok',
        'data': data,
        'meta': {'total': data.length, 'page': 1, 'limit': 5},
      },
    );
  }

  @override
  Future<NetworkResponse> postRequest({
    required String url,
    Map<String, dynamic>? body,
    bool isFromLogin = false,
    String? overrideToken,
    bool isRetry = false,
  }) async {
    posts.add((url: url, body: body));
    return NetworkResponse(
      isSuccess: true,
      statusCode: 201,
      body: {'success': true, 'data': <String, dynamic>{}},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ---------------------------------------------------------------------------
// Data helpers
// ---------------------------------------------------------------------------

ActivitySearchResponse _events(List<String> titles) => ActivitySearchResponse(
  success: true,
  message: '',
  data: [
    for (final t in titles)
      ActivityModel.fromOwnActivity({
        '_id': t,
        'title': t,
      }, ActivityRefType.event),
  ],
  meta: PaginationMeta.fromJson({
    'total': titles.length,
    'page': 1,
    'limit': 5,
  }),
);

CommunityModel _community(String id, String businessId) =>
    CommunityModel.fromJson({
      '_id': id,
      'name': 'Z-Car Community',
      'business': {'_id': businessId, 'name': 'Z-Car'},
    });

/// Shapes as returned by the live `/events`, `/routes`, `/raffles` lists.
Map<String, dynamic> _event(String id, String businessId) => {
  '_id': id,
  'activityType': 'event',
  'title': 'Event $id',
  'organizerBusiness': {'_id': businessId, 'name': 'Biz'},
};
Map<String, dynamic> _route(String id, String businessId) => {
  '_id': id,
  'activityType': 'route',
  'title': 'Route $id',
  'organizerBusiness': {'_id': businessId, 'name': 'Biz'},
};
Map<String, dynamic> _raffle(String id, String businessId) => {
  '_id': id,
  'activityType': 'raffle',
  'title': 'Raffle $id',
  'startDate': '2026-12-01T03:37:12.901Z',
  'endDate': '2026-12-02T18:00:00.000Z',
  'sponsor': {'_id': businessId, 'name': 'Biz'},
};

/// Lets the picker's business lookup (an async gap) run before asserting.
Future<void> _settle() => pumpEventQueue();

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  group('picker requests', () {
    late _FakeService api;
    late SearchActivityController picker;

    setUp(() {
      api = _FakeService()..communityAnswers.add(_community('c1', 'b1'));
      picker = Get.put(SearchActivityController(api))
        ..setup('c1', ActivityRefType.event);
    });

    test('opening the picker lists the business\'s own events', () async {
      final load = picker.loadInitial();
      await _settle();
      expect(api.searches.single.search, isNull);
      expect(api.searches.single.businessId, 'b1');
      expect(api.searches.single.type, 'event');
      api.searches.single.c.complete(_events(['Tea Fest', 'Night Walk']));
      await load;
      expect(picker.activities.map((a) => a.title), ['Tea Fest', 'Night Walk']);

      // Opening it again doesn't refetch.
      await picker.loadInitial();
      expect(api.searches, hasLength(1));
    });

    test('a slow older search never overwrites a newer one', () async {
      final first = picker.search('te');
      final second = picker.search('tea fest');
      await _settle();
      // Newer answer arrives first, the stale one afterwards.
      api.searches[1].c.complete(_events(['Tea Fest']));
      await second;
      api.searches[0].c.complete(_events(['Tennis', 'Tea Fest']));
      await first;

      expect(picker.activities.map((a) => a.title), ['Tea Fest']);
      expect(picker.isLoading.value, isFalse);
    });

    test('a reply for the previous activity type is ignored', () async {
      final pending = picker.search('walk');
      await _settle();
      picker.changeType(ActivityRefType.route);
      api.searches.single.c.complete(_events(['Night Walk']));
      await pending;

      expect(picker.activities, isEmpty);
      expect(picker.isLoading.value, isFalse);
    });

    test('clearing the search shows the full list again', () async {
      picker.onSearchChanged('');
      await Future<void>.delayed(Duration.zero);
      await _settle();
      expect(api.searches.single.search, isNull);
    });

    test(
      'the business is looked up once, even for overlapping searches',
      () async {
        final a = picker.search('a');
        final b = picker.search('b');
        await _settle();
        for (final s in api.searches) {
          s.c.complete(_events([]));
        }
        await Future.wait([a, b]);
        final c = picker.search('c');
        await _settle();
        api.searches.last.c.complete(_events([]));
        await c;
        expect(api.communityLoads, 1);
        expect(api.searches.map((s) => s.businessId).toSet(), {'b1'});
      },
    );

    test(
      'the open community\'s business is reused without a request',
      () async {
        Get.reset();
        final api2 = _FakeService();
        Get.put(MyCommunityController(api2)).community.value = _community(
          'c2',
          'b2',
        );
        final p2 = Get.put(SearchActivityController(api2))
          ..setup('c2', ActivityRefType.raffle);
        final load = p2.loadInitial();
        await _settle();
        expect(api2.communityLoads, 0);
        expect(api2.searches.single.businessId, 'b2');
        expect(api2.searches.single.type, 'raffle');
        api2.searches.single.c.complete(_events([]));
        await load;
      },
    );

    test(
      'a failed business lookup shows an error and can be retried',
      () async {
        api.communityAnswers
          ..clear()
          ..add(Exception('Server unavailable'))
          ..add(_community('c1', 'b1'));
        await picker.loadInitial();
        expect(picker.errorMessage.value, 'Server unavailable');
        expect(picker.isLoading.value, isFalse);
        expect(api.searches, isEmpty);

        final retry = picker.loadInitial();
        await _settle();
        expect(api.searches.single.businessId, 'b1');
        api.searches.single.c.complete(_events(['Tea Fest']));
        await retry;
        expect(picker.errorMessage.value, isNull);
      },
    );
  });

  group('business lists (repository + service)', () {
    late _FakeNetwork net;
    late CommunityService service;

    setUp(() {
      net = _FakeNetwork();
      service = CommunityService(CommunityRepository(net));
    });

    test('each type calls its own list with businessId and search', () async {
      for (final (type, path) in [
        (ActivityRefType.event, 'events'),
        (ActivityRefType.route, 'routes'),
        (ActivityRefType.raffle, 'raffles'),
      ]) {
        await service.getBusinessActivities(
          businessId: 'b1',
          type: type,
          search: ' qa ',
          page: 2,
          limit: 5,
        );
        final req = net.gets.last;
        expect(Uri.parse(req.url).path, endsWith('/$path'));
        expect(req.query, {
          'page': 2,
          'limit': 5,
          'businessId': 'b1',
          'status': 'published',
          'search': 'qa',
        });
      }

      await service.getBusinessActivities(
        businessId: 'b1',
        type: ActivityRefType.event,
        page: 1,
        limit: 5,
      );
      expect(net.gets.last.query.containsKey('search'), isFalse);
    });

    test('only the community business\'s items are kept', () async {
      net.lists['events'] = [
        _event('e1', 'b1'),
        _event('e2', 'other'),
        {'_id': 'e3', 'title': 'No owner field'},
      ];
      net.lists['raffles'] = [_raffle('r1', 'b1'), _raffle('r2', 'other')];

      final events = await service.getBusinessActivities(
        businessId: 'b1',
        type: ActivityRefType.event,
        page: 1,
        limit: 5,
      );
      expect(events.data.map((a) => a.id), ['e1', 'e3']);

      final raffles = await service.getBusinessActivities(
        businessId: 'b1',
        type: ActivityRefType.raffle,
        page: 1,
        limit: 5,
      );
      expect(raffles.data.map((a) => a.id), ['r1']);
      expect(raffles.data.single.refType, ActivityRefType.raffle);
    });

    test('list items keep the activity _id and a trimmed title', () {
      final m = ActivityModel.fromOwnActivity({
        '_id': 'evt-1',
        'title': ' QA test event ',
        'banner': 'https://x/y.jpg',
      }, ActivityRefType.event);
      expect(m.id, 'evt-1');
      expect(m.title, 'QA test event');
      expect(m.bannerUrl, 'https://x/y.jpg');
      expect(m.refType, ActivityRefType.event);
    });
  });

  group('publishing a selected activity', () {
    late _FakeNetwork net;
    late CreateAnnouncementController form;
    late SearchActivityController picker;

    setUp(() {
      net = _FakeNetwork()
        ..lists['events'] = [_event('e1', 'b1')]
        ..lists['routes'] = [_route('rt1', 'b1')]
        ..lists['raffles'] = [_raffle('r1', 'b1'), _raffle('r9', 'other')];
      final service = CommunityService(CommunityRepository(net));
      Get.put(MyCommunityController(service)).community.value = _community(
        'c1',
        'b1',
      );
      picker = Get.put(SearchActivityController(service));
      form = Get.put(CreateAnnouncementController(service))
        ..bind(communityId: 'c1', postAsBusiness: true)
        ..setAnnouncementType(AnnouncementType.activity);
    });

    for (final (type, path, id) in [
      (ActivityRefType.event, 'events', 'e1'),
      (ActivityRefType.route, 'routes', 'rt1'),
      (ActivityRefType.raffle, 'raffles', 'r1'),
    ]) {
      test('${type.name}: the picked _id and type go to the existing publish '
          'call unchanged', () async {
        form.setActivityRefType(type);
        form.openActivitySuggestions();
        await _settle();

        expect(net.gets.last.url, endsWith('/$path'));
        expect(net.gets.last.query['businessId'], 'b1');
        expect(picker.activities.map((a) => a.id), [id]);

        form.selectActivity(picker.activities.single);
        final ok = await form.publishAnnouncement('  See you there  ');

        expect(ok, isTrue);
        expect(net.posts, hasLength(1));
        expect(
          Uri.parse(net.posts.single.url).path,
          endsWith('/community-announcements'),
        );
        expect(net.posts.single.body, {
          'type': 'activity',
          'communityId': 'c1',
          'activityRefType': type.name,
          'activityId': id,
          'description': 'See you there',
          'businessId': 'b1',
        });
      });
    }

    test('publishing without a pick is blocked and sends nothing', () async {
      final ok = await form.publishAnnouncement('Hello');
      expect(ok, isFalse);
      expect(form.errorMessage.value, 'Please select an activity');
      expect(net.posts, isEmpty);
    });

    test('switching type drops the earlier pick', () async {
      form.openActivitySuggestions();
      await _settle();
      form.selectActivity(picker.activities.single);
      form.setActivityRefType(ActivityRefType.raffle);
      expect(form.selectedActivity.value, isNull);
      expect(await form.publishAnnouncement('Hello'), isFalse);
      expect(net.posts, isEmpty);
    });
  });
}
