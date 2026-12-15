import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/community/data/community_api_exception.dart';
import 'package:loci/features/community/data/repositories/community_repository.dart';
import 'package:loci/features/community/domain/community_qr_code.dart';
import 'package:loci/features/community/presentation/utils/community_link_handler.dart';
import 'package:loci/features/community/presentation/utils/report_content_flow.dart';
import 'package:loci/shared/widgets/feed/report_content_sheet.dart';
import 'package:loci/shared/widgets/feed/user_post_header.dart';

void main() {
  group('report reasons', () {
    test('send the API values', () {
      expect(ReportReason.values.map((r) => r.value), [
        'spam',
        'harassment',
        'hate_speech',
        'inappropriate_content',
        'impersonation',
        'other',
      ]);
    });

    test('error codes become plain messages', () {
      const already = CommunityApiException(
        'You have already reported this post',
        code: CommunityErrorCode.alreadyReported,
        statusCode: 409,
      );
      const own = CommunityApiException(
        "You can't report your own comment",
        code: CommunityErrorCode.cannotReportOwn,
        statusCode: 400,
      );
      expect(
        reportErrorMessage(already, 'post'),
        "You've already reported this post.",
      );
      expect(
        reportErrorMessage(own, 'comment'),
        "You can't report your own comment.",
      );
      expect(
        reportErrorMessage(const CommunityApiException('Not allowed'), 'post'),
        'Not allowed',
      );
      expect(
        reportErrorMessage(Exception('socket'), 'post'),
        "Couldn't send the report. Please try again.",
      );
    });
  });

  group('post menu', () {
    Widget header({VoidCallback? onDelete, VoidCallback? onReport}) =>
        MaterialApp(
          home: Scaffold(
            body: UserPostHeader(
              fullName: 'Alex',
              date: 'now',
              category: '',
              imagePath: '',
              onDelete: onDelete,
              onReport: onReport,
            ),
          ),
        );

    testWidgets('someone else\'s post offers Report only', (tester) async {
      var reported = 0;
      await tester.pumpWidget(header(onReport: () => reported++));
      await tester.tap(find.byTooltip('Post options'));
      await tester.pumpAndSettle();
      expect(find.text('Report post'), findsOneWidget);
      expect(find.text('Delete post'), findsNothing);
      await tester.tap(find.text('Report post'));
      await tester.pumpAndSettle();
      expect(reported, 1);
    });

    testWidgets('no callbacks: no menu', (tester) async {
      await tester.pumpWidget(header());
      expect(find.byTooltip('Post options'), findsNothing);
    });

    testWidgets('the report sheet needs a reason before sending', (
      tester,
    ) async {
      ReportChoice? choice;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  choice = await showReportContentSheet(context, what: 'post'),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final send = find.widgetWithText(FilledButton, 'Send report');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);

      await tester.tap(find.text('Spam'));
      await tester.enterText(find.byType(TextField), '  buy followers  ');
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(choice?.reason, ReportReason.spam);
      expect(choice?.details, 'buy followers');
    });
  });

  group('mention search query', () {
    test('sends lat and lng as separate numbers, or neither', () {
      expect(mentionSearchParams(' cafe ', lat: 23.78123456, lng: 90.4071234), {
        'search': 'cafe',
        'limit': 20,
        'lat': '23.78123',
        'lng': '90.40712',
      });
      expect(mentionSearchParams('cafe', lat: 23.7), {
        'search': 'cafe',
        'limit': 20,
      });
      expect(
        mentionSearchParams('cafe', lat: double.nan, lng: 1).containsKey('lat'),
        isFalse,
      );
    });
  });

  group('join links', () {
    test('loci:// and https links give the code; others are ignored', () {
      expect(
        communityJoinCodeFromLink(Uri.parse('loci://c/COMMUNITY-0A4EC9F7')),
        'COMMUNITY-0A4EC9F7',
      );
      expect(
        communityJoinCodeFromLink(
          Uri.parse('https://lociapp.io/c/COMMUNITY-0A4EC9F7'),
        ),
        'COMMUNITY-0A4EC9F7',
      );
      expect(
        communityJoinCodeFromLink(Uri.parse('loci://stripe-redirect/x')),
        isNull,
      );
      expect(
        communityJoinCodeFromLink(Uri.parse('loci://c/not-a-code')),
        isNull,
      );
      expect(
        communityJoinCodeFromLink(Uri.parse('loci://c/COMMUNITY-1/extra')),
        isNull,
      );
      expect(
        communityJoinCodeFromLink(
          Uri.parse('https://evil.example/c/COMMUNITY-1'),
        ),
        isNull,
      );
      // The scanner accepts the app link too.
      expect(communityJoinCodeFrom('loci://c/COMMUNITY-ABC'), 'COMMUNITY-ABC');
    });

    test('a link opened while signed out waits instead of joining', () {
      Get.reset();
      final handler = CommunityLinkHandler.instance;
      handler.handleLink(Uri.parse('https://example.com/other'));
      expect(handler.pendingCode, isNull);
      handler.handleLink(Uri.parse('loci://c/COMMUNITY-WAIT1'));
      handler.onRoute('/bottomNav'); // no AuthController: not signed in
      expect(handler.pendingCode, 'COMMUNITY-WAIT1');
    });

    group('invite copied by the invitation page, after installing', () {
      Future<String?> check(
        CommunityLinkHandler handler, {
        bool firstTime = true,
        bool mayHaveLink = true,
        String? clipboard,
        List<String>? reads,
      }) async {
        await handler.checkDeferredInvite(
          firstTime: () async => firstTime,
          mayHaveLink: () async => mayHaveLink,
          readClipboard: () async {
            reads?.add('read');
            return clipboard;
          },
        );
        return handler.pendingCode;
      }

      test('a Loci invite on the clipboard is offered after sign-in', () async {
        Get.reset();
        final handler = CommunityLinkHandler.instance;
        final code = await check(
          handler,
          clipboard: ' https://lociapp.io/c/COMMUNITY-DEFER1 ',
        );
        expect(code, 'COMMUNITY-DEFER1');
      });

      test('other clipboard text is ignored', () async {
        final handler = CommunityLinkHandler.instance;
        final before = handler.pendingCode;
        for (final text in [
          'https://example.com/c/COMMUNITY-NOPE',
          'hello',
          '',
        ]) {
          expect(await check(handler, clipboard: text), before, reason: text);
        }
      });

      test('no link on the clipboard (iOS): it is not even read', () async {
        final reads = <String>[];
        await check(
          CommunityLinkHandler.instance,
          mayHaveLink: false,
          clipboard: 'https://lociapp.io/c/COMMUNITY-X',
          reads: reads,
        );
        expect(reads, isEmpty, reason: 'reading would show the paste prompt');
      });

      test('only once per install', () async {
        final reads = <String>[];
        await check(
          CommunityLinkHandler.instance,
          firstTime: false,
          clipboard: 'https://lociapp.io/c/COMMUNITY-X',
          reads: reads,
        );
        expect(reads, isEmpty);
      });
    });
  });
}
