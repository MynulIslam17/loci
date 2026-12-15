import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/services/socket/chat_socket_service.dart';
import 'package:loci/core/storage/hive_storage_service.dart';
import 'package:loci/features/auth/domain/services/auth_service.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/data/models/chat_user_model.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';
import 'package:loci/features/chat/presentation/pages/message_screen.dart';

final _sam = ChatUserModel(id: 'u2', name: 'Sam Lee');
final _me = ChatUserModel(id: 'me', name: 'me');

ChatMessageModel _msg(String id, ChatUserModel from, String text, int minute) =>
    ChatMessageModel(
      id: id,
      conversationId: 'c1',
      sender: from,
      content: text,
      status: 'read',
      createdAt: DateTime(2026, 12, 6, 10, minute).toUtc().toIso8601String(),
    );

final _thread = [
  _msg('m1', _sam, 'how are you', 0),
  _msg('m2', _me, 'great, thanks', 1),
  _msg('m3', _sam, 'see you soon', 2),
];

class _Chat extends Fake implements ChatService {
  @override
  Future<ChatMessagesPage> getMessages(
    String conversationId, {
    int limit = 30,
    String? before,
  }) async => ChatMessagesPage(messages: _thread, nextCursor: null);
}

class _Storage extends Fake implements HiveStorageService {
  final List<ChatMessageModel> outbox = [];

  @override
  List<ChatMessageModel> getCachedMessages(String conversationId) => _thread;
  @override
  List<ChatMessageModel> getPendingMessages(String conversationId) => [];
  @override
  Map<String, List<ChatMessageModel>> getAllPendingMessages() => {};
  @override
  void saveMessages(String conversationId, List<ChatMessageModel> m) {}
  @override
  void addPendingMessage(String conversationId, ChatMessageModel m) =>
      outbox.add(m);
  @override
  void savePendingMessages(String id, List<ChatMessageModel> p) {}
  @override
  void removePendingByTempId(String tempId) {}
}

class _NoAuthService implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Storage storage;

  setUp(() {
    Get.reset();
    Get.testMode = true;
    storage = _Storage();
    Get.put<AuthController>(
      AuthController(_NoAuthService(), observeLifecycle: false),
      permanent: true,
    );
    Get.put<HiveStorageService>(storage, permanent: true);
    Get.put<ChatService>(_Chat(), permanent: true);
    Get.put<ChatSocketService>(ChatSocketService(), permanent: true);
  });

  Future<void> openThread(WidgetTester tester, {double keyboard = 0}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    Get.to(
      () => const MessageScreen(),
      arguments: {
        'conversationId': 'c1',
        'otherId': 'u2',
        'otherName': 'Sam Lee',
      },
    );
    await tester.pumpAndSettle();
  }

  testWidgets('with the keyboard up, the composer and newest message stay '
      'above it', (tester) async {
    const keyboard = 336.0;
    await openThread(tester, keyboard: keyboard);

    final field = tester.getRect(find.byType(TextField));
    expect(field.bottom, lessThanOrEqualTo(844 - keyboard));

    final newest = tester.getRect(find.textContaining('see you soon'));
    expect(newest.bottom, lessThanOrEqualTo(field.top));
    expect(newest.top, greaterThan(0));
  });

  testWidgets('swipe a message to reply; the reply carries the quote', (
    tester,
  ) async {
    await openThread(tester);

    await tester.drag(find.textContaining('how are you'), const Offset(90, 0));
    await tester.pumpAndSettle();
    expect(find.text('Replying to Sam Lee'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'all good');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send message'));
    await tester.pumpAndSettle();

    expect(find.text('Replying to Sam Lee'), findsNothing);
    final sent = storage.outbox.single;
    expect(sent.content, 'all good');
    expect(sent.replyTo?.id, 'm1');
    // The new bubble quotes the original above its text.
    expect(find.textContaining('how are you'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 5));
  });
}
