import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/services/socket/chat_socket_service.dart';
import 'package:loci/core/storage/hive_storage_service.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/auth/domain/services/auth_service.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/data/models/chat_user_model.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';
import 'package:loci/features/chat/presentation/controllers/chat_controller.dart';

/// The "I don't have permission on my phone, but the simulator works" bug.
///
/// A message queued on the phone for someone you can no longer message
/// (they blocked you / the connection was removed) was re-sent on every
/// reconnect, refused every time, and the refusal popped up as
/// "You can't send messages to this user." in whatever chat was open — and it
/// held the outbox for 15 s each time, delaying the messages you were sending.
/// A fresh simulator has no such queue, so it never showed there.

const _blocked = "You can't send messages to this user.";

ChatMessageModel _queued(String id, String conversationId) => ChatMessageModel(
  id: id,
  conversationId: conversationId,
  sender: ChatUserModel(id: 'me', name: 'me'),
  content: 'hello?',
  status: 'sending',
  createdAt: DateTime.utc(2026, 12, 17, 10).toIso8601String(),
);

/// In-memory stand-in for the Hive outbox and thread cache.
class _Storage extends Fake implements HiveStorageService {
  final Map<String, List<ChatMessageModel>> outbox = {};
  final Set<String> rejected = {};

  @override
  Map<String, List<ChatMessageModel>> getAllPendingMessages() => {
    for (final e in outbox.entries)
      if (e.value.isNotEmpty) e.key: List.of(e.value),
  };
  @override
  List<ChatMessageModel> getPendingMessages(String id) =>
      List.of(outbox[id] ?? const []);
  @override
  void addPendingMessage(String id, ChatMessageModel m) {
    final list = outbox.putIfAbsent(id, () => []);
    list.removeWhere((x) => x.id == m.id);
    list.add(m);
  }

  @override
  void removePendingByTempId(String tempId) {
    for (final l in outbox.values) {
      l.removeWhere((m) => m.id == tempId);
    }
    rejected.remove(tempId);
  }

  @override
  void removePendingMessage(String id, String tempId) =>
      outbox[id]?.removeWhere((m) => m.id == tempId);
  @override
  Set<String> getRejectedSendIds() => Set.of(rejected);
  @override
  void markSendRejected(String tempId) => rejected.add(tempId);
  @override
  void clearSendRejected(String tempId) => rejected.remove(tempId);
  @override
  List<ChatMessageModel> getCachedMessages(String id) => [];
  @override
  void saveMessages(String id, List<ChatMessageModel> m) {}
  @override
  void savePendingMessages(String id, List<ChatMessageModel> p) =>
      outbox[id] = List.of(p);
  @override
  void appendOrUpdateMessage(String id, ChatMessageModel m, {String? tempId}) {}
}

/// Broadcast streams deliver on a later microtask.
Future<void> _events() => Future<void>.delayed(Duration.zero);

class _Chat extends Fake implements ChatService {
  @override
  Future<ChatMessagesPage> getMessages(
    String conversationId, {
    int limit = 30,
    String? before,
  }) async => ChatMessagesPage(messages: const [], nextCursor: null);

  @override
  Future<void> markConversationRead(String conversationId) async {}
}

class _NoAuthService implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Storage storage;
  late ChatSocketService socket;
  late List<ChatSocketError> seen;

  setUp(() {
    Get.reset();
    Get.testMode = true;
    SnackbarService.resetDebounce();
    storage = _Storage();
    Get.put<HiveStorageService>(storage, permanent: true);
    socket = ChatSocketService();
    seen = [];
    socket.onError.listen(seen.add);
  });

  group('socket: which message was refused', () {
    test(
      'the server names it (tempId) → pinned on that send, even unknown',
      () async {
        socket.handleServerError({
          'message': _blocked,
          'tempId': 'temp_a',
          'conversationId': 'noah',
        });
        await _events();
        expect(seen.single.tempId, 'temp_a');
        expect(seen.single.conversationId, 'noah');
      },
    );

    test('older server, one send in flight → that send', () async {
      socket.trackPendingSend('temp_a', conversationId: 'noah');
      socket.handleServerError({'message': _blocked});
      await _events();
      expect(seen.single.tempId, 'temp_a');
      expect(seen.single.conversationId, 'noah');
      expect(
        socket.isAwaitingAck('temp_a'),
        isFalse,
        reason: 'the outbox stops waiting for an ack that will never come',
      );
    });

    test('older server, two in flight → no guess', () async {
      socket.trackPendingSend('temp_a', conversationId: 'noah');
      socket.trackPendingSend('temp_b', conversationId: 'megan');
      socket.handleServerError({'message': _blocked});
      await _events();
      expect(seen.single.isAboutASend, isFalse);
      expect(socket.isAwaitingAck('temp_a'), isTrue);
      expect(socket.isAwaitingAck('temp_b'), isTrue);
    });

    test('a rate limit is not a refusal: the message keeps its retry', () {
      storage.addPendingMessage('noah', _queued('temp_a', 'noah'));
      socket.trackPendingSend('temp_a', conversationId: 'noah');
      socket.handleServerError({
        'message': 'You are doing that too quickly. Please slow down.',
      });
      expect(storage.rejected, isEmpty);
      expect(storage.outbox['noah']!.single.status, 'sending');
    });

    for (final text in [
      _blocked,
      'You are not a member of this conversation',
      'Conversation not found',
    ]) {
      test('"$text" is permanent → failed, no more auto-retries', () {
        storage.addPendingMessage('noah', _queued('temp_a', 'noah'));
        socket.trackPendingSend('temp_a', conversationId: 'noah');

        socket.handleServerError({'message': text});

        expect(storage.rejected, {'temp_a'});
        // Still in the outbox → still on screen as failed with Retry.
        expect(storage.outbox['noah']!.single.status, 'failed');
      });
    }
  });

  group('chat screen only shows its own errors', () {
    late ChatController megan;

    Future<void> openMegan(WidgetTester tester) async {
      Get.put<AuthController>(
        AuthController(_NoAuthService(), observeLifecycle: false),
        permanent: true,
      );
      Get.put<ChatService>(_Chat(), permanent: true);
      Get.put<ChatSocketService>(socket, permanent: true);
      await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
      megan = Get.put(
        ChatController(
          Get.find<ChatService>(),
          conversationId: 'megan',
          recipientId: null,
          other: ChatUserModel(id: 'u-megan', name: 'Megan'),
        ),
      );
      await tester.pump();
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
    }

    testWidgets('a background retry for Noah does not pop up in Megan', (
      tester,
    ) async {
      await openMegan(tester);
      storage.addPendingMessage('noah', _queued('temp_old', 'noah'));
      socket.trackPendingSend('temp_old', conversationId: 'noah');

      socket.handleServerError({'message': _blocked});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(_blocked), findsNothing);
      expect(megan.messages, isEmpty);
      await settle(tester);
    });

    testWidgets('a refused send here turns failed at once and says why', (
      tester,
    ) async {
      await openMegan(tester);
      megan.sendMessage('hi Megan');
      final tempId = megan.messages.single.id;
      expect(megan.messages.single.status, 'sending');

      socket.handleServerError({
        'message': _blocked,
        'tempId': tempId,
        'conversationId': 'megan',
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(megan.messages.single.status, 'failed');
      expect(find.text(_blocked), findsOneWidget);
      await settle(tester);
      expect(
        megan.messages.single.status,
        'failed',
        reason: 'the background refresh keeps the failed bubble',
      );
    });

    testWidgets('Retry clears the refusal so the outbox sends it again', (
      tester,
    ) async {
      await openMegan(tester);
      megan.sendMessage('hi again');
      final tempId = megan.messages.single.id;
      socket.handleServerError({
        'message': _blocked,
        'tempId': tempId,
        'conversationId': 'megan',
      });
      await tester.pump();
      expect(storage.rejected, {tempId});

      megan.retryMessage(megan.messages.single);

      expect(storage.rejected, isEmpty);
      expect(megan.messages.single.status, 'sending');
      await settle(tester);
    });

    testWidgets('an error with nothing of mine in flight is ignored here', (
      tester,
    ) async {
      await openMegan(tester);
      socket.handleServerError({'message': 'Failed to join conversation'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Failed to join conversation'), findsNothing);
      await settle(tester);
    });
  });
}
