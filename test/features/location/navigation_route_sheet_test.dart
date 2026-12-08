import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/location/presentation/controllers/live_navigation_controller.dart';
import 'package:loci/features/location/presentation/widgets/navigation_route_sheet.dart';

/// Layout checks for the navigation panel: it must fit small phones and
/// large text without overflow, and the action button must stay visible.
void main() {
  late LiveNavigationController controller;

  setUp(() {
    Get.testMode = true;
    controller = Get.put(LiveNavigationController());
  });

  tearDown(Get.reset);

  Future<void> pumpSheet(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: NavigationRouteSheet(
                controller: controller,
                onHeightChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  for (final (name, size, scale) in [
    ('iPhone SE', const Size(320, 568), 1.0),
    ('iPhone SE, large text', const Size(320, 568), 1.35),
    ('iPhone Pro Max', const Size(440, 956), 1.0),
  ]) {
    testWidgets('$name: error state lays out cleanly, expanded too', (
      tester,
    ) async {
      await pumpSheet(tester, size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      // No Maps key in tests, so the controller reports it as an error.
      expect(find.text('Retry route'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);

      await tester.tap(find.text('No route yet'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Destination'), findsWidgets);
      // The button is still on screen after expanding.
      final button = tester.getRect(find.text('Retry route'));
      expect(button.bottom, lessThanOrEqualTo(size.height));
    });
  }

  testWidgets('walk / ride switch calls the controller', (tester) async {
    await pumpSheet(tester, size: const Size(390, 844));
    await tester.tap(find.text('Ride'));
    await tester.pump();
    expect(controller.selectedTravelMode.value, 'twoWheeler');
  });

  testWidgets('offline: notice replaces the error and Walk / Ride pauses', (
    tester,
  ) async {
    controller.isOffline.value = true;
    await pumpSheet(tester, size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    expect(find.textContaining("You're offline"), findsOneWidget);
    expect(find.byIcon(Icons.error_outline_rounded), findsNothing);

    await tester.tap(find.text('Ride'), warnIfMissed: false);
    await tester.pump();
    expect(controller.selectedTravelMode.value, 'walking');

    await controller.changeTravelMode('twoWheeler');
    expect(controller.selectedTravelMode.value, 'walking');

    controller.isOffline.value = false;
    await tester.pump();
    expect(find.textContaining("You're offline"), findsNothing);
  });
}
