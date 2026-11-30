import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loci/features/subscription/presentation/pages/subscription_details_screen.dart';

void main() {
  testWidgets('activating bar tells the user the payment went through', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: ActivatingPlanBar(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Activating your plan…'), findsOneWidget);
    expect(find.text('Payment received'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
