import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart'
    show SK2PurchaseDetails;
import 'package:loci/core/services/connectivity/connectivity_service.dart';
import 'package:loci/features/subscription/data/config/loci_iap_products.dart';
import 'package:loci/features/subscription/data/models/apple_transaction.dart';
import 'package:loci/features/subscription/data/models/my_subscription_model.dart';
import 'package:loci/features/subscription/data/models/purchase_evidence.dart';
import 'package:loci/features/subscription/data/models/store_subscription_plan.dart';
import 'package:loci/features/subscription/data/models/verify_result.dart';
import 'package:loci/features/subscription/data/storage/pending_verification_queue.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_controller.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_status_controller.dart';
import 'package:loci/features/subscription/presentation/pages/my_subscription_screen.dart';
import 'package:loci/features/subscription/presentation/pages/subscription_screen.dart';
import 'package:loci/features/subscription/presentation/widgets/subscription_selection_view.dart';
import 'package:loci/routes/app_routes.dart';
import 'package:loci/shared/widgets/custom_button.dart';

import 'fakes.dart';

/// Regression tests for StoreKit 2 background transactions: historical
/// renewals redelivered at launch / found by recovery must be answered per
/// subscription, silently, and must never interfere with a purchase or a
/// restore in progress.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // "Today" in the scenario: the day after a sandbox yearly plan (1 h
  // renewals) lapsed.
  DateTime now = DateTime.utc(2026, 11, 29, 10);
  final DateTime firstRenewal = DateTime.utc(2026, 11, 28, 0, 51, 46);
  const String original = '2000001271648274';
  const String token = '6f1c3a8e-2b4d-4c1e-9a7f-0e5d2c8b1a34';

  late FakeStore store;
  late FakeSubscriptionService service;
  late PendingVerificationQueue queue;
  late String? userId;
  late int statusRefreshes;
  late StreamController<Object?> session;
  List<PurchaseDetails> unfinished = <PurchaseDetails>[];

  String jws(Map<String, Object?> payload) {
    String part(Object o) =>
        base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    return '${part(<String, String>{'alg': 'ES256'})}.${part(payload)}.c2ln';
  }

  /// One StoreKit 2 transaction of a subscription.
  PurchaseDetails tx(
    String id, {
    String originalId = original,
    String environment = 'Sandbox',
    String productId = LociIapProducts.yearly,
    required DateTime purchased,
    DateTime? expires,
    String? accountToken = token,
    bool revoked = false,
  }) {
    final SK2PurchaseDetails p = SK2PurchaseDetails(
      productID: productId,
      purchaseID: id,
      verificationData: PurchaseVerificationData(
        localVerificationData: '',
        serverVerificationData: jws(<String, Object?>{
          'transactionId': id,
          'originalTransactionId': originalId,
          'productId': productId,
          'environment': environment,
          'purchaseDate': purchased.millisecondsSinceEpoch,
          'expiresDate': (expires ?? purchased.add(const Duration(hours: 1)))
              .millisecondsSinceEpoch,
          if (revoked) 'revocationDate': purchased.millisecondsSinceEpoch,
          'transactionReason': 'RENEWAL',
        }),
        source: 'app_store',
      ),
      transactionDate: '${purchased.millisecondsSinceEpoch}',
      status: PurchaseStatus.purchased,
      appAccountToken: accountToken,
    );
    p.pendingCompletePurchase = true;
    return p;
  }

  /// Hourly sandbox renewals of the lapsed yearly plan, oldest first.
  List<PurchaseDetails> expiredRenewals(int count) =>
      List<PurchaseDetails>.generate(
        count,
        (int i) => tx(
          '${2000001272400000 + i}',
          purchased: firstRenewal.add(Duration(hours: i)),
        ),
      );

  SubscriptionController build({StorePlatform platform = StorePlatform.apple}) {
    final SubscriptionController c = SubscriptionController(
      clock: () => now,
      unfinishedTransactions: () async => unfinished,
      service: service,
      queue: queue,
      store: store,
      platform: platform,
      currentUserId: () => userId,
      refreshStatus: () async => statusRefreshes++,
      sessionChanges: session.stream,
      observeLifecycle: false,
      purchaseTimeout: const Duration(milliseconds: 300),
      restoreQuietPeriod: const Duration(milliseconds: 20),
      switchStore: MemoryQueueStore(),
      deviceSubscriptions: () async => <DeviceSubscription>[],
      pendingGrace: const Duration(milliseconds: 100),
    );
    Get.put<SubscriptionController>(c);
    return c;
  }

  const VerifyResult expired = VerifyResult(
    VerifyResultKind.invalid,
    message: 'This subscription has expired.',
  );

  List<String?> sentIds() => service.verified
      .map((Map<String, dynamic> b) => b['transactionId']?.toString())
      .toList();

  Set<String?> finishedIds() =>
      store.completed.map((PurchaseDetails p) => p.purchaseID).toSet();

  setUp(() {
    Get.testMode = true;
    now = DateTime.utc(2026, 11, 29, 10);
    store = FakeStore();
    service = FakeSubscriptionService()..accountToken = token;
    queue = PendingVerificationQueue(store: MemoryQueueStore());
    userId = 'userA';
    statusRefreshes = 0;
    session = StreamController<Object?>.broadcast();
    unfinished = <PurchaseDetails>[];
  });

  tearDown(() async {
    Get.reset();
    await session.close();
  });

  group('background recovery (one request per subscription)', () {
    test('12 expired renewals at launch: one request for the newest, all '
        'finished, nothing shown', () async {
      unfinished = expiredRenewals(12);
      service.defaultVerify = expired;
      final SubscriptionController c = build();
      await pumpEventQueue();

      expect(sentIds(), <String>['${2000001272400000 + 11}']);
      expect(finishedIds(), unfinished.map((p) => p.purchaseID).toSet());
      expect(c.errorMessage.value, isNull);
      expect(c.infoMessage.value, isNull);
      expect(await queue.entries('userA'), isEmpty);
    });

    test('the same renewals redelivered one by one on the purchase stream '
        '(concurrently) still cost one request', () async {
      final List<PurchaseDetails> renewals = expiredRenewals(12);
      unfinished = renewals;
      service.defaultVerify = expired;
      service.verifyDelay = const Duration(milliseconds: 30);
      userId = null; // signed out at launch: recovery waits
      final SubscriptionController c = build();
      await pumpEventQueue();
      userId = 'userA';
      // Transaction.updates delivers each unfinished transaction separately,
      // newest first in the reported log.
      for (final PurchaseDetails p in renewals.reversed) {
        store.updates.add(<PurchaseDetails>[p]);
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await pumpEventQueue();

      expect(sentIds(), <String>['${2000001272400000 + 11}']);
      expect(finishedIds().length, 12);
      expect(c.errorMessage.value, isNull);
    });

    test('verified newest transaction → superseded ones finished, status '
        'refreshed once', () async {
      now = firstRenewal.add(const Duration(hours: 2, minutes: 10));
      unfinished = expiredRenewals(3); // newest still active
      final SubscriptionController c = build();
      await pumpEventQueue();

      expect(sentIds(), <String>['${2000001272400000 + 2}']);
      expect(finishedIds().length, 3);
      expect(statusRefreshes, 1);
      expect(c.errorMessage.value, isNull);
    });

    test('503 / network failure keeps every transaction open and queued for '
        'retry', () async {
      unfinished = expiredRenewals(4);
      service.defaultVerify = const VerifyResult(VerifyResultKind.retryable);
      final SubscriptionController c = build();
      await pumpEventQueue();

      expect(sentIds(), <String>['${2000001272400000 + 3}']);
      expect(store.completed, isEmpty);
      final List<PendingVerification> queued = await queue.entries('userA');
      expect(queued.single.body['transactionId'], '${2000001272400000 + 3}');
      expect(c.errorMessage.value, isNull);
      expect(c.infoMessage.value, isNull);
    });

    test('pending purchase keeps every transaction open', () async {
      unfinished = expiredRenewals(2);
      service.defaultVerify = const VerifyResult(VerifyResultKind.pending);
      build();
      await pumpEventQueue();
      expect(sentIds().length, 1);
      expect(store.completed, isEmpty);
    });

    test(
      'a retryable answer is not cached: the next launch asks again',
      () async {
        unfinished = expiredRenewals(3);
        service.verifyResults.add(
          const VerifyResult(VerifyResultKind.retryable),
        );
        service.defaultVerify = expired;
        final SubscriptionController c = build();
        await pumpEventQueue();
        expect(store.completed, isEmpty);
        expect(sentIds().length, 1, reason: 'one request per burst');

        // Next resume, a minute later.
        now = now.add(const Duration(minutes: 1));
        await c.recoverUnfinishedTransactions();
        await pumpEventQueue();
        expect(sentIds().length, 2);
        expect(sentIds(), everyElement('${2000001272400000 + 2}'));
        expect(finishedIds().length, 3);
      },
    );

    test(
      'separate subscriptions and environments are verified separately',
      () async {
        unfinished = <PurchaseDetails>[
          tx('11', purchased: firstRenewal),
          tx('12', purchased: firstRenewal.add(const Duration(hours: 1))),
          tx(
            '21',
            originalId: '9999',
            productId: LociIapProducts.monthly,
            purchased: firstRenewal,
          ),
          tx('31', environment: 'Production', purchased: firstRenewal),
        ];
        service.defaultVerify = expired;
        build();
        await pumpEventQueue();
        expect(sentIds(), unorderedEquals(<String>['12', '21', '31']));
        expect(finishedIds().length, 4);
      },
    );

    test('a refunded transaction is always reported on its own', () async {
      unfinished = <PurchaseDetails>[
        tx('41', purchased: firstRenewal, revoked: true),
        tx('42', purchased: firstRenewal.add(const Duration(hours: 1))),
      ];
      service.defaultVerify = expired;
      build();
      await pumpEventQueue();
      expect(sentIds(), unorderedEquals(<String>['41', '42']));
    });

    test("another Loci account's renewals on the stream stay open", () async {
      final SubscriptionController c = build();
      await pumpEventQueue();
      store.updates.add(<PurchaseDetails>[
        tx('51', purchased: firstRenewal, accountToken: 'someone-else'),
      ]);
      await pumpEventQueue();
      expect(service.verified, isEmpty);
      expect(store.completed, isEmpty);
      expect(c.errorMessage.value, isNull);
    });

    test('recovery and stream redelivery of the same newest transaction '
        'share one request', () async {
      final List<PurchaseDetails> renewals = expiredRenewals(2);
      unfinished = renewals;
      service.defaultVerify = expired;
      service.verifyDelay = const Duration(milliseconds: 40);
      build();
      store.updates.add(<PurchaseDetails>[renewals.last]);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await pumpEventQueue();
      expect(sentIds().length, 1);
      expect(finishedIds().length, 2);
    });

    test('an answer for one account is never reused for another', () async {
      unfinished = expiredRenewals(2);
      service.defaultVerify = expired;
      final SubscriptionController c = build();
      await pumpEventQueue();
      expect(sentIds().length, 1);

      // Same device, different Loci account, same Apple ID.
      store.completed.clear();
      for (final PurchaseDetails p in unfinished) {
        p.pendingCompletePurchase = true;
      }
      userId = 'userB';
      session.add('userB');
      await pumpEventQueue();
      await c.recoverUnfinishedTransactions();
      await pumpEventQueue();
      expect(sentIds().length, 2);
    });

    test('a cached answer expires after 10 minutes', () async {
      final List<PurchaseDetails> renewals = expiredRenewals(2);
      unfinished = renewals;
      service.defaultVerify = expired;
      final SubscriptionController c = build();
      await pumpEventQueue();
      expect(sentIds().length, 1);

      renewals.last.pendingCompletePurchase = true;
      store.updates.add(<PurchaseDetails>[renewals.last]);
      await pumpEventQueue();
      expect(sentIds().length, 1, reason: 'cached');

      now = now.add(const Duration(minutes: 11));
      store.updates.add(<PurchaseDetails>[renewals.last]);
      await pumpEventQueue();
      expect(sentIds().length, 2);
      expect(c.errorMessage.value, isNull);
    });
  });

  group('purchase and restore are isolated from history', () {
    test('resume-time recovery picking up the purchase being verified does '
        'not turn a success into "pending" (device log 29 Nov)', () async {
      service.verifyDelay = const Duration(milliseconds: 60);
      final SubscriptionController c = build();
      await pumpEventQueue();
      final Future<PurchaseOutcome> outcome = c.purchase(
        LociIapProducts.monthly,
      );
      await pumpEventQueue();

      final PurchaseDetails bought = tx(
        '773',
        productId: LociIapProducts.monthly,
        purchased: now,
        expires: now.add(const Duration(minutes: 5)),
      );
      store.updates.add(<PurchaseDetails>[bought]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      // Apple's sheet closes → app resumes → recovery sees it unfinished.
      unfinished = <PurchaseDetails>[
        tx(
          '773',
          productId: LociIapProducts.monthly,
          purchased: now,
          expires: now.add(const Duration(minutes: 5)),
        ),
      ];
      await c.recoverUnfinishedTransactions();

      expect(
        await outcome.timeout(const Duration(milliseconds: 250)),
        PurchaseOutcome.success,
      );
      expect(c.errorMessage.value, isNull);

      // A later redelivery of the same transaction reuses the answer.
      await c.recoverUnfinishedTransactions();
      await pumpEventQueue();
      expect(sentIds(), <String>['773']);
    });

    test(
      'expired renewals of the SAME product never fail a new purchase',
      () async {
        final SubscriptionController c = build();
        await pumpEventQueue();
        service.verifyResults.add(expired);
        final Future<PurchaseOutcome> outcome = c.purchase(
          LociIapProducts.yearly,
        );
        await pumpEventQueue();

        store.updates.add(<PurchaseDetails>[
          tx('61', purchased: firstRenewal.add(const Duration(hours: 11))),
        ]);
        await pumpEventQueue();
        expect(c.isPurchasing.value, isTrue, reason: 'not the store reply');
        expect(c.errorMessage.value, isNull);

        // The real reply: a new transaction bought just now.
        store.updates.add(<PurchaseDetails>[
          tx(
            '62',
            originalId: '62',
            purchased: now,
            expires: now.add(const Duration(hours: 1)),
          ),
        ]);
        expect(await outcome, PurchaseOutcome.success);
        expect(c.errorMessage.value, isNull);
        expect(finishedIds(), containsAll(<String>['61', '62']));
      },
    );

    test('an expired renewal of ANOTHER product is not "the existing '
        'subscription" reply', () async {
      final SubscriptionController c = build();
      await pumpEventQueue();
      service.verifyResults.add(expired);
      final Future<PurchaseOutcome> outcome = c.purchase(
        LociIapProducts.monthly,
      );
      await pumpEventQueue();
      store.updates.add(<PurchaseDetails>[
        tx('71', purchased: firstRenewal.add(const Duration(hours: 11))),
      ]);
      await pumpEventQueue();
      expect(c.isPurchasing.value, isTrue);
      expect(c.errorMessage.value, isNull);
      expect(c.infoMessage.value, isNull);

      store.updates.add(<PurchaseDetails>[
        tx(
          '72',
          originalId: '72',
          productId: LociIapProducts.monthly,
          purchased: now,
        ),
      ]);
      expect(await outcome, PurchaseOutcome.success);
    });

    test(
      'a renewal arriving during Restore does not change its result',
      () async {
        store.restoreResult = <PurchaseDetails>[
          storePurchase(PurchaseStatus.restored),
        ];
        service.verifyDelay = const Duration(milliseconds: 10);
        final SubscriptionController c = build();
        await pumpEventQueue();
        // Restored item verifies; the historical renewal is rejected.
        service.defaultVerify = const VerifyResult(VerifyResultKind.success);
        service.verifyById['81'] = expired;
        final Future<RestoreOutcome> result = c.restorePurchases();
        store.updates.add(<PurchaseDetails>[tx('81', purchased: firstRenewal)]);
        expect(await result, RestoreOutcome.restored);
        expect(sentIds(), contains('81'));
        expect(c.errorMessage.value, isNull);
        expect(c.infoMessage.value, 'Your purchases have been restored.');
      },
    );
  });

  group('current plan vs selected plan', () {
    StoreSubscriptionPlan planOf(StorePlanType t) =>
        StoreSubscriptionPlan.catalog.firstWhere((p) => p.type == t);

    MySubscriptionModel paid(String planId) =>
        MySubscriptionModel.fromJson(<String, dynamic>{
          'status': 'active',
          'planId': planId,
          'planName': planId,
          'billingType': planId,
          'provider': 'apple',
        });

    SubscriptionStatusController status({MySubscriptionModel? current}) {
      final SubscriptionStatusController s = SubscriptionStatusController(
        service,
        canAccess: () => false,
        observeLifecycle: false,
      );
      s.subscription.value = current;
      s.hasLoaded.value = true;
      Get.put<SubscriptionStatusController>(s);
      return s;
    }

    test('Free user: Free is current AND highlighted when the plans open', () {
      status();
      final SubscriptionController c = build();
      c.openPlans();
      expect(c.selectedPlan.value?.type, StorePlanType.free);
      expect(
        planButtonState(
          selectedName: c.selectedPlan.value?.name,
          selectedProductId: c.selectedPlan.value?.productId,
          selectedIsPaid: false,
          current: null,
        ),
        (label: 'Your current plan', enabled: false),
      );
    });

    test('paid user: the paid plan is highlighted, Free is not', () {
      status(current: paid('yearly'));
      final SubscriptionController c = build();
      c.openPlans();
      expect(c.selectedPlan.value?.productId, LociIapProducts.yearly);
    });

    test('status not loaded: nothing highlighted', () {
      final SubscriptionController c = build();
      c.openPlans();
      expect(c.selectedPlan.value, isNull);
    });

    // Device, 30 Nov: Monthly lapsed while "Monthly" was still the leftover
    // selection; opening the plans screen switched it to Free inside
    // initState and a mounted Obx threw "setState() or markNeedsBuild()
    // called during build" (red screen).
    testWidgets('opening the plans screen with a different default plan '
        'does not mutate state during build', (WidgetTester tester) async {
      status(); // Free
      final SubscriptionController c = build();
      c.selectedPlan.value = planOf(StorePlanType.monthly); // leftover
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: Obx(() => Text(c.selectedPlan.value?.name ?? '-')),
          ),
        ),
      );
      Get.to<void>(() => const SubscriptionPlanScreen());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(c.selectedPlan.value?.type, StorePlanType.free);
    });

    group('drawer always opens the plans screen', () {
      SubscriptionStatusController unconfirmed({String? error}) {
        final SubscriptionStatusController s = SubscriptionStatusController(
          service,
          canAccess: () => false,
          observeLifecycle: false,
        );
        s.errorMessage.value = error;
        Get.put<SubscriptionStatusController>(s);
        return s;
      }

      Future<void> openPlans(WidgetTester tester) async {
        await tester.pumpWidget(
          GetMaterialApp(
            initialRoute: '/home',
            getPages: <GetPage<dynamic>>[
              GetPage<void>(name: '/home', page: () => const Scaffold()),
              GetPage<void>(
                name: AppRoutes.subscription,
                page: () => const SubscriptionPlanScreen(),
              ),
              GetPage<void>(
                name: AppRoutes.mySubscription,
                page: () => const Scaffold(body: Text('My Subscription')),
              ),
            ],
          ),
        );
        Get.toNamed<void>(AppRoutes.subscription);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      CustomButton mainButton(WidgetTester tester, String label) =>
          tester.widget<CustomButton>(find.widgetWithText(CustomButton, label));

      test('purchases wait for a confirmed status', () {
        expect(planStatusGate(null), PlanStatusGate.confirmed);
        final SubscriptionStatusController s = unconfirmed();
        expect(planStatusGate(s), PlanStatusGate.loading);
        s.errorMessage.value = 'offline';
        expect(planStatusGate(s), PlanStatusGate.failed);
        s.isLoading.value = true; // retrying
        expect(planStatusGate(s), PlanStatusGate.loading);
        s
          ..isLoading.value = false
          ..hasLoaded.value = true; // a later refresh failure keeps the plan
        expect(planStatusGate(s), PlanStatusGate.confirmed);
        // Offline right now: paused even with a known plan.
        expect(planStatusGate(s, offline: true), PlanStatusGate.offline);
        expect(planStatusGate(null, offline: true), PlanStatusGate.confirmed);
      });

      testWidgets('status failed: retry shown, purchases disabled until it '
          'loads', (WidgetTester tester) async {
        final SubscriptionStatusController s = unconfirmed(
          error: 'No internet connection.',
        );
        build();
        await openPlans(tester);

        expect(find.text("Couldn't load your current plan"), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(mainButton(tester, 'Plan status unavailable').onPressed, isNull);
        // Picking a paid plan still can't start a purchase.
        await tester.tap(find.text('Monthly').first);
        await tester.pump();
        expect(mainButton(tester, 'Plan status unavailable').onPressed, isNull);

        s
          ..errorMessage.value = null
          ..hasLoaded.value = true; // Retry succeeded: Free, nothing paid
        await tester.pump();
        expect(find.text("Couldn't load your current plan"), findsNothing);
        expect(find.text('Plan status unavailable'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('going offline with the plans open pauses purchases at '
          'once; reconnecting reloads the plan', (WidgetTester tester) async {
        final _FakeConnectivity connectivity = _FakeConnectivity();
        Get.put<ConnectivityService>(connectivity);
        connectivity.isAppReady.value = true;
        service.subscriptionResult = paid('monthly');
        final SubscriptionStatusController s = SubscriptionStatusController(
          service,
          canAccess: () => true,
          observeLifecycle: false,
        );
        Get.put<SubscriptionStatusController>(s);
        await s.reload();
        build();
        await openPlans(tester);
        expect(find.text('Manage'), findsOneWidget);

        connectivity
          ..isOnline.value = false
          ..isOffline.value = true;
        await tester.pump();
        expect(
          find.text("Purchases are paused until you're back online."),
          findsOneWidget,
        );
        expect(mainButton(tester, "You're offline").onPressed, isNull);
        await tester.ensureVisible(find.text('Yearly').first);
        await tester.tap(find.text('Yearly').first);
        await tester.pump();
        expect(mainButton(tester, "You're offline").onPressed, isNull);

        final int callsBefore = service.statusCalls;
        connectivity
          ..isOnline.value = true
          ..isOffline.value = false;
        connectivity.reconnect.add(null);
        await tester.pump();
        await tester.pump();
        expect(service.statusCalls, callsBefore + 1);
        expect(find.text("You're offline"), findsNothing);
        expect(find.text('Manage'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('paid user: Manage opens My Subscription on top; Back '
          'returns to the plans', (WidgetTester tester) async {
        status(current: paid('monthly'));
        build();
        await openPlans(tester);

        expect(find.text('Manage'), findsOneWidget);
        await tester.tap(find.text('Manage'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(Get.currentRoute, AppRoutes.mySubscription);

        Get.back<void>();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(Get.currentRoute, AppRoutes.subscription);
        expect(tester.takeException(), isNull);
      });
    });

    test('Free user: Free card is the current one', () {
      final SubscriptionController c = build();
      c.openPlans();
      expect(
        isCurrentPlanCard(
          planOf(StorePlanType.free),
          current: null,
          statusLoaded: true,
        ),
        isTrue,
      );
      for (final StorePlanType t in <StorePlanType>[
        StorePlanType.monthly,
        StorePlanType.yearly,
      ]) {
        expect(
          isCurrentPlanCard(planOf(t), current: null, statusLoaded: true),
          isFalse,
        );
      }
    });

    test('status not loaded (or failed): no card claims to be current', () {
      for (final StoreSubscriptionPlan p in StoreSubscriptionPlan.catalog) {
        expect(
          isCurrentPlanCard(p, current: null, statusLoaded: false),
          isFalse,
        );
      }
    });

    test('paid user: the backend plan is current and preselected', () {
      final MySubscriptionModel yearly = paid('yearly');
      expect(
        isCurrentPlanCard(
          planOf(StorePlanType.yearly),
          current: yearly,
          statusLoaded: true,
        ),
        isTrue,
      );
      expect(
        isCurrentPlanCard(
          planOf(StorePlanType.free),
          current: yearly,
          statusLoaded: true,
        ),
        isFalse,
      );
      expect(
        isCurrentPlanCard(
          planOf(StorePlanType.monthly),
          current: yearly,
          statusLoaded: true,
        ),
        isFalse,
      );
    });

    group('scheduled switch is visible', () {
      MySubscriptionModel yearlyRenewing({String? pendingName}) =>
          MySubscriptionModel.fromJson(<String, dynamic>{
            'status': 'active',
            'planId': 'yearly',
            'planName': 'Yearly',
            'billingType': 'yearly',
            'provider': 'apple',
            'currentPeriodEnd': '2026-12-30T02:48:06.000Z',
            'pendingPlanId': pendingName == null ? null : 'monthly',
            'pendingPlanName': pendingName,
          });

      test('server pendingPlanName wins', () {
        final PendingPlanSwitch? s = pendingPlanSwitch(
          yearlyRenewing(pendingName: 'Monthly'),
        );
        expect(s?.name, 'Monthly');
        expect(s?.at, DateTime.utc(2026, 12, 30, 2, 48, 6));
      });

      test("the store's scheduled change on this device is shown when the "
          'server has none', () {
        final DateTime at = DateTime.utc(2026, 12, 30);
        final PendingPlanSwitch? s = pendingPlanSwitch(
          yearlyRenewing(),
          localProductId: LociIapProducts.monthly,
          localAt: at,
        );
        expect(s, (
          name: 'Monthly',
          productId: LociIapProducts.monthly,
          at: at,
        ));
        expect(
          scheduledBadgeFor(planOf(StorePlanType.monthly), s),
          startsWith('Starts Dec'),
        );
        expect(scheduledBadgeFor(planOf(StorePlanType.yearly), s), isNull);
        expect(
          CurrentPlanBanner.detailFor(yearlyRenewing(), pendingSwitch: s),
          startsWith('Switching to Monthly on Dec'),
        );
        expect(
          switchNoticeText(s!, currentPlan: 'Yearly'),
          allOf(
            contains('Switching to Monthly on Dec'),
            contains('You keep Yearly until then.'),
          ),
        );
      });

      test('no switch once it took effect, or while cancelled', () {
        expect(
          pendingPlanSwitch(
            paid('monthly'),
            localProductId: LociIapProducts.monthly,
          ),
          isNull,
        );
        expect(
          pendingPlanSwitch(
            MySubscriptionModel.fromJson(<String, dynamic>{
              'status': 'active',
              'planId': 'yearly',
              'billingType': 'yearly',
              'cancelAtPeriodEnd': true,
            }),
            localProductId: LociIapProducts.monthly,
          ),
          isNull,
        );
        expect(pendingPlanSwitch(null), isNull);
      });
    });

    test('nothing selected → main button disabled', () {
      expect(
        planButtonState(
          selectedName: null,
          selectedProductId: null,
          selectedIsPaid: false,
          current: null,
        ).enabled,
        isFalse,
      );
    });
  });

  group('multiple businesses', () {
    test('status uses a business the signed-in user owns', () {
      expect(
        SubscriptionStatusController.preferredBusinessId(
          <({String id, String? ownerId})>[
            (id: 'managed', ownerId: 'other-owner'),
            (id: 'mine', ownerId: 'me'),
          ],
          userId: 'me',
        ),
        'mine',
      );
    });

    test('falls back to the first business when ownership is unknown', () {
      expect(
        SubscriptionStatusController.preferredBusinessId(
          <({String id, String? ownerId})>[
            (id: 'a', ownerId: null),
            (id: 'b', ownerId: null),
          ],
          userId: 'me',
        ),
        'a',
      );
      expect(
        SubscriptionStatusController.preferredBusinessId(
          <({String id, String? ownerId})>[],
          userId: 'me',
        ),
        isNull,
      );
    });
  });

  group('AppleTransactionInfo', () {
    test('groups by original id + environment and orders by purchase date', () {
      final PurchaseDetails a = tx('1', purchased: firstRenewal);
      final PurchaseDetails b = tx(
        '2',
        purchased: firstRenewal.add(const Duration(hours: 1)),
      );
      final AppleTransactionInfo ia = AppleTransactionInfo.of(a)!;
      expect(ia.subscriptionKey, '$original|Sandbox');
      expect(
        identical(latestOfSubscription(a, ia, <PurchaseDetails>[b]), b),
        isTrue,
      );
      expect(AppleTransactionInfo.of(b)!.isActiveAt(now), isFalse);
    });

    test('Google / non-JWS evidence has no Apple info', () {
      expect(
        AppleTransactionInfo.of(
          storePurchase(PurchaseStatus.purchased, evidence: 'google-token'),
        ),
        isNull,
      );
      expect(looksLikeJws('google-token'), isFalse);
    });
  });
}

/// Connectivity with a reconnect event the test can fire.
class _FakeConnectivity extends ConnectivityService {
  final StreamController<void> reconnect = StreamController<void>.broadcast();

  @override
  Stream<void> get onReconnect => reconnect.stream;
}
