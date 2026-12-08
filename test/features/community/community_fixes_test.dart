import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/enums/announcement_type.dart';
import 'package:loci/core/enums/community_role.dart';
import 'package:loci/core/utils/member_parse.dart';
import 'package:loci/features/community/data/models/announcement_model.dart';
import 'package:loci/features/community/data/models/announcement_response.dart';
import 'package:loci/features/community/data/models/comment_model.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/announcement_controller.dart';
import 'package:loci/features/community/presentation/controllers/announcements_comment_controller.dart';
import 'package:loci/features/community/presentation/controllers/post_poll_option_controller.dart';
import 'package:loci/features/community/presentation/widgets/community_avatar.dart';
import 'package:loci/features/community/presentation/widgets/community_card.dart';
import 'package:loci/features/community/presentation/widgets/member_list_header.dart';
import 'package:loci/features/community/presentation/widgets/tabs/tab_body_wrapper.dart';
import 'package:loci/shared/widgets/feed/post_comment_section.dart';

/// Mocked API: every response is scripted by the test, nothing hits the server.
class _FakeService implements CommunityService {
  /// Answers for `getAnnouncements`, consumed in order. An [Exception] throws.
  final List<Object> announcementAnswers = [];
  int announcementCalls = 0;

  /// Raw `data` of the add-poll-option response.
  Object? pollOptionResponse;

  /// Raw `data` of the post-comment response, or an [Exception] to throw.
  Object? postCommentResponse;

  @override
  Future<AnnouncementResponse> getAnnouncements({
    required String communityId,
    required String type,
    required int page,
    required int limit,
    String? search,
  }) async {
    announcementCalls++;
    final answer = announcementAnswers.removeAt(0);
    if (answer is Exception) throw answer;
    return answer as AnnouncementResponse;
  }

  @override
  Future<PollOptionUpdate?> addPollOption({
    required String announcementId,
    required String text,
    String? imageUrl,
    String? businessId,
    String? placeId,
  }) async => PollOptionUpdate.fromResponseData(pollOptionResponse);

  @override
  Future<CommentModel?> postAnnouncementComment({
    required String postId,
    required String content,
  }) async {
    final r = postCommentResponse;
    if (r is Exception) throw r;
    return CommentModel.tryParse(r);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _pollPost() => {
  '_id': 'post-1',
  'type': 'question',
  'qtype': 'poll',
  'communityId': 'c1',
  'pollQuestion': 'Best tea in Dhaka?',
  'createdBy': {'_id': 'u1', 'name': 'Noyon Khan', 'avatar': 'a.png'},
  'isLiked': true,
  'likeCount': 4,
  'commentCount': 2,
  'createdAt': '2026-08-23T14:29:00Z',
  'updatedAt': '2026-08-23T14:29:00Z',
  'pollOptions': [
    {'_id': 'o1', 'text': 'Toy0', 'voteCount': 1},
    {'_id': 'o2', 'text': 'Betopta', 'voteCount': 0},
  ],
};

AnnouncementResponse _page(List<Map<String, dynamic>> items) =>
    AnnouncementResponse.fromJson({
      'success': true,
      'data': items,
      'meta': {'total': items.length, 'page': 1, 'limit': 10},
    });

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  // ── Comments: malformed data ────────────────────────────────────────────
  group('comment parsing', () {
    test('a comment from a deleted user does not break the list', () {
      final res = CommentResponse.fromJson({
        'data': [
          {
            '_id': 'c1',
            'content': 'Nice',
            'createdAt': '2026-12-01T10:00:00Z',
            'user': {'_id': 'u1', 'name': 'Alex', 'avatar': 'x.png'},
          },
          {'_id': 'c2', 'content': 'Deleted user', 'user': null},
          {
            '_id': 'c3',
            'content': 'No avatar',
            'user': {'_id': 'u3', 'name': 'Sam'},
          },
          {'_id': 'c4', 'content': 'Id only', 'user': 'u4'},
          {
            '_id': 'c5',
            'content': 'Blank name',
            'user': {'_id': 'u5', 'name': '  '},
          },
          'not a comment',
          null,
        ],
        'meta': {'total': 5, 'page': 1, 'limit': 10},
      });

      expect(res.comments.map((c) => c.id), ['c1', 'c2', 'c3', 'c4', 'c5']);
      expect(res.comments[0].author.name, 'Alex');
      expect(res.comments[1].author.name, CommentAuthor.unknownName);
      expect(res.comments[2].author.avatar, '');
      expect(res.comments[3].author.id, 'u4');
      expect(res.comments[4].author.name, CommentAuthor.unknownName);
      expect(res.comments[1].createdAt, '');
    });

    test('missing data or meta gives an empty page, not a crash', () {
      final res = CommentResponse.fromJson({'success': true});
      expect(res.comments, isEmpty);
      expect(res.meta.hasNextPage, isFalse);
    });
  });

  // ── Comments: failed submission ─────────────────────────────────────────
  group('posting a comment', () {
    test('a failed post reports why and leaves the list unchanged', () async {
      final api = _FakeService()
        ..postCommentResponse = Exception('Comments are closed');
      final ctrl = Get.put(CommentController(api));

      final ok = await ctrl.postComment(content: 'Hi', postId: 'p1');

      expect(ok, isFalse);
      expect(ctrl.postErrorMessage.value, 'Comments are closed');
      expect(ctrl.comments, isEmpty);
      expect(ctrl.isPosting.value, isFalse);
    });

    test('a saved comment with an unreadable response still counts as '
        'posted (no duplicate retry)', () async {
      final api = _FakeService()..postCommentResponse = 'ok';
      final ctrl = Get.put(CommentController(api));

      final ok = await ctrl.postComment(content: 'Hello', postId: 'p1');

      expect(ok, isTrue);
      expect(ctrl.postErrorMessage.value, isNull);
    });

    Future<TextEditingController> pumpSection(
      WidgetTester tester, {
      required FutureOr<Object?> Function(String) onSend,
      String? loadError,
      VoidCallback? onRetry,
    }) async {
      final input = TextEditingController();
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: PostCommentSection(
              comments: const [],
              controller: input,
              currentUserImage: '',
              scrollController: ScrollController(),
              paginationLoading: false,
              onSendTap: onSend,
              loadErrorMessage: loadError,
              onRetry: onRetry,
            ),
          ),
        ),
      );
      return input;
    }

    testWidgets('failed send keeps the typed text', (tester) async {
      final input = await pumpSection(tester, onSend: (_) async => false);
      await tester.enterText(find.byType(TextFormField), 'My comment');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send comment'));
      await tester.pumpAndSettle();
      expect(input.text, 'My comment');
    });

    testWidgets('a send that throws keeps the typed text', (tester) async {
      final input = await pumpSection(
        tester,
        onSend: (_) async => throw Exception('offline'),
      );
      await tester.enterText(find.byType(TextFormField), 'My comment');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send comment'));
      await tester.pumpAndSettle();
      expect(input.text, 'My comment');
    });

    testWidgets('successful send clears the field', (tester) async {
      final input = await pumpSection(tester, onSend: (_) async => true);
      await tester.enterText(find.byType(TextFormField), 'My comment');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send comment'));
      await tester.pumpAndSettle();
      expect(input.text, isEmpty);
    });

    testWidgets('home-style void callbacks still clear the field', (
      tester,
    ) async {
      Future<void> homeSend(String _) async {}
      final input = await pumpSection(tester, onSend: homeSend);
      await tester.enterText(find.byType(TextFormField), 'My comment');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send comment'));
      await tester.pumpAndSettle();
      expect(input.text, isEmpty);
    });

    testWidgets('empty field cannot be sent', (tester) async {
      var calls = 0;
      await pumpSection(
        tester,
        onSend: (_) async {
          calls++;
          return true;
        },
      );
      await tester.tap(find.bySemanticsLabel('Send comment'));
      await tester.pumpAndSettle();
      expect(calls, 0);
    });

    testWidgets('a load failure shows the error with Retry, not '
        '"No comments yet"', (tester) async {
      var retried = 0;
      await pumpSection(
        tester,
        onSend: (_) async => true,
        loadError: 'Could not load comments',
        onRetry: () => retried++,
      );
      expect(find.text('No comments yet'), findsNothing);
      expect(find.textContaining('Could not load comments'), findsOneWidget);
      await tester.tap(find.byType(ElevatedButton).first);
      await tester.pump();
      expect(retried, 1);
    });
  });

  // ── Poll options ────────────────────────────────────────────────────────
  group('adding a poll option', () {
    late _FakeService api;
    late AnnouncementController announcements;

    setUp(() async {
      api = _FakeService()..announcementAnswers.add(_page([_pollPost()]));
      announcements = Get.put(AnnouncementController(api));
      await announcements.init('c1');
    });

    void expectPostIntact(AnnouncementModel post) {
      expect(post.pollQuestion, 'Best tea in Dhaka?');
      expect(post.createdBy?.name, 'Noyon Khan');
      expect(post.isLiked, isTrue);
      expect(post.likeCount, 4);
      expect(post.commentCount, 2);
      expect(post.communityId, 'c1');
    }

    test('a single-option response is appended, post content kept', () async {
      api.pollOptionResponse = {
        '_id': 'o3',
        'text': 'Cha Wala',
        'voteCount': 0,
      };
      final update = await PostPollOptionController(
        api,
      ).addPollOption(announcementId: 'post-1', question: 'Cha Wala');

      expect(announcements.applyPollOptionUpdate('post-1', update!), isTrue);

      final post = announcements.announcementMap['post-1']!;
      expectPostIntact(post);
      expect(post.pollOptions!.map((o) => o.text), [
        'Toy0',
        'Betopta',
        'Cha Wala',
      ]);
    });

    test('a full-post response only replaces the options', () async {
      // Server echo without author or like state (unpopulated document).
      api.pollOptionResponse = {
        '_id': 'post-1',
        'type': 'question',
        'pollOptions': [
          {'_id': 'o1', 'text': 'Toy0', 'voteCount': 1},
          {'_id': 'o2', 'text': 'Betopta', 'voteCount': 0},
          {'_id': 'o3', 'text': 'Cha Wala', 'voteCount': 0},
        ],
      };
      final update = await PostPollOptionController(
        api,
      ).addPollOption(announcementId: 'post-1', question: 'Cha Wala');

      expect(announcements.applyPollOptionUpdate('post-1', update!), isTrue);

      final post = announcements.announcementMap['post-1']!;
      expectPostIntact(post);
      expect(post.pollOptions!.map((o) => o.id), ['o1', 'o2', 'o3']);
    });

    test('the same option is never shown twice', () {
      final again = PollOptionUpdate.fromResponseData({
        '_id': 'o2',
        'text': 'Betopta',
      })!;
      announcements.applyPollOptionUpdate('post-1', again);
      expect(
        announcements.announcementMap['post-1']!.pollOptions,
        hasLength(2),
      );
    });

    test('an unknown post asks the caller to refetch', () {
      final update = PollOptionUpdate.fromResponseData({
        '_id': 'o9',
        'text': 'X',
      })!;
      expect(announcements.applyPollOptionUpdate('missing', update), isFalse);
    });

    test('an empty or unrecognised response is ignored', () {
      expect(PollOptionUpdate.fromResponseData(null), isNull);
      expect(PollOptionUpdate.fromResponseData({'pollOptions': []}), isNull);
      expect(PollOptionUpdate.fromResponseData({'foo': 1}), isNull);
    });
  });

  // ── Tab error state ─────────────────────────────────────────────────────
  group('community tab', () {
    Future<_FakeService> pumpTab(
      WidgetTester tester,
      List<Object> answers,
    ) async {
      final api = _FakeService()..announcementAnswers.addAll(answers);
      final ctrl = Get.put(AnnouncementController(api));
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: TabBodyWrapper(
              tabType: AnnouncementType.question,
              headerAboveList: true,
              builder: () => Column(
                children: [
                  for (final p in ctrl.announcementsFor(
                    AnnouncementType.question,
                  ))
                    Text(p.pollQuestion ?? ''),
                ],
              ),
            ),
          ),
        ),
      );
      ctrl.init('c1');
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('a failed first load shows the error and Retry recovers', (
      tester,
    ) async {
      final api = await pumpTab(tester, [
        Exception('Server unavailable'),
        _page([_pollPost()]),
      ]);

      expect(find.textContaining('Server unavailable'), findsOneWidget);
      expect(find.byType(ElevatedButton), findsOneWidget);

      await tester.tap(find.byType(ElevatedButton));
      await tester.pumpAndSettle();

      expect(api.announcementCalls, 2);
      expect(find.textContaining('Server unavailable'), findsNothing);
      expect(find.text('Best tea in Dhaka?'), findsOneWidget);
    });

    testWidgets('a successful empty load still shows the empty state', (
      tester,
    ) async {
      await pumpTab(tester, [_page([])]);
      expect(find.text('No questions yet'), findsOneWidget);
    });
  });

  // ── UI copy ─────────────────────────────────────────────────────────────
  group('labels', () {
    test('member nouns are singular only for one', () {
      expect(memberNoun(0), 'Members');
      expect(memberNoun(1), 'Member');
      expect(memberNoun(3), 'Members');
      expect(memberCountLabel(1), '1 member');
      expect(memberCountLabel(3), '3 members');
      expect(memberCountLabel(1500), '2K members');
    });

    test('community initials skip "Community" and symbols', () {
      expect(communityInitials('Cha & Chill Kalabagan Community'), 'CC');
      expect(communityInitials('Burger King | Gulshan 2 Community'), 'BK');
      expect(communityInitials('betopia Community'), 'B');
      expect(communityInitials('Community'), 'C');
      expect(communityInitials('   '), '?');
    });

    test('owners and members do not see the "Join …" invitation', () {
      const invite =
          'Join the Cha & Chill Kalabagan community to participate in polls '
          'and stay updated!';
      expect(
        communityCardDescription(
          description: invite,
          role: CommunityRole.owner,
        ),
        startsWith('You manage this community'),
      );
      expect(
        communityCardDescription(
          description: invite,
          role: CommunityRole.member,
        ),
        startsWith("You're a member"),
      );
      // Discover keeps the invitation.
      expect(communityCardDescription(description: invite, role: null), invite);
      // A custom description is never replaced.
      expect(
        communityCardDescription(
          description: 'Tea lovers of Kalabagan',
          role: CommunityRole.owner,
        ),
        'Tea lovers of Kalabagan',
      );
    });

    testWidgets('member list header shows matches while searching', (
      tester,
    ) async {
      Future<void> pump(int count, int? matches) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MemberListHeader(
              count: count,
              matchCount: matches,
              isLoading: false,
            ),
          ),
        ),
      );

      await pump(3, null);
      expect(find.text('3 members'), findsOneWidget);
      await pump(1, null);
      expect(find.text('1 member'), findsOneWidget);
      await pump(3, 1);
      expect(find.text('1 of 3 members'), findsOneWidget);
    });

    testWidgets('a community without a logo shows its initials', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CommunityAvatar(
              name: 'Smashed Burgers Community',
              imageUrl: '',
            ),
          ),
        ),
      );
      expect(find.text('SB'), findsOneWidget);
      expect(find.byIcon(Icons.broken_image), findsNothing);
    });
  });
}
