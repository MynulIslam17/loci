import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:loci/features/onboarding/data/models/onboarding_item.dart';
import 'package:loci/features/onboarding/presentation/pages/onboarding_screen.dart';
import 'package:loci/features/onboarding/presentation/widgets/onboarding_bottom_bar.dart';
import 'package:loci/routes/app_routes.dart';

void main() {
  const List<OnboardingItem> items = OnboardingItem.defaultItems;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      GetMaterialApp(
        home: const OnboardingScreen(),
        getPages: <GetPage<dynamic>>[
          GetPage<dynamic>(
            name: AppRoutes.login,
            page: () => const Scaffold(body: Text('LOGIN PAGE')),
          ),
        ],
      ),
    );
    // Entrance animation (the backdrop keeps drifting, so never settles).
    await tester.pump(const Duration(milliseconds: 1000));
  }

  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  tearDown(Get.reset);

  test('every step has an animation that is bundled and valid', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(items, hasLength(3));
    expect(items.map((OnboardingItem i) => i.lottiePath).toSet(), hasLength(3));
    for (final OnboardingItem item in items) {
      final ByteData bytes = await rootBundle.load(item.lottiePath);
      final LottieComposition composition =
          await LottieComposition.fromByteData(bytes);
      expect(composition.duration, greaterThan(Duration.zero));
    }
  });

  testWidgets('starts on the first step with Skip and a Next button', (
    WidgetTester tester,
  ) async {
    await open(tester);
    expect(find.text(items[0].title), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.bySemanticsLabel('Next'), findsOneWidget);
    expect(find.text('Get started'), findsNothing);
    expect(find.byType(Lottie), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Next goes forward one step at a time', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Next'));
    await settle(tester);
    expect(find.text(items[1].title), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Next'));
    await settle(tester);
    expect(find.text(items[2].title), findsOneWidget);
    expect(find.text('Get started'), findsOneWidget);
  });

  testWidgets('swiping changes steps in both directions', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await settle(tester);
    expect(find.text(items[1].title), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(300, 0), 1200);
    await settle(tester);
    expect(find.text(items[0].title), findsOneWidget);
  });

  testWidgets('last step: Skip hides and Get started opens login', (
    WidgetTester tester,
  ) async {
    await open(tester);
    for (int i = 0; i < items.length - 1; i++) {
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
      await settle(tester);
    }
    expect(find.text(items.last.title), findsOneWidget);
    final IgnorePointer skipGuard = tester.widget<IgnorePointer>(
      find
          .ancestor(of: find.text('Skip'), matching: find.byType(IgnorePointer))
          .first,
    );
    expect(skipGuard.ignoring, isTrue);
    await tester.tap(find.text('Get started'));
    await settle(tester);
    expect(find.text('LOGIN PAGE'), findsOneWidget);
  });

  testWidgets('Skip opens login from the first step', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Skip'));
    await settle(tester);
    expect(find.text('LOGIN PAGE'), findsOneWidget);
  });

  testWidgets('indicator pill follows the swipe between dots', (
    WidgetTester tester,
  ) async {
    double widthOf(int dot) {
      final double box = tester
          .getSize(
            find
                .descendant(
                  of: find.byType(OnboardingPageIndicator),
                  matching: find.byType(Container),
                )
                .at(dot),
          )
          .width;
      return dot == 2 ? box : box - 8; // all but the last dot carry an 8px gap
    }

    Future<void> show(double page) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: OnboardingPageIndicator(page: page, count: 3)),
        ),
      ),
    );

    await show(0);
    expect(widthOf(0), 28);
    expect(widthOf(1), 8);
    await show(.5); // halfway: both neighbours partly stretched
    expect(widthOf(0), inExclusiveRange(8, 28));
    expect(widthOf(1), inExclusiveRange(8, 28));
    await show(2);
    expect(widthOf(2), 28);
    expect(widthOf(0), 8);
  });

  testWidgets('Next button grows into "Get started" only on the last step', (
    WidgetTester tester,
  ) async {
    Future<void> show({required bool expanded}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: OnboardingNextButton(
              progress: expanded ? 1 : 1 / 3,
              expanded: expanded,
              onPressed: () {},
            ),
          ),
        ),
      ),
    );

    await show(expanded: false);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.getSize(find.byType(OnboardingNextButton)).width, 64);
    expect(find.text('Get started'), findsNothing);

    await show(expanded: true);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.getSize(find.byType(OnboardingNextButton)).width, 172);
    expect(find.text('Get started'), findsOneWidget);
  });
}
