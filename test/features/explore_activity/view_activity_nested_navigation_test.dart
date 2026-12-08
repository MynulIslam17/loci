import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/enums/activity_type.dart';
import 'package:loci/features/explore_activity/domain/services/explore_activity_service.dart';
import 'package:loci/features/explore_activity/presentation/controllers/business_event_details_controller.dart';
import 'package:loci/features/explore_activity/presentation/controllers/business_raffle_details_controller.dart';
import 'package:loci/features/explore_activity/presentation/controllers/business_route_details_controller.dart';
import 'package:loci/features/explore_activity/presentation/pages/view_activity_screen.dart';

class _NoService implements ExploreActivityService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Loads always fail, so the view shows its error state with a retry button;
/// retries are counted per activity.
class _FakeRaffleDetails extends BusinessRaffleDetailsController {
  _FakeRaffleDetails() : super(_NoService());
  int retries = 0;
  @override
  Future<void> loadFromRouteArguments() async {
    isLoading.value = false;
    errorMessage.value = 'Raffle failed to load';
  }

  @override
  Future<void> retryLoad() async => retries++;
}

class _FakeEventDetails extends BusinessEventDetailsController {
  _FakeEventDetails() : super(_NoService());
  int retries = 0;
  @override
  Future<void> loadFromRouteArguments() async {
    isLoading.value = false;
    errorMessage.value = 'Event failed to load';
  }

  @override
  Future<void> retryLoad() async => retries++;
}

class _FakeRouteDetails extends BusinessRouteDetailsController {
  _FakeRouteDetails() : super(_NoService());
}

/// A raffle's task opens its event (or route) on top of the raffle view.
/// Coming back, the raffle screen must still act on the raffle.
void main() {
  late _FakeRaffleDetails raffle;
  late _FakeEventDetails event;

  setUp(() {
    Get.testMode = true;
    raffle = _FakeRaffleDetails();
    Get.put<BusinessRaffleDetailsController>(raffle);
    event = _FakeEventDetails();
    Get.put<BusinessEventDetailsController>(event);
    Get.put<BusinessRouteDetailsController>(_FakeRouteDetails());
  });
  tearDown(Get.reset);

  testWidgets('back from a task\'s event, the raffle view still shows and '
      'retries the raffle', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(),
        getPages: [
          GetPage(name: '/raffle', page: () => const ViewActivityScreen()),
          GetPage(name: '/event', page: () => const ViewActivityScreen()),
        ],
      ),
    );

    Get.toNamed(
      '/raffle',
      arguments: {
        'raffleId': 'r1',
        'rafflesName': 'Spring raffle',
        'activityType': ActivityType.raffles.name,
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Raffle failed to load'), findsOneWidget);

    // Open the linked event, as tapping a raffle task does.
    Get.toNamed(
      '/event',
      arguments: {
        'eventId': 'e1',
        'title': 'Linked event',
        'activityType': ActivityType.event.name,
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Linked event'), findsOneWidget);

    Get.back();
    await tester.pumpAndSettle();

    // Force a rebuild of the raffle screen, then retry.
    raffle.errorMessage.value = 'Raffle failed again';
    await tester.pumpAndSettle();
    expect(find.text('Spring raffle'), findsOneWidget);
    expect(find.text('Raffle failed again'), findsOneWidget);
    expect(find.text('Event failed to load'), findsNothing);

    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is Text && (w.data == 'Try Again' || w.data == 'Retry'),
      ),
    );
    await tester.pump();
    expect(raffle.retries, 1);
    expect(event.retries, 0);
  });
}
