import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/network/network_response.dart';
import 'package:loci/features/community/data/repositories/community_repository.dart';
import 'package:loci/features/explore_activity/data/repositories/explore_activity_repository.dart';
import 'package:loci/features/explore_activity/domain/services/explore_activity_service.dart';
import 'package:loci/features/explore_activity/presentation/controllers/create_activity_controller.dart';

class ReplyNetwork extends NetworkCaller {
  ReplyNetwork(this.reply) : super(onUnAuthorize: () {}, accessToken: () => '');
  final NetworkResponse reply;

  @override
  Future<NetworkResponse> postRequest({
    required String url,
    Map<String, dynamic>? body,
    bool isFromLogin = false,
    String? overrideToken,
    bool isRetry = false,
  }) async => reply;
}

void main() {
  const String standard = 'An active subscription is required for this action.';

  NetworkResponse rejected(String? code, String serverText) => NetworkResponse(
    isSuccess: false,
    statusCode: 403,
    body: <String, dynamic>{
      'success': false,
      'message': serverText,
      'code': ?code,
    },
    errorMessage: code == null ? serverText : standard,
  );

  group('add community member', () {
    Future<String> failureText(NetworkResponse reply) async {
      try {
        await CommunityRepository(
          ReplyNetwork(reply),
        ).addCommunityMember(communityId: 'c1', email: 'a@b.co');
      } catch (e) {
        return e.toString().replaceFirst('Exception: ', '');
      }
      fail('expected a failure');
    }

    test('a plan rejection uses the app message, so only the sheet shows', () async {
      // Server text that the snackbar fallback would NOT recognise.
      expect(
        await failureText(rejected('SUBSCRIPTION_REQUIRED', 'Forbidden for this business')),
        standard,
      );
    });

    test('other errors keep the server message', () async {
      expect(
        await failureText(rejected(null, 'User is already a member')),
        'User is already a member',
      );
    });
  });

  testWidgets('create activity: a failed validation never re-shows the previous server error', (
    WidgetTester tester,
  ) async {
    final CreateActivityController controller = CreateActivityController(
      ExploreActivityService(ExploreActivityRepository(ReplyNetwork(rejected(null, 'x')))),
    );
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: controller.formKey,
            child: Builder(
              builder: (BuildContext c) {
                context = c;
                // A required field left empty → 'FORM_INVALID'.
                return TextFormField(validator: (_) => 'Required');
              },
            ),
          ),
        ),
      ),
    );
    controller.message.value = standard; // left over from a rejected publish
    expect(await controller.publish(context), isFalse); // empty form
    expect(controller.message.value, isNot(standard));
  });
}
