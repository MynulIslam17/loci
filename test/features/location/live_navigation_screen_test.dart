import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/location/presentation/bindings/live_navigation_binding.dart';
import 'package:loci/features/location/presentation/controllers/live_navigation_controller.dart';
import 'package:loci/features/location/presentation/pages/live_navigation_screen.dart';
import 'package:loci/features/location/presentation/widgets/navigation_route_sheet.dart';

void main() {
  testWidgets('navigation screen builds its reactive route card', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        initialBinding: LiveNavigationBinding(),
        home: const LiveNavigationScreen(),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Retry route'), findsOneWidget);
    expect(find.byIcon(Icons.directions_walk_rounded), findsOneWidget);
    final controller = Get.find<LiveNavigationController>();
    controller.estimatedDuration.value = '15 min';
    controller.remainingDistance.value = '1.2 km';
    await tester.pump();
    expect(find.text('15 min'), findsOneWidget);
    expect(find.text('1.2 km · Walking'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Drag up expands the panel; drag down collapses it again. The action
    // button stays visible in both states.
    final sheet = find.byType(NavigationRouteSheet);
    final initialHeight = tester.getSize(sheet).height;
    // The test destination is named "Destination": only the top bar shows
    // it while collapsed; expanded adds the label and the title.
    expect(find.text('Destination'), findsOneWidget);
    await tester.fling(find.text('15 min'), const Offset(0, -200), 800);
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet).height, greaterThan(initialHeight));
    expect(find.text('Destination'), findsNWidgets(3));
    expect(find.text('Retry route'), findsOneWidget);

    await tester.fling(find.text('15 min'), const Offset(0, 200), 800);
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet).height, initialHeight);
    expect(find.text('Retry route'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    Get.reset();
  });
}
