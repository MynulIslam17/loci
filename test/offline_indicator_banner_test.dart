import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/services/connectivity/connectivity_service.dart';
import 'package:loci/shared/widgets/offline_indicator_banner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(Get.reset);

  testWidgets('OfflineIndicatorBanner keeps child mounted stably when offline state changes', (tester) async {
    final connectivity = Get.put(ConnectivityService(), permanent: true);
    connectivity.isAppReady.value = true;
    connectivity.isOffline.value = false;
    connectivity.isOnline.value = true;
    connectivity.justReconnected.value = false;

    final controller = TextEditingController(text: 'Initial text');
    final focusNode = FocusNode();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OfflineIndicatorBanner(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Initial text'), findsOneWidget);
    focusNode.requestFocus();
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);

    // Simulate going offline
    connectivity.isOffline.value = true;
    connectivity.isOnline.value = false;
    await tester.pumpAndSettle();

    // Child text field must retain focus and text
    expect(find.text('Initial text'), findsOneWidget);
    expect(focusNode.hasFocus, isTrue);

    // Simulate reconnecting
    connectivity.isOffline.value = false;
    connectivity.isOnline.value = true;
    connectivity.justReconnected.value = true;
    await tester.pumpAndSettle();

    expect(find.text('Initial text'), findsOneWidget);
    expect(focusNode.hasFocus, isTrue);

    // Simulate reconnected banner dismiss
    connectivity.justReconnected.value = false;
    await tester.pumpAndSettle();

    expect(find.text('Initial text'), findsOneWidget);
    expect(focusNode.hasFocus, isTrue);

    controller.dispose();
    focusNode.dispose();
  });

  testWidgets('the strip pushes the app down instead of covering it', (
    tester,
  ) async {
    final connectivity = Get.put(ConnectivityService(), permanent: true);
    connectivity.isAppReady.value = true;
    connectivity.isOffline.value = false;
    connectivity.justReconnected.value = false;

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(400, 800),
            padding: EdgeInsets.only(top: 47),
            viewPadding: EdgeInsets.only(top: 47),
          ),
          child: OfflineIndicatorBanner(
            child: Builder(
              builder: (context) => Scaffold(
                appBar: AppBar(title: const Text('Title')),
                body: const Text('Body'),
              ),
            ),
          ),
        ),
      ),
    );
    final double titleOnline = tester.getTopLeft(find.text('Title')).dy;
    expect(find.text('Network offline.'), findsNothing);

    connectivity.isOffline.value = true;
    await tester.pumpAndSettle();
    final double barBottom = tester
        .getBottomLeft(find.text('Network offline.'))
        .dy;
    // The app bar sits fully below the strip (not under it)…
    expect(
      tester.getTopLeft(find.byType(AppBar)).dy,
      greaterThanOrEqualTo(barBottom),
    );
    // …and moved down by less than the strip's height, because the strip
    // takes over the status bar area.
    expect(tester.getTopLeft(find.text('Title')).dy, greaterThan(titleOnline));

    connectivity.isOffline.value = false;
    await tester.pumpAndSettle();
    expect(find.text('Network offline.'), findsNothing);
    expect(tester.getTopLeft(find.text('Title')).dy, titleOnline);
  });
}
