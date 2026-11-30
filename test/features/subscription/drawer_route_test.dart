import 'package:flutter_test/flutter_test.dart';
import 'package:loci/features/main_nav/presentation/widgets/app_navigation_drawer.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_status_controller.dart';
import 'package:loci/features/subscription/presentation/widgets/subscription_selection_view.dart';
import 'package:loci/routes/app_routes.dart';

import 'fakes.dart';

void main() {
  SubscriptionStatusController status() => SubscriptionStatusController(
    FakeSubscriptionService(),
    canAccess: () => false,
    observeLifecycle: false,
  );

  test(
    'subscriber opens the plans screen (Manage leads to My Subscription)',
    () {
      final SubscriptionStatusController s = status()..hasLoaded.value = true;
      s.subscription.value = activeSubscription();
      expect(subscriptionRouteFor(s), AppRoutes.subscription);
    },
  );

  test('free plan opens the plans screen', () {
    final SubscriptionStatusController s = status()..hasLoaded.value = true;
    expect(s.isFree, isTrue);
    expect(subscriptionRouteFor(s), AppRoutes.subscription);
  });

  test('unknown status (load failed) opens the plans screen, which then '
      'blocks purchases until it is known', () {
    final SubscriptionStatusController s = status()
      ..errorMessage.value = 'offline';
    expect(subscriptionRouteFor(s), AppRoutes.subscription);
    expect(planStatusGate(s), PlanStatusGate.failed);
  });

  test('no status controller opens the plans screen', () {
    expect(subscriptionRouteFor(null), AppRoutes.subscription);
  });
}
