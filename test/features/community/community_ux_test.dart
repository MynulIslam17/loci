import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/community/data/models/single_community_response.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/my_community_controller.dart';
import 'package:loci/features/community/presentation/widgets/community_header_identity.dart';
import 'package:loci/features/community/presentation/widgets/community_member_header.dart';
import 'package:loci/shared/widgets/feed/expandable_text.dart';

/// Scripted API — no request leaves the test.
class _FakeService implements CommunityService {
  final communityAnswers = <Object>[];

  @override
  Future<CommunityModel> getSingleCommunity(String communityId) async {
    final a = communityAnswers.removeAt(0);
    if (a is Exception) throw a;
    return a as CommunityModel;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  group('community header', () {
    testWidgets('a failed load shows an error with Retry, which recovers', (
      tester,
    ) async {
      final api = _FakeService()
        ..communityAnswers.addAll([
          Exception('Server unavailable'),
          CommunityModel.fromJson({
            '_id': 'c1',
            'name': 'Cha & Chill Community',
            'business': {'name': 'Cha & Chill', 'location': 'Kalabagan, Dhaka'},
          }),
        ]);
      final controller = Get.put(MyCommunityController(api));
      controller.prepareForLoad('c1');
      await controller.fetchCommunity('c1');

      await tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(
            body: CommunityMemberHeader(
              fallbackName: 'Cha & Chill Community',
              appBarTitle: 'Cha & Chill Community',
            ),
          ),
        ),
      );
      expect(find.text("Couldn't load community details"), findsOneWidget);
      expect(find.text('Community'), findsNothing); // no fake placeholder

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't load community details"), findsNothing);
      expect(find.text('Kalabagan, Dhaka'), findsOneWidget);
    });

    testWidgets('the name is not repeated under an app bar that shows it', (
      tester,
    ) async {
      final community = CommunityModel.fromJson({
        '_id': 'c1',
        'name': 'Cha & Chill Community',
        'business': {'name': 'Cha & Chill', 'location': 'Kalabagan, Dhaka'},
      });
      Future<void> pump(String? appBarTitle) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommunityHeaderIdentity(
              community: community,
              appBarTitle: appBarTitle,
            ),
          ),
        ),
      );

      await pump('Cha & Chill Community');
      expect(find.text('Cha & Chill Community'), findsNothing);
      expect(find.text('Kalabagan, Dhaka'), findsOneWidget);

      // App bar fell back to a generic title: the header names it.
      await pump('Community');
      expect(find.text('Cha & Chill Community'), findsOneWidget);
    });
  });

  testWidgets('post text uses the body colour; "See more" the accent', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        ),
        home: const Scaffold(
          body: SizedBox(
            width: 200,
            child: ExpandableText(
              text:
                  'A long post body that will certainly need more than two '
                  'lines to show in a narrow card so the toggle appears.',
            ),
          ),
        ),
      ),
    );
    final scheme = Theme.of(
      tester.element(find.byType(ExpandableText)),
    ).colorScheme;
    final body = tester.widget<Text>(find.textContaining('A long post'));
    final toggle = tester.widget<Text>(find.text('See more'));
    expect(body.style?.color, scheme.onSurface);
    expect(toggle.style?.color, scheme.primary);
  });
}
