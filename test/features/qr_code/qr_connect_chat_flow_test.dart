import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/enums/network_type.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/auth/domain/services/auth_service.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/chat/data/models/conversation_model.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';
import 'package:loci/features/chat/presentation/controllers/new_chat_controller.dart';
import 'package:loci/features/network/data/models/dashboard_response.dart';
import 'package:loci/features/network/domain/services/network_service.dart';
import 'package:loci/features/qr_code/data/models/my_qr_code_model.dart';
import 'package:loci/features/qr_code/domain/services/qr_code_service.dart';
import 'package:loci/features/qr_code/presentation/controllers/my_qr_code_controller.dart';
import 'package:loci/routes/app_routes.dart';

/// QR connect → chat, at the app layer:
///   Megan shows/downloads her QR → Emma scans it → "Connected" with a
///   Message button → the chat opens with Megan → Megan's "New chat" picker
///   shows Emma straight away, so either side can write first.

const _meganId = '6b1123e36a0ca5f1ad6665b8';
const _emmaId = '6b1123e36a0ca5f1ad6665b4';

/// Response bodies exactly as the API sends them (captured from the local
/// backend while testing on the simulator).
Map<String, dynamic> _scanBody({bool already = false}) => {
  'success': true,
  'message': already ? 'Already connected' : 'Connected successfully',
  'data': {
    'alreadyConnected': already,
    'user': {
      'id': _meganId,
      'name': 'Megan Brown',
      'avatar': 'https://randomuser.me/api/portraits/women/41.jpg',
    },
  },
};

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

class _FakeQr implements QrCodeService {
  _FakeQr(this.respond);

  final Future<ConnectViaQrResult> Function(String code) respond;
  final scanned = <String>[];

  @override
  Future<ConnectViaQrResult> connectViaQr(String qrCode) {
    scanned.add(qrCode);
    return respond(qrCode);
  }

  @override
  Future<MyQrModel> getMyQrCode() async =>
      MyQrModel.fromJson({'qrCode': 'eyJ.sig'});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Lets every snackbar run out (they live up to 5 s) so the next test
/// starts without one open — GetX would otherwise skip showing its own.
Future<void> _settleSnackbars(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pumpAndSettle();
}

ConversationModel _conversation(String id) =>
    ConversationModel.fromJson({'id': id, 'type': 'direct', 'unreadCount': 0});

void main() {
  group('scan response', () {
    test('carries the person the scan connected with', () {
      final r = ConnectViaQrResult.fromJson(_scanBody());
      expect(r.isAlreadyConnected, isFalse);
      expect(r.userId, _meganId);
      expect(r.userName, 'Megan Brown');
      expect(r.userAvatar, startsWith('https://'));
    });

    test('already connected is recognised from the flag', () {
      final r = ConnectViaQrResult.fromJson(_scanBody(already: true));
      expect(r.isAlreadyConnected, isTrue);
      expect(r.userId, _meganId);
    });

    test('a response without a user still parses, with no one to message', () {
      final r = ConnectViaQrResult.fromJson({'message': 'Connected'});
      expect(r.userId, isEmpty);
      expect(r.userAvatar, isNull);
    });
  });

  group('after a scan', () {
    late List<String> createdWith;
    late Map<dynamic, dynamic>? openedChat;

    Future<MyQrCodeController> pump(
      WidgetTester tester,
      Future<ConnectViaQrResult> Function(String) respond,
    ) async {
      Get.testMode = true;
      SnackbarService.resetDebounce();
      Get.put<AuthController>(_SignedInAuth());
      createdWith = [];
      openedChat = null;
      final controller = Get.put(
        MyQrCodeController(
          _FakeQr(respond),
          createConversation: (userId) async {
            createdWith.add(userId);
            return _conversation('conv-1');
          },
        ),
      );
      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(body: Text('home')),
          getPages: [
            GetPage(
              name: AppRoutes.message,
              page: () {
                openedChat = Get.arguments as Map?;
                return const Scaffold(body: Text('chat screen'));
              },
            ),
          ],
        ),
      );
      return controller;
    }

    tearDown(Get.reset);

    testWidgets('connected → banner with Message → opens the chat with them', (
      tester,
    ) async {
      final c = await pump(
        tester,
        (_) async => ConnectViaQrResult.fromJson(_scanBody()),
      );
      Get.to(() => const Scaffold(body: Text('scanner')));
      await tester.pumpAndSettle();

      final result = await c.connectViaQr('eyJ.sig');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(result?.userId, _meganId);
      expect(find.text('scanner'), findsNothing, reason: 'scanner closes');
      expect(
        find.text('You and Megan Brown are now connected'),
        findsOneWidget,
      );

      await tester.tap(find.text('Message'));
      await tester.pumpAndSettle();

      expect(createdWith, [_meganId]);
      expect(find.text('chat screen'), findsOneWidget);
      expect(openedChat?['conversationId'], 'conv-1');
      expect(openedChat?['otherId'], _meganId);
      expect(openedChat?['otherName'], 'Megan Brown');
      await _settleSnackbars(tester);
    });

    testWidgets('already connected still offers Message', (tester) async {
      final c = await pump(
        tester,
        (_) async => ConnectViaQrResult.fromJson(_scanBody(already: true)),
      );

      await c.connectViaQr('eyJ.sig');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('You and Megan Brown are already connected'),
        findsOneWidget,
      );
      await tester.tap(find.text('Message'));
      await tester.pumpAndSettle();
      expect(createdWith, [_meganId]);
      expect(find.text('chat screen'), findsOneWidget);
      await _settleSnackbars(tester);
    });

    testWidgets('a refused scan shows the server reason and opens nothing', (
      tester,
    ) async {
      final c = await pump(
        tester,
        (_) async => throw Exception("You can't connect with this user."),
      );

      final result = await c.connectViaQr('eyJ.sig');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(result, isNull);
      expect(find.textContaining("can't connect"), findsOneWidget);
      expect(find.text('Message'), findsNothing);
      expect(createdWith, isEmpty);
      await _settleSnackbars(tester);
    });

    testWidgets(
      'if opening the chat fails, the error is shown, no navigation',
      (tester) async {
        await pump(
          tester,
          (_) async => ConnectViaQrResult.fromJson(_scanBody()),
        );
        final broken = MyQrCodeController(
          _FakeQr((_) async => ConnectViaQrResult.fromJson(_scanBody())),
          createConversation: (_) async =>
              throw Exception("You can't send messages to this user."),
        );
        SnackbarService.resetDebounce();
        await broken.openChatWith(ConnectViaQrResult.fromJson(_scanBody()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('chat screen'), findsNothing);
        expect(find.textContaining("can't send messages"), findsOneWidget);
        await _settleSnackbars(tester);
      },
    );
  });

  group('the QR owner can write first', () {
    test(
      'New chat revalidates on every open, so a fresh scan shows up',
      () async {
        final network = _FakeNetwork();
        final picker = NewChatController(network, _NoChat());

        network.people = [_person('c1', 'Alex Thompson')];
        await picker.ensureLoaded(); // first open: full load
        expect(picker.connections.map((c) => c.name), ['Alex Thompson']);

        // Emma scans Megan's code on her own phone. Megan's device is not told;
        // she just opens "New chat" again, well inside the old 2-minute cache.
        network.people = [
          _person('c2', 'Emma Johnson', userId: _emmaId),
          _person('c1', 'Alex Thompson'),
        ];
        await picker.ensureLoaded();

        expect(network.calls, 2);
        expect(picker.connections.first.name, 'Emma Johnson');
      },
    );

    test(
      'starting the chat uses the person id, not the connection id',
      () async {
        final chat = _RecordingChat();
        final picker = NewChatController(_FakeNetwork(), chat);

        await picker.startChat(
          _person('connection-row-id', 'Emma Johnson', userId: _emmaId).asModel,
        );

        expect(chat.createdWith, [_emmaId]);
      },
    );
  });
}

class _Person {
  _Person(this.json);
  final Map<String, dynamic> json;
  dynamic get asModel =>
      DashboardResponse.fromJson(_dashboard([json])).data.activity.data.first;
}

_Person _person(String id, String name, {String userId = 'u-x'}) => _Person({
  'id': id,
  'userId': userId,
  'name': name,
  'email': '',
  'phone': '',
  'avatar': '',
  'organization': '',
  'connectedAt': '2026-12-17T10:28:42.912Z',
});

/// `GET /users/me/dashboard?type=connections` body.
Map<String, dynamic> _dashboard(List<Map<String, dynamic>> rows) =>
    <String, dynamic>{
      'data': <String, dynamic>{
        'counts': <String, dynamic>{},
        'activity': <String, dynamic>{'type': 'connections', 'data': rows},
      },
    };

class _FakeNetwork implements NetworkService {
  List<_Person> people = [];
  int calls = 0;

  @override
  Future<DashboardResponse> getDashboard(NetworkType type) async {
    calls++;
    return DashboardResponse.fromJson(
      _dashboard(people.map((p) => p.json).toList()),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoChat implements ChatService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingChat implements ChatService {
  final createdWith = <String>[];

  @override
  Future<ConversationModel> createConversation(String participantId) async {
    createdWith.add(participantId);
    return _conversation('conv-9');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
