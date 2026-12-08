import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/network/network_response.dart';
import 'package:loci/features/legal/data/legal_repository.dart';
import 'package:loci/features/legal/presentation/pages/legal_screen.dart';
import 'package:loci/features/legal/presentation/widgets/legal_text.dart';

class _Network extends NetworkCaller {
  _Network(this.answer) : super(onUnAuthorize: () {}, accessToken: () => '');

  NetworkResponse Function(String url) answer;
  final List<String> calls = [];

  @override
  Future<NetworkResponse> getRequest({
    required String url,
    Map<String, dynamic>? queryParams,
    bool isRetry = false,
  }) async {
    calls.add(url);
    return answer(url);
  }
}

NetworkResponse _doc(String type, String content) => NetworkResponse(
  isSuccess: true,
  statusCode: 200,
  body: {
    'success': true,
    'data': {
      'type': type,
      'title': 'Privacy Policy',
      'content': content,
      'updatedAt': '2026-12-01T00:00:00.000Z',
      'isDraft': false,
    },
  },
);

void main() {
  setUp(LegalRepository.clearCache);

  group('legal text format', () {
    test('headings, paragraphs and lists, like the backend web page', () {
      final blocks = parseLegalText(
        '# Title\n\nFirst line\nsame paragraph\n\n- one\n- two\n## Section\nLast',
      );
      expect(blocks, hasLength(5));
      expect((blocks[0] as LegalTitle).text, 'Title');
      expect((blocks[1] as LegalParagraph).text, 'First line same paragraph');
      expect((blocks[2] as LegalList).items, ['one', 'two']);
      expect((blocks[3] as LegalHeading).text, 'Section');
      expect((blocks[4] as LegalParagraph).text, 'Last');
    });

    test('groups blocks under their heading; the title is left out', () {
      final sections = groupLegalSections(
        parseLegalText('# Title\n\nIntro\n\n## A\n- one\n\n## B\nText'),
      );
      expect(sections.map((s) => s.heading), [null, 'A', 'B']);
      expect((sections[0].blocks.single as LegalParagraph).text, 'Intro');
      expect((sections[1].blocks.single as LegalList).items, ['one']);
    });
  });

  group('LegalRepository', () {
    test('asks GET /legal/<type> and keeps the answer', () async {
      final net = _Network((_) => _doc('privacy-policy', 'Text'));
      final repo = LegalRepository(net);
      final doc = await repo.fetch(LegalPage.privacyPolicy, refresh: true);
      expect(doc.content, 'Text');
      expect(doc.updatedAt, DateTime.utc(2026, 12, 1));
      expect(net.calls.single, endsWith('/legal/privacy-policy'));

      await repo.fetch(LegalPage.privacyPolicy);
      expect(net.calls, hasLength(1), reason: 'served from memory');
    });

    test('a failed load throws so the screen can offer a retry', () async {
      final net = _Network(
        (_) => NetworkResponse(isSuccess: false, statusCode: 500),
      );
      expect(
        LegalRepository(net).fetch(LegalPage.terms, refresh: true),
        throwsException,
      );
    });
  });

  group('LegalScreen', () {
    setUp(() => Get.testMode = true);

    testWidgets('shows the text from the backend under the page title', (
      tester,
    ) async {
      final net = _Network(
        (_) => _doc('privacy-policy', '# Privacy Policy\n\n## Data\n- Email'),
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: LegalScreen(
            page: LegalPage.privacyPolicy,
            repository: LegalRepository(net),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Privacy Policy'),
        findsNWidgets(2),
        reason: 'app bar and page header',
      );
      expect(find.text('Data'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
    });

    testWidgets('offline: an error with Try Again, which reloads', (
      tester,
    ) async {
      var fail = true;
      final net = _Network(
        (_) => fail
            ? NetworkResponse(isSuccess: false, statusCode: -1)
            : _doc('about', 'All good'),
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: LegalScreen(
            page: LegalPage.about,
            repository: LegalRepository(net),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not load About Loci'), findsOneWidget);

      fail = false;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('All good'), findsOneWidget);
    });
  });
}
