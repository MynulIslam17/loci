import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/subscription/data/models/my_subscription_model.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_status_controller.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSubscriptionService service;
  late bool canAccess;
  late StreamController<Object?> session;

  SubscriptionStatusController build() {
    final SubscriptionStatusController c = SubscriptionStatusController(
      service,
      canAccess: () => canAccess,
      sessionChanges: session.stream,
      observeLifecycle: false,
    );
    Get.put(c);
    return c;
  }

  setUp(() {
    Get.testMode = true;
    service = FakeSubscriptionService();
    canAccess = true;
    session = StreamController<Object?>.broadcast();
  });

  tearDown(() async {
    Get.reset();
    await session.close();
  });

  test('200 with data → paid; credits pre-check', () async {
    service.subscriptionResult = activeSubscription(remaining: 15);
    final SubscriptionStatusController c = build();
    await pumpEventQueue();
    expect(c.hasLoaded.value, isTrue);
    expect(c.canCreatePaidContent, isTrue);
    expect(c.canSubmitSpotlight, isTrue);
    service.subscriptionResult = activeSubscription(remaining: 5);
    await c.reload();
    expect(c.canSubmitSpotlight, isFalse);
  });

  test('200 with data:null → free', () async {
    final SubscriptionStatusController c = build();
    await pumpEventQueue();
    expect(c.isFree, isTrue);
    expect(c.canCreatePaidContent, isFalse);
  });

  test(
    'network error keeps the last known status (never downgrades to free)',
    () async {
      service.subscriptionResult = activeSubscription();
      final SubscriptionStatusController c = build();
      await pumpEventQueue();
      service.subscriptionError = Exception('No internet connection');
      await c.reload();
      expect(c.subscription.value, isNotNull);
      expect(c.isFree, isFalse);
      expect(c.errorMessage.value, 'No internet connection');
    },
  );

  test('network error before any answer is not "free"', () async {
    service.subscriptionError = Exception('timeout');
    final SubscriptionStatusController c = build();
    await pumpEventQueue();
    expect(c.hasLoaded.value, isFalse);
    expect(c.isFree, isFalse);
  });

  test('members never call the endpoint', () async {
    canAccess = false;
    build();
    await pumpEventQueue();
    expect(service.statusCalls, 0);
  });

  test('no business → nothing to fetch', () async {
    service.businessIds = <String>[];
    final SubscriptionStatusController c = build();
    await pumpEventQueue();
    expect(c.hasNoBusiness.value, isTrue);
    expect(service.statusCalls, 0);
  });

  test('concurrent reloads share one request', () async {
    final SubscriptionStatusController c = build();
    await pumpEventQueue();
    final int before = service.statusCalls;
    await Future.wait(<Future<void>>[c.reload(), c.reload(), c.reload()]);
    expect(service.statusCalls, before + 1);
  });

  test('account switch clears the previous user status and reloads', () async {
    service.subscriptionResult = activeSubscription();
    final SubscriptionStatusController c = build();
    await pumpEventQueue();
    expect(c.subscription.value, isNotNull);
    service.subscriptionResult = null;
    session.add('userB');
    await pumpEventQueue();
    expect(c.subscription.value, isNull);
    expect(c.isFree, isTrue);
  });

  test(
    'a forced reload wins over an older in-flight one (post-verify)',
    () async {
      final SubscriptionStatusController c = build();
      await pumpEventQueue();
      final Completer<MySubscriptionModel?> older =
          Completer<MySubscriptionModel?>();
      final Completer<MySubscriptionModel?> newer =
          Completer<MySubscriptionModel?>();
      service.statusGates.addAll(<Completer<MySubscriptionModel?>>[
        older,
        newer,
      ]);
      final Future<void> resume = c.reload(); // app resumed as the sheet closed
      await pumpEventQueue();
      final Future<void> afterVerify = c.reload(force: true);
      await pumpEventQueue();
      newer.complete(activeSubscription());
      await afterVerify;
      expect(c.subscription.value, isNotNull);
      older.complete(null); // pre-purchase answer arrives last
      await resume;
      expect(c.subscription.value, isNotNull, reason: 'stale answer dropped');
      expect(c.isLoading.value, isFalse);
    },
  );

  test("account switch drops the previous user's in-flight answer", () async {
    final SubscriptionStatusController c = build();
    await pumpEventQueue();
    final Completer<MySubscriptionModel?> userA =
        Completer<MySubscriptionModel?>();
    service.statusGates.add(userA);
    final Future<void> pending = c.reload();
    await pumpEventQueue();
    service.subscriptionResult = null; // user B is free
    session.add('userB');
    await pumpEventQueue();
    userA.complete(activeSubscription()); // user A's plan arrives late
    await pending;
    await pumpEventQueue();
    expect(c.subscription.value, isNull);
  });

  test('a failed load re-resolves the business next time', () async {
    final SubscriptionStatusController c = build();
    await pumpEventQueue();
    service.subscriptionError = Exception('Business not found');
    await c.reload();
    expect(c.errorMessage.value, isNotNull);
    service.subscriptionError = null;
    service.businessIds = <String>['biz-new'];
    await c.reload();
    expect(c.businessId, 'biz-new');
    expect(c.errorMessage.value, isNull);
  });

  group('plan end while the app stays open', () {
    MySubscriptionModel endingAt(DateTime end) => MySubscriptionModel.fromJson(
      <String, dynamic>{
        'status': 'active',
        'planId': 'monthly',
        'planName': 'Monthly',
        'provider': 'apple',
        'cancelAtPeriodEnd': true,
        'currentPeriodEnd': end.toUtc().toIso8601String(),
      },
    );
    final DateTime now = DateTime.utc(2026, 12, 1, 10);

    test('delay rules', () {
      expect(SubscriptionStatusController.endCheckDelayFor(null, now: now), isNull);
      expect(
        SubscriptionStatusController.endCheckDelayFor(activeSubscription(), now: now),
        isNull,
        reason: 'no end date',
      );
      expect(
        SubscriptionStatusController.endCheckDelayFor(
          endingAt(now.add(const Duration(minutes: 5))),
          now: now,
        ),
        const Duration(minutes: 5) + SubscriptionStatusController.endCheckDelay,
      );
      // Ended but the server still says active → retry a few times, then stop.
      final MySubscriptionModel late = endingAt(now.subtract(const Duration(seconds: 10)));
      expect(
        SubscriptionStatusController.endCheckDelayFor(late, now: now, lateChecksDone: 0),
        SubscriptionStatusController.lateEndRetry,
      );
      expect(
        SubscriptionStatusController.endCheckDelayFor(
          late,
          now: now,
          lateChecksDone: SubscriptionStatusController.maxLateEndChecks,
        ),
        isNull,
      );
    });

    // testWidgets runs timers on a fake clock that tester.pump advances.
    testWidgets('reloads after the end and drops to Free without a resume', (
      WidgetTester tester,
    ) async {
      service.subscriptionResult = endingAt(
        DateTime.now().add(const Duration(minutes: 3)),
      );
      final SubscriptionStatusController c = build();
      await tester.pump();
      expect(c.subscription.value, isNotNull);
      final int calls = service.statusCalls;

      service.subscriptionResult = null; // the server switched to Free
      await tester.pump(const Duration(minutes: 2));
      expect(service.statusCalls, calls, reason: 'not before the end');
      await tester.pump(const Duration(minutes: 2));
      expect(service.statusCalls, calls + 1);
      expect(c.isFree, isTrue);

      await tester.pump(const Duration(hours: 1));
      expect(service.statusCalls, calls + 1, reason: 'Free: nothing to watch');
    });

    testWidgets('server slow to switch: retries a few times, then stops', (
      WidgetTester tester,
    ) async {
      service.subscriptionResult = endingAt(
        DateTime.now().subtract(const Duration(seconds: 1)),
      );
      build();
      await tester.pump();
      final int calls = service.statusCalls;
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(minutes: 1));
      }
      expect(
        service.statusCalls,
        calls + SubscriptionStatusController.maxLateEndChecks,
      );
    });

    testWidgets('logout cancels the pending check', (WidgetTester tester) async {
      service.subscriptionResult = endingAt(
        DateTime.now().add(const Duration(minutes: 3)),
      );
      final SubscriptionStatusController c = build();
      await tester.pump();
      canAccess = false;
      c.clear();
      final int calls = service.statusCalls;
      await tester.pump(const Duration(minutes: 10));
      expect(service.statusCalls, calls);
    });
  });
}
