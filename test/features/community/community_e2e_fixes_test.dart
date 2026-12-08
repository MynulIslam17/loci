import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/enums/announcement_type.dart';
import 'package:loci/core/enums/route_type.dart';
import 'package:loci/features/community/data/community_api_exception.dart';
import 'package:loci/features/community/data/models/announcement_model.dart';
import 'package:loci/features/community/data/models/comment_model.dart';
import 'package:loci/features/community/data/models/community_member_response_model.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/announcement_controller.dart';
import 'package:loci/features/community/presentation/controllers/announcements_comment_controller.dart';
import 'package:loci/features/community/presentation/controllers/community_member_controller.dart';
import 'package:loci/features/community/presentation/controllers/community_screen_controller.dart';
import 'package:loci/features/community/presentation/controllers/my_community_controller.dart';
import 'package:loci/features/community/data/models/single_community_response.dart';
import 'package:loci/features/community/presentation/widgets/community_tab_empty_state.dart';

/// Scripted API — nothing reaches the server.
class _FakeService implements CommunityService {
  int commentListCalls = 0;
  Object? addMemberError;

  @override
  Future<CommentResponse> getAnnouncementComments({
    required String postId,
    required int page,
    required int limit,
  }) async {
    commentListCalls++;
    // The fixed API: notices too, newest first.
    return CommentResponse.fromJson({
      'data': [
        {
          '_id': 'newer',
          'content': 'second',
          'createdAt': '2026-12-02T03:08:00.000Z',
          'user': {'_id': 'u2', 'name': 'Member'},
        },
        {
          '_id': 'old',
          'content': 'first',
          'createdAt': '2026-12-02T03:06:18.110Z',
          'user': {'_id': 'u1', 'name': 'Owner'},
        },
      ],
      'meta': {'total': 2, 'page': 1, 'limit': limit},
    });
  }

  @override
  Future<CommentModel?> postAnnouncementComment({
    required String postId,
    required String content,
  }) async => CommentModel.fromJson({
    '_id': 'new',
    'content': content,
    'createdAt': '2026-12-02T03:10:00.000Z',
    'user': {'_id': 'u1', 'name': 'Owner'},
  });

  @override
  Future<CommunityMemberResponseModel> getCommunityMembers({
    required String communityId,
    required int page,
    required int limit,
    String? searchTerm,
  }) async => CommunityMemberResponseModel.fromJson({
    'data': <Object>[],
    'meta': {'total': 0, 'page': 1, 'limit': 20},
  });

  @override
  Future<String> addCommunityMember({
    required String communityId,
    required String email,
    String? note,
  }) async {
    if (addMemberError != null) throw addMemberError!;
    return 'Member added';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A notice exactly as `GET /community-announcements?type=notice` returns it.
AnnouncementModel _notice() => AnnouncementModel.fromJson({
  '_id': 'n1',
  'type': 'notice',
  'communityId': 'c1',
  'details': 'QA notice',
  'createdAt': '2026-12-02T03:05:43.699Z',
  'updatedAt': '2026-12-02T03:06:14.873Z',
  'commentCount': 2,
});

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  group('notice comments', () {
    late _FakeService api;
    late CommentController comments;

    setUp(() {
      api = _FakeService();
      Get.put(AnnouncementController(api)).announcementMap['n1'] = _notice();
      comments = Get.put(CommentController(api));
    });

    test('load from the paginated endpoint like every other type', () async {
      await comments.fetchComments(postId: 'n1');
      expect(api.commentListCalls, 1);
      expect(comments.comments.map((c) => c.content), ['second', 'first']);
      expect(comments.errorMessage.value, isNull);
    });
  });

  group('members', () {
    late _FakeService api;
    late CommunityMemberController members;

    setUp(() async {
      api = _FakeService();
      members = Get.put(CommunityMemberController(api));
      await members.init(communityId: 'c1');
    });

    test('a failed add never turns the list into a load error', () async {
      api.addMemberError = const CommunityApiException(
        'Already a member',
        code: CommunityErrorCode.alreadyMember,
        statusCode: 409,
      );
      expect(await members.addMember(email: 'member@example.com'), isFalse);

      expect(members.errorMessage.value, isNull);
      expect(
        members.actionErrorMessage.value,
        'This person is already a member of the community.',
      );
    });

    test('add errors are chosen by backend code, not wording', () {
      String text(String code) => CommunityMemberController.addMemberErrorText(
        CommunityApiException('any wording', code: code),
      );
      expect(
        text(CommunityErrorCode.alreadyMember),
        'This person is already a member of the community.',
      );
      expect(
        text(CommunityErrorCode.invitePending),
        'An invitation is already waiting for this person.',
      );
      // No code: the server's message is shown as is.
      expect(
        CommunityMemberController.addMemberErrorText(Exception('Server busy')),
        'Server busy',
      );
    });
  });

  testWidgets('a search with no results says so instead of "No offers yet"', (
    tester,
  ) async {
    Future<void> pump(String query) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommunityTabEmptyState(
            type: AnnouncementType.offer,
            searchQuery: query,
          ),
        ),
      ),
    );

    await pump('zzz');
    expect(find.text('No offers match "zzz"'), findsOneWidget);
    expect(find.text('No offers yet'), findsNothing);

    await pump('');
    expect(find.text('No offers yet'), findsOneWidget);
  });

  test('route availability shows a label, not the API value', () {
    expect(
      RouteType.displayLabel('reservation_and_walk_in'),
      'Reservation + Walk-in',
    );
  });

  test('opening a community configures it without touching shared state '
      '(that ran during build and crashed with "setState() called during '
      'build")', () {
    final header = Get.put(MyCommunityController(_FakeService()));
    header.community.value = CommunityModel.fromJson({
      '_id': 'other',
      'name': 'Previous community',
    });
    var changes = 0;
    final sub = header.community.listen((_) => changes++);
    final loading = header.isLoading.listen((_) => changes++);

    final screen = CommunityScreenController()
      ..configure(communityId: 'c2', communityName: 'Z-Car Community');

    expect(screen.title, 'Z-Car Community');
    expect(header.community.value?.id, 'other');
    expect(changes, 0);
    sub.cancel();
    loading.cancel();
  });
}
