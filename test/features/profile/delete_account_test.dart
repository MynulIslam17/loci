import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/network/network_response.dart';
import 'package:loci/features/auth/domain/services/auth_service.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/profile/data/repositories/profile_repository.dart';
import 'package:loci/features/profile/domain/services/profile_service.dart';
import 'package:loci/features/profile/presentation/controllers/delete_account_controller.dart';

class _Network extends NetworkCaller {
  _Network() : super(onUnAuthorize: () {}, accessToken: () => 'token');

  final List<(String, Map<String, dynamic>?)> posts = [];
  final Map<String, NetworkResponse> answers = {};

  @override
  Future<NetworkResponse> postRequest({
    required String url,
    Map<String, dynamic>? body,
    bool isFromLogin = false,
    String? overrideToken,
    bool isRetry = false,
  }) async {
    posts.add((url, body));
    for (final e in answers.entries) {
      if (url.endsWith(e.key)) return e.value;
    }
    return NetworkResponse(isSuccess: false, statusCode: 404);
  }
}

class _NoAuthService implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends AuthController {
  _Auth() : super(_NoAuthService(), observeLifecycle: false);
  int logouts = 0;

  @override
  Future<void> logout({bool showLoader = true}) async => logouts++;
}

NetworkResponse _ok(Map<String, dynamic> data) => NetworkResponse(
  isSuccess: true,
  statusCode: 200,
  body: {'success': true, 'data': data},
);

void main() {
  late _Network net;
  late _Auth auth;
  late DeleteAccountController controller;

  setUp(() {
    Get.testMode = true;
    net = _Network();
    auth = _Auth();
    controller = DeleteAccountController(
      ProfileService(ProfileRepository(net)),
      auth,
    );
  });

  testWidgets('sends the code with the reason, and shows where it went', (
    tester,
  ) async {
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    net.answers['/users/me/delete'] = _ok({
      'email': 'maria@test.local',
      'gracePeriodDays': 30,
      'storeSubscription': null,
    });
    controller.reason.value = DeletionReason.notUsing;

    await controller.sendCode(feedback: '  too many emails ');

    final (url, body) = net.posts.single;
    expect(url, endsWith('/users/me/delete'));
    expect(body, {'reason': 'not_using', 'feedback': 'too many emails'});
    expect(controller.codeSent, isTrue);
    expect(controller.request.value!.email, 'maria@test.local');
    expect(controller.request.value!.storeProvider, isNull);
  });

  testWidgets('no reason picked: the body is empty, which the backend allows', (
    tester,
  ) async {
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    net.answers['/users/me/delete'] = _ok({'email': 'a@b.c'});
    await controller.sendCode();
    expect(net.posts.single.$2, isEmpty);
  });

  testWidgets('flags an App Store subscription that keeps renewing', (
    tester,
  ) async {
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    net.answers['/users/me/delete'] = _ok({
      'email': 'a@b.c',
      'storeSubscription': {'provider': 'apple'},
    });
    await controller.sendCode();
    expect(controller.request.value!.storeProvider, 'apple');
  });

  testWidgets('the right code schedules deletion and signs out', (
    tester,
  ) async {
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    net.answers['/users/me/delete'] = _ok({'email': 'a@b.c'});
    net.answers['/users/me/delete/confirm'] = _ok({
      'deletionDate': '2027-01-05T10:00:00.000Z',
    });
    await controller.sendCode();
    await controller.confirm(' 123456 ');

    expect(net.posts.last.$1, endsWith('/users/me/delete/confirm'));
    expect(net.posts.last.$2, {'code': '123456'});
    expect(auth.logouts, 1);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a wrong code keeps the user on the code step, signed in', (
    tester,
  ) async {
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    net.answers['/users/me/delete'] = _ok({'email': 'a@b.c'});
    net.answers['/users/me/delete/confirm'] = NetworkResponse(
      isSuccess: false,
      statusCode: 400,
      errorMessage: 'Invalid deletion code. Please try again.',
    );
    await controller.sendCode();
    await controller.confirm('000000');

    expect(auth.logouts, 0);
    expect(controller.codeSent, isTrue);
    expect(controller.isLoading, isFalse);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
