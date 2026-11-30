import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loci/features/main_nav/presentation/widgets/app_navigation_drawer.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_status_controller.dart';
import 'package:loci/features/subscription/presentation/subscription_entry.dart';

import 'fakes.dart';

void main() {
  late FakeSubscriptionService service;
  late SubscriptionStatusController status;

  SubscriptionBadge badge({bool locked = false}) =>
      subscriptionBadgeFor(locked: locked, status: status);

  setUp(() {
    service = FakeSubscriptionService();
    status = SubscriptionStatusController(
      service,
      canAccess: () => true,
      observeLifecycle: false,
    );
  });

  test('member keeps the lock, whatever the plan', () async {
    service.subscriptionResult = activeSubscription();
    await status.reload();
    expect(badge(locked: true), SubscriptionBadge.locked);
    expect(
      subscriptionBadgeFor(locked: true, status: null),
      SubscriptionBadge.locked,
    );
  });

  test('no badge until the plan is known', () {
    expect(badge(), SubscriptionBadge.none);
    expect(
      subscriptionBadgeFor(locked: false, status: null),
      SubscriptionBadge.none,
    );
    status.errorMessage.value = 'No internet connection.';
    expect(badge(), SubscriptionBadge.none);
  });

  test('follows the server through purchase, account switch, failed '
      'refresh and expiry — without requests of its own', () async {
    await status.reload(); // Free owner
    expect(badge(), SubscriptionBadge.upgrade);

    service.subscriptionResult = activeSubscription();
    await status.reload(force: true); // after a verified purchase
    expect(badge(), SubscriptionBadge.pro);

    final int calls = service.statusCalls;
    for (int i = 0; i < 5; i++) {
      badge();
    }
    expect(service.statusCalls, calls, reason: 'the badge only reads');

    service.subscriptionError = Exception('offline');
    await status.reload(); // e.g. resume while offline
    expect(badge(), SubscriptionBadge.pro, reason: 'last known plan kept');

    status.clear(); // logout / account switch
    expect(badge(), SubscriptionBadge.none);

    service
      ..subscriptionError = null
      ..subscriptionResult = null; // expired: the server says Free
    await status.reload();
    expect(badge(), SubscriptionBadge.upgrade);
  });

  testWidgets('chip shows PRO and UPGRADE', (WidgetTester tester) async {
    Future<void> show(SubscriptionBadge b) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: SubscriptionBadgeChip(badge: b)),
        ),
      ),
    );
    await show(SubscriptionBadge.pro);
    expect(find.text('PRO'), findsOneWidget);
    await show(SubscriptionBadge.upgrade);
    expect(find.text('UPGRADE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
