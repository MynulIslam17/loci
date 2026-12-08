import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/auth/domain/services/auth_service.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/community/domain/community_qr_code.dart';
import 'package:loci/features/qr_code/data/models/my_qr_code_model.dart';
import 'package:loci/features/qr_code/domain/services/qr_code_service.dart';
import 'package:loci/features/qr_code/presentation/controllers/my_qr_code_controller.dart';

class _UnusedAuthService implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedInAuth extends AuthController {
  _SignedInAuth() : super(_UnusedAuthService(), observeLifecycle: false) {
    accessTokenRx.value = 'token';
  }

  @override
  Future<void> loadUserData() async {}
}

/// Records person-to-person connect calls; must stay untouched by
/// community codes.
class _FakeQrService implements QrCodeService {
  final connectCalls = <String>[];

  @override
  Future<ConnectViaQrResult> connectViaQr(String qrCode) async {
    connectCalls.add(qrCode);
    return const ConnectViaQrResult(message: 'Connected');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('isCommunityJoinCode', () {
    test('matches the codes the API issues for communities', () {
      expect(isCommunityJoinCode('COMMUNITY-0A4EC9F7'), isTrue);
      expect(
        isCommunityJoinCode(
          'COMMUNITY-SUNRISE-f07ad34f-6a5d-462c-949c-97e1d9acb46a',
        ),
        isTrue,
      );
      expect(isCommunityJoinCode('  community-0a4ec9f7 \n'), isTrue);
    });

    test('ignores personal connect tokens and junk', () {
      // Shape of a personal code: base64({"entityType":"user",…}).signature
      expect(
        isCommunityJoinCode('eyJlbnRpdHlUeXBlIjoidXNlciJ9.c2lnbmF0dXJl'),
        isFalse,
      );
      expect(isCommunityJoinCode('COMMUNITY-'), isFalse);
      expect(isCommunityJoinCode(''), isFalse);
      expect(isCommunityJoinCode('https://example.com/COMMUNITY-1'), isFalse);
    });
  });

  group('join links', () {
    test('the QR holds a Loci join link built from the code', () {
      expect(
        communityJoinUrl(' COMMUNITY-0A4EC9F7 '),
        'https://lociapp.io/c/COMMUNITY-0A4EC9F7',
      );
    });

    test('a scanned join link gives back its code', () {
      for (final link in [
        'https://lociapp.io/c/COMMUNITY-0A4EC9F7',
        'https://lociapp.io/c/COMMUNITY-0A4EC9F7/',
        'https://www.lociapp.io/c/COMMUNITY-0A4EC9F7?src=poster',
        '  https://lociapp.io/c/COMMUNITY-0A4EC9F7 \n',
      ]) {
        expect(communityJoinCodeFrom(link), 'COMMUNITY-0A4EC9F7', reason: link);
        expect(isCommunityJoinCode(link), isTrue, reason: link);
      }
    });

    test('old posters with the plain code still work', () {
      expect(
        communityJoinCodeFrom(' COMMUNITY-0A4EC9F7 '),
        'COMMUNITY-0A4EC9F7',
      );
    });

    test('other sites and other Loci paths are not join links', () {
      for (final link in [
        'https://example.com/c/COMMUNITY-0A4EC9F7',
        'https://lociapp.io/x/COMMUNITY-0A4EC9F7',
        'https://lociapp.io/c/not-a-code',
        'https://lociapp.io/c/',
        'ftp://lociapp.io/c/COMMUNITY-0A4EC9F7',
      ]) {
        expect(communityJoinCodeFrom(link), isNull, reason: link);
      }
    });
  });

  group('scanning in Connect', () {
    late _FakeQrService qr;
    late List<String> joined;

    Future<MyQrCodeController> pumpController(
      WidgetTester tester, {
      Future<String> Function(String)? join,
    }) async {
      Get.testMode = true;
      Get.put<AuthController>(_SignedInAuth());
      qr = _FakeQrService();
      joined = [];
      final controller = Get.put(
        MyQrCodeController(
          qr,
          joinCommunity:
              join ??
              (code) async {
                joined.add(code);
                return 'Successfully joined community';
              },
        ),
      );
      await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
      return controller;
    }

    tearDown(Get.reset);

    testWidgets('a community code joins via /communities/join, not connect', (
      tester,
    ) async {
      final controller = await pumpController(tester);

      final result = await controller.connectViaQr(' COMMUNITY-0A4EC9F7 ');
      await tester.pump();
      await tester.pump(const Duration(seconds: 4)); // snackbar timers

      expect(joined, ['COMMUNITY-0A4EC9F7']);
      expect(qr.connectCalls, isEmpty);
      expect(result?.message, 'Successfully joined community');
      expect(result?.isAlreadyConnected, isFalse);
    });

    testWidgets('a scanned join link joins with the code inside it', (
      tester,
    ) async {
      final controller = await pumpController(tester);

      await controller.connectViaQr('https://lociapp.io/c/COMMUNITY-0A4EC9F7');
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));

      expect(joined, ['COMMUNITY-0A4EC9F7']);
      expect(qr.connectCalls, isEmpty);
    });

    testWidgets('a personal code still connects people', (tester) async {
      final controller = await pumpController(tester);

      await controller.connectViaQr('eyJlbnRpdHlUeXBlIjoidXNlciJ9.sig');
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));

      expect(qr.connectCalls, ['eyJlbnRpdHlUeXBlIjoidXNlciJ9.sig']);
      expect(joined, isEmpty);
    });

    testWidgets('joining a community you are already in is not an error', (
      tester,
    ) async {
      final controller = await pumpController(
        tester,
        join: (_) async =>
            throw Exception('You are already a member of this community'),
      );

      final result = await controller.connectViaQr('COMMUNITY-0A4EC9F7');
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));

      expect(result?.isAlreadyConnected, isTrue);
      expect(qr.connectCalls, isEmpty);
    });

    testWidgets(
      'a successful join closes the scanner even while a snackbar is showing',
      (tester) async {
        final controller = await pumpController(tester);
        Get.to(() => const Scaffold(body: Text('scanner')));
        await tester.pumpAndSettle();
        expect(find.text('scanner'), findsOneWidget);

        Get.snackbar('Earlier', 'still showing');
        await tester.pump(const Duration(milliseconds: 500));
        expect(Get.isSnackbarOpen, isTrue);

        await controller.connectViaQr('COMMUNITY-0A4EC9F7');
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();

        // Before the fix, Get.back() only closed the snackbar and the scanner
        // stayed open with its camera stopped (a black square).
        expect(find.text('scanner'), findsNothing);
        expect(joined, ['COMMUNITY-0A4EC9F7']);
      },
    );

    testWidgets('a failed join returns null so the camera restarts', (
      tester,
    ) async {
      final controller = await pumpController(
        tester,
        join: (_) async => throw Exception('Invalid community QR code'),
      );

      final result = await controller.connectViaQr('COMMUNITY-BAD');
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));

      expect(result, isNull);
      expect(controller.isConnecting, isFalse);
    });
  });
}
