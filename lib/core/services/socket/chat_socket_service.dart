import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:logger/logger.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../../constants/app_url.dart';
import 'package:loci/core/services/connectivity/connectivity_service.dart';
import 'package:loci/core/storage/hive_storage_service.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';

/// Socket.io event names — must mirror the backend `ChatEvent` enum
/// (`src/sockets/chat.events.ts`).
abstract class ChatSocketEvent {
  static const userOnline = 'chat:user_online';
  static const userOffline = 'chat:user_offline';

  static const joinConversation = 'chat:join_conversation';
  static const leaveConversation = 'chat:leave_conversation';

  static const sendMessage = 'chat:send_message';
  static const messageReceived = 'chat:message_received';
  static const messageSentAck = 'chat:message_sent_ack';

  static const editMessage = 'chat:edit_message';
  static const messageEdited = 'chat:message_edited';
  static const deleteMessage = 'chat:delete_message';
  static const messageDeleted = 'chat:message_deleted';

  static const reactMessage = 'chat:react_message';
  static const unreactMessage = 'chat:unreact_message';
  static const messageReactionUpdated = 'chat:message_reaction_updated';

  static const markRead = 'chat:mark_read';
  static const messagesRead = 'chat:messages_read';
  static const messageDelivered = 'chat:message_delivered';

  static const typingStart = 'chat:typing_start';
  static const typingStop = 'chat:typing_stop';
  static const typing = 'chat:typing';

  static const error = 'chat:error';
}

/// Manages the single realtime Socket.io connection for chat.
///
/// Connects with the user's JWT (same token as REST) and re-broadcasts the
/// server's events through typed broadcast streams that controllers subscribe
/// to. One socket is shared app-wide (registered permanent in bindings).
class ChatSocketService extends GetxService with WidgetsBindingObserver {
  /// Chat socket logs print in brown; errors stay red so failures pop out.
  static const AnsiColor _brown = AnsiColor.fg(130);
  static const AnsiColor _red = AnsiColor.fg(196);

  final Logger _logger = Logger(
    printer: PrettyPrinter(
      levelColors: {
        Level.trace: _brown,
        Level.debug: _brown,
        Level.info: _brown,
        Level.warning: _brown,
        Level.error: _red,
        Level.fatal: _red,
      },
    ),
  );

  io.Socket? _socket;

  bool get isConnected => _socket?.connected ?? false;

  /// True while the Hive outbox is being sent in order.
  bool get isFlushing => _flushInProgress;

  // ── Broadcast streams controllers listen to ────────────────────────────────
  final _messageCtrl = StreamController<ChatMessageModel>.broadcast();
  final _ackCtrl = StreamController<MessageAck>.broadcast();
  final _editedCtrl = StreamController<ChatMessageModel>.broadcast();
  final _deletedCtrl = StreamController<MessageDeleted>.broadcast();
  final _readCtrl = StreamController<MessagesRead>.broadcast();
  final _deliveredCtrl = StreamController<MessageDelivered>.broadcast();
  final _reactionCtrl = StreamController<ReactionUpdate>.broadcast();
  final _typingCtrl = StreamController<TypingEvent>.broadcast();
  final _presenceCtrl = StreamController<PresenceEvent>.broadcast();
  final _errorCtrl = StreamController<ChatSocketError>.broadcast();
  final _connectionCtrl = StreamController<bool>.broadcast();

  Stream<ChatMessageModel> get onMessage => _messageCtrl.stream;

  /// true on every (re)connect, false on disconnect. Room membership does not
  /// survive a reconnect, so open threads must re-join and refetch their tail.
  Stream<bool> get onConnectionChanged => _connectionCtrl.stream;
  Stream<MessageAck> get onAck => _ackCtrl.stream;
  Stream<ChatMessageModel> get onEdited => _editedCtrl.stream;
  Stream<MessageDeleted> get onDeleted => _deletedCtrl.stream;
  Stream<MessagesRead> get onRead => _readCtrl.stream;
  Stream<MessageDelivered> get onDelivered => _deliveredCtrl.stream;
  Stream<ReactionUpdate> get onReaction => _reactionCtrl.stream;
  Stream<TypingEvent> get onTyping => _typingCtrl.stream;
  Stream<PresenceEvent> get onPresence => _presenceCtrl.stream;
  Stream<ChatSocketError> get onError => _errorCtrl.stream;

  /// Sends waiting for their ack: tempId → where it was going. Lets a
  /// `chat:error` be pinned on the message it is about.
  final Map<String, ({String? conversationId, String? recipientId})>
  _pendingSends = {};

  /// Token the current socket was built with — rebuild only when it changes,
  /// so repeated connect() calls don't spawn parallel managers (which keep
  /// retrying after dispose and double every log/event).
  String? _socketToken;

  StreamSubscription<void>? _connectivitySub;
  Worker? _authTokenWorker;

  /// Android-only: pending disconnect scheduled when the app is backgrounded.
  Timer? _backgroundDisconnectTimer;

  /// Long enough to survive quick exits (share sheet, image picker, a brief
  /// app switch) without dropping the connection; short enough that the
  /// backend marks the user offline — and starts sending FCM pushes — soon
  /// after a real backgrounding.
  static const Duration _backgroundDisconnectGrace = Duration(seconds: 10);

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    if (Get.isRegistered<AuthController>()) {
      _authTokenWorker = ever<String?>(
        Get.find<AuthController>().accessTokenRx,
        (newToken) {
          if (newToken != null &&
              newToken.isNotEmpty &&
              newToken != _socketToken) {
            connect(force: true);
          }
        },
      );
    }
    if (Get.isRegistered<ConnectivityService>()) {
      _connectivitySub = Get.find<ConnectivityService>().onReconnect.listen((
        _,
      ) {
        // Network came back OR interface switched (Wi-Fi <-> Mobile Data).
        // Force-reconnect to discard any half-open/zombie socket on the old interface.
        connect(force: true);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _backgroundDisconnectTimer?.cancel();
      _backgroundDisconnectTimer = null;
      if (!isConnected) {
        connect(force: true);
      } else {
        unawaited(flushGlobalOutbox());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // Android keeps the process — and this socket — alive long after the
      // app leaves the screen, and the backend suppresses FCM pushes while a
      // recipient's socket is connected. Holding the connection open in the
      // background therefore means chat messages are neither pushed nor
      // displayed. Releasing it hands delivery to FCM, which is exactly what
      // already happens on iOS when the OS suspends the app and the socket
      // dies with it — so iOS needs (and gets) no change here.
      if (!Platform.isAndroid) return;
      _backgroundDisconnectTimer?.cancel();
      _backgroundDisconnectTimer = Timer(_backgroundDisconnectGrace, () {
        _backgroundDisconnectTimer = null;
        debugPrint(
          '[FCM] socket released after ${_backgroundDisconnectGrace.inSeconds}s '
          'in background — server should now deliver via push.',
        );
        disconnect();
      });
    }
  }

  // ── Connection lifecycle ────────────────────────────────────────────────────
  void connect({bool force = false}) {
    // A backgrounded Android app must stay off the socket: the connectivity
    // listener fires on network changes in the background too, and silently
    // reviving the connection here would flip the backend back to "online"
    // and suppress the FCM pushes the user relies on while away. Resume
    // reconnects explicitly via didChangeAppLifecycleState.
    if (Platform.isAndroid && _isBackgrounded) {
      _logger.d('ChatSocket: app backgrounded — leaving delivery to FCM.');
      return;
    }

    final token = Get.find<AuthController>().accessToken ?? '';
    if (token.isEmpty) {
      _logger.w('ChatSocket: no token, skipping connect.');
      return;
    }

    if (!force && _socket != null && _socketToken == token) {
      if (_socket!.connected) {
        _logger.d('ChatSocket: connect() called but already connected.');
        unawaited(flushGlobalOutbox());
      } else {
        // Manager is already retrying with this token; don't stack another.
        _logger.d('ChatSocket: connect already in progress, ignoring.');
      }
      return;
    }

    _logger.d(
      'ChatSocket: (re)connecting (force: $force) to ${AppUrl.socketUrl} …',
    );
    _disposeSocket();

    _socket = io.io(
      AppUrl.socketUrl,
      io.OptionBuilder()
          // WebSocket only: socket_io_client's polling transport needs
          // browser XHR and does not work on native Flutter — listing it
          // first made every connect attempt hang until timeout.
          .setTransports(['websocket'])
          .disableAutoConnect()
          // New Manager per session — never reuse a cached (possibly
          // disposed) engine or a stale auth token.
          .disableMultiplex()
          // Read the token at every handshake, reconnects included. A fixed
          // map let a reconnect after an in-session account switch sign the
          // socket in as the previous user, so every send, reaction and
          // delete was refused as "not a member" until the app restarted.
          .setAuthFn((send) => send({'token': _currentToken()}))
          .enableReconnection()
          .build(),
    );
    _socketToken = token;

    _registerListeners();
    _socket!.connect();
  }

  /// `null` means no lifecycle event has arrived yet (early startup), which
  /// only happens in the foreground.
  bool get _isBackgrounded {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden;
  }

  void disconnect() {
    _logger.d('ChatSocket: disconnect() — disposing socket.');
    _disposeSocket();
    _socketToken = null;
  }

  /// Disposes the socket and closes its Manager, so no reconnect loop of the
  /// old session survives (dispose alone leaves a Manager that is mid-retry).
  void _disposeSocket() {
    final old = _socket;
    _socket = null;
    if (old == null) return;
    old.dispose();
    old.io.close();
  }

  String _currentToken() => Get.isRegistered<AuthController>()
      ? Get.find<AuthController>().accessToken ?? ''
      : '';

  /// Registers [handler] for [event], logging every payload that arrives.
  void _onEvent(String event, void Function(dynamic data) handler) {
    _socket!.on(event, (data) {
      _logger.d('ChatSocket ⇐ $event\n$data');
      handler(data);
    });
  }

  void _registerListeners() {
    final s = _socket!;
    s.onConnect((_) {
      debugPrint(
        '[FCM] socket connected — server suppresses pushes while online.',
      );
      _logger.i('ChatSocket ✔ connected (id: ${s.id})');
      _connectionCtrl.add(true);
      _emittedTempIds.clear();
      _globalFlushingTempIds.clear();
      _ackWaiters.clear();
      _pendingSends.clear();
      unawaited(flushGlobalOutbox());
    });
    s.onDisconnect((reason) {
      _logger.w('ChatSocket ✖ disconnected: $reason');
      // Allow a later reconnect flush to retry unacked rows. Acked ids stay
      // so a stale outbox row cannot be sent a second time.
      _emittedTempIds.clear();
      _globalFlushingTempIds.clear();
      for (final waiter in _ackWaiters.values) {
        if (!waiter.isCompleted) waiter.complete();
      }
      _ackWaiters.clear();
      _pendingSends.clear();
      _connectionCtrl.add(false);
    });
    s.onConnectError((e) => _logger.e('ChatSocket ✖ connect error: $e'));
    s.onError((e) => _logger.e('ChatSocket ✖ socket error: $e'));
    s.onReconnectAttempt(
      (attempt) => _logger.d('ChatSocket ↻ reconnect attempt $attempt'),
    );
    s.onReconnect((_) {
      _logger.i('ChatSocket ↻ reconnected');
      _emittedTempIds.clear();
      _globalFlushingTempIds.clear();
      _ackWaiters.clear();
      _pendingSends.clear();
      unawaited(flushGlobalOutbox());
    });

    _onEvent(ChatSocketEvent.messageReceived, (data) {
      final msg = _extractMessage(data);
      if (msg != null) _messageCtrl.add(msg);
    });

    _onEvent(ChatSocketEvent.messageSentAck, (data) {
      final map = _asMap(data);
      final msg = _extractMessage(data);
      if (msg != null) {
        _handleAck(map['tempId']?.toString(), msg);
      }
    });

    _onEvent(ChatSocketEvent.messageEdited, (data) {
      final msg = _extractMessage(data);
      if (msg != null) _editedCtrl.add(msg);
    });

    _onEvent(ChatSocketEvent.messageDeleted, (data) {
      final map = _asMap(data);
      _deletedCtrl.add(
        MessageDeleted(
          messageId: map['messageId']?.toString() ?? '',
          conversationId: map['conversationId']?.toString() ?? '',
          forEveryone: map['forEveryone'] == true,
        ),
      );
    });

    _onEvent(ChatSocketEvent.messagesRead, (data) {
      final map = _asMap(data);
      _readCtrl.add(
        MessagesRead(
          conversationId: map['conversationId']?.toString() ?? '',
          userId: map['userId']?.toString() ?? '',
        ),
      );
    });

    _onEvent(ChatSocketEvent.messageDelivered, (data) {
      final map = _asMap(data);
      _deliveredCtrl.add(
        MessageDelivered(
          conversationId: map['conversationId']?.toString() ?? '',
          userId: map['userId']?.toString() ?? '',
        ),
      );
    });

    _onEvent(ChatSocketEvent.messageReactionUpdated, (data) {
      final map = _asMap(data);
      final raw = map['reactions'];
      _reactionCtrl.add(
        ReactionUpdate(
          messageId: map['messageId']?.toString() ?? '',
          reactions: raw is List
              ? raw
                    .whereType<Map>()
                    .map(
                      (e) =>
                          ChatReaction.fromJson(Map<String, dynamic>.from(e)),
                    )
                    .toList()
              : const [],
        ),
      );
    });

    _onEvent(ChatSocketEvent.typing, (data) {
      final map = _asMap(data);
      _typingCtrl.add(
        TypingEvent(
          conversationId: map['conversationId']?.toString() ?? '',
          userId: map['userId']?.toString() ?? '',
          isTyping: map['isTyping'] == true,
        ),
      );
    });

    _onEvent(ChatSocketEvent.userOnline, (data) {
      final map = _asMap(data);
      _presenceCtrl.add(
        PresenceEvent(userId: map['userId']?.toString() ?? '', isOnline: true),
      );
    });
    _onEvent(ChatSocketEvent.userOffline, (data) {
      final map = _asMap(data);
      _presenceCtrl.add(
        PresenceEvent(
          userId: map['userId']?.toString() ?? '',
          isOnline: false,
          lastSeen: map['lastSeen']?.toString(),
        ),
      );
    });

    _onEvent(ChatSocketEvent.error, (data) => handleServerError(data));
  }

  // ── Emitters ─────────────────────────────────────────────────────────────────

  /// Emits [event] with [payload], logging it. Warns when the socket isn't
  /// connected so silently-dropped emits are visible in the log.
  void _emit(String event, dynamic payload) {
    if (_socket == null) {
      _logger.w('ChatSocket ⇏ $event dropped — socket not created.\n$payload');
      return;
    }
    if (!_socket!.connected) {
      _logger.w('ChatSocket ⇢ $event queued — not connected yet.\n$payload');
    } else {
      _logger.d('ChatSocket ⇒ $event\n$payload');
    }
    _socket!.emit(event, payload);
  }

  void joinConversation(String conversationId) =>
      _emit(ChatSocketEvent.joinConversation, conversationId);

  void leaveConversation(String conversationId) =>
      _emit(ChatSocketEvent.leaveConversation, conversationId);

  /// Send a text message. Pass [conversationId] for an existing chat, or
  /// [recipientId] to start a new one. [tempId] correlates the optimistic
  /// bubble with the server ack.
  ///
  /// Never emits while disconnected — Hive outbox is the queue. Emitting
  /// through socket.io's offline buffer AND flushing Hive caused duplicates.
  void sendMessage({
    String? conversationId,
    String? recipientId,
    required String content,
    String? replyTo,
    String? tempId,
  }) {
    if (!isConnected) {
      _logger.w(
        'ChatSocket ⇏ send_message skipped — not connected '
        '(Hive outbox owns the queue).',
      );
      return;
    }
    if (tempId != null && tempId.isNotEmpty) {
      if (_ackedTempIds.contains(tempId) || _emittedTempIds.contains(tempId)) {
        _logger.w('ChatSocket ⇏ send_message skipped — $tempId already sent.');
        return;
      }
      _emittedTempIds.add(tempId);
      _globalFlushingTempIds.add(tempId);
      _ackWaiters.putIfAbsent(tempId, Completer<void>.new);
      _pendingSends[tempId] = (
        conversationId: conversationId,
        recipientId: recipientId,
      );
    }
    _emit(ChatSocketEvent.sendMessage, {
      'conversationId': ?conversationId,
      'recipientId': ?recipientId,
      'content': content,
      'replyTo': ?replyTo,
      'tempId': ?tempId,
    });
  }

  void markRead(String conversationId) =>
      _emit(ChatSocketEvent.markRead, {'conversationId': conversationId});

  void startTyping(String conversationId) => _emit(
    ChatSocketEvent.typingStart,
    {'conversationId': conversationId, 'isTyping': true},
  );

  void stopTyping(String conversationId) => _emit(ChatSocketEvent.typingStop, {
    'conversationId': conversationId,
    'isTyping': false,
  });

  void editMessage(String messageId, String content) => _emit(
    ChatSocketEvent.editMessage,
    {'messageId': messageId, 'content': content},
  );

  void deleteMessage(String messageId, {required bool forEveryone}) => _emit(
    ChatSocketEvent.deleteMessage,
    {'messageId': messageId, 'forEveryone': forEveryone},
  );

  void react(String messageId, String emoji) => _emit(
    ChatSocketEvent.reactMessage,
    {'messageId': messageId, 'emoji': emoji},
  );

  void unreact(String messageId) =>
      _emit(ChatSocketEvent.unreactMessage, {'messageId': messageId});

  @visibleForTesting
  void emitAckForTest(MessageAck ack) {
    _handleAck(ack.tempId, ack.message);
  }

  // ── Global Outbox Flush ───────────────────────────────────────────────────
  final Set<String> _globalFlushingTempIds = {};
  final Set<String> _emittedTempIds = {};
  final Set<String> _ackedTempIds = {};
  final Map<String, Completer<void>> _ackWaiters = {};
  bool _flushInProgress = false;

  bool wasAcked(String? tempId) =>
      tempId != null && tempId.isNotEmpty && _ackedTempIds.contains(tempId);

  void _handleAck(String? tempId, ChatMessageModel message) {
    if (tempId != null && tempId.isNotEmpty) {
      _ackedTempIds.add(tempId);
    }
    _completeAckWait(tempId);
    _applyAckToStorage(tempId, message);
    _ackCtrl.add(MessageAck(tempId: tempId, message: message));
  }

  void _applyAckToStorage(String? tempId, ChatMessageModel message) {
    final storage = _storageOrNull();
    if (storage == null) return;
    if (tempId != null && tempId.isNotEmpty) {
      storage.removePendingByTempId(tempId);
    }
    if (message.conversationId.isNotEmpty) {
      storage.appendOrUpdateMessage(
        message.conversationId,
        message,
        tempId: tempId,
      );
    }
  }

  HiveStorageService? _storageOrNull() {
    if (Get.isRegistered<HiveStorageService>()) {
      return Get.find<HiveStorageService>();
    }
    return HiveStorageService.isInitialized
        ? HiveStorageService.instance
        : null;
  }

  void _completeAckWait(String? tempId) {
    if (tempId == null || tempId.isEmpty) return;
    _pendingSends.remove(tempId);
    _globalFlushingTempIds.remove(tempId);
    final waiter = _ackWaiters.remove(tempId);
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
  }

  /// Server texts that mean "this message will never be accepted" — retrying
  /// it can only fail again (and used to pop this error up in every chat).
  static const List<String> _sendRejections = [
    "can't send messages",
    'not a member of this conversation',
    'conversation not found',
    'cannot message yourself',
    'content is required',
    'conversationid or recipientid is required',
  ];

  static bool isSendRejection(String message) {
    final lower = message.toLowerCase();
    return _sendRejections.any(lower.contains);
  }

  /// `chat:error` handler (public for tests). The server says which send it
  /// rejected by echoing `tempId`; older servers don't, and then the error is
  /// pinned on the send only when exactly one is in flight and the text is a
  /// send rejection. A rejected send stops holding up the outbox at once and
  /// leaves it — it stays in the thread as a failed bubble with Retry.
  @visibleForTesting
  void handleServerError(dynamic data) {
    final map = _asMap(data);
    final message = map['message']?.toString() ?? 'Chat error';

    String? nonEmpty(Object? v) {
      final str = v?.toString();
      return (str == null || str.isEmpty) ? null : str;
    }

    var tempId = nonEmpty(map['tempId']);
    if (tempId == null &&
        _pendingSends.length == 1 &&
        isSendRejection(message)) {
      tempId = _pendingSends.keys.first;
    }
    final target = tempId == null ? null : _pendingSends[tempId];
    final conversationId =
        target?.conversationId ?? nonEmpty(map['conversationId']);
    final recipientId = target?.recipientId ?? nonEmpty(map['recipientId']);

    if (tempId != null && isSendRejection(message)) {
      _rejectSend(tempId);
    }

    _errorCtrl.add(
      ChatSocketError(
        message: message,
        tempId: tempId,
        conversationId: conversationId,
        recipientId: recipientId,
      ),
    );
  }

  /// Tests: register a send as in flight without a live socket.
  @visibleForTesting
  void trackPendingSend(
    String tempId, {
    String? conversationId,
    String? recipientId,
  }) {
    _pendingSends[tempId] = (
      conversationId: conversationId,
      recipientId: recipientId,
    );
    _ackWaiters.putIfAbsent(tempId, Completer<void>.new);
  }

  @visibleForTesting
  bool isAwaitingAck(String tempId) => _ackWaiters.containsKey(tempId);

  void _rejectSend(String tempId) {
    _logger.w('ChatSocket: server rejected $tempId — no more auto-retries.');
    final storage = _storageOrNull();
    if (storage != null) {
      // Stays in the outbox as a failed bubble (Retry re-sends it); the
      // rejected mark keeps automatic flushes from resending it.
      for (final entry in storage.getAllPendingMessages().entries) {
        for (final m in entry.value) {
          if (m.id == tempId) {
            storage.addPendingMessage(entry.key, m.copyWith(status: 'failed'));
          }
        }
      }
      storage.markSendRejected(tempId);
    }
    _emittedTempIds.remove(tempId);
    _completeAckWait(tempId);
  }

  Completer<void>? _flushCompleter;

  Future<void> flushGlobalOutbox() async {
    if (_flushInProgress) {
      if (_flushCompleter != null && !_flushCompleter!.isCompleted) {
        await _flushCompleter!.future;
      }
      return;
    }
    if (!isConnected) return;

    _flushInProgress = true;
    _flushCompleter = Completer<void>();
    try {
      final storage = _storageOrNull();
      if (storage == null) return;

      final skipIds = <String>{};
      while (isConnected) {
        final next = _nextQueuedMessage(storage, skipIds: skipIds);
        if (next == null) break;

        final convOrRecipientKey = next.$1;
        final m = next.$2;

        if (_ackedTempIds.contains(m.id)) {
          storage.removePendingByTempId(m.id);
          continue;
        }

        // Already handed to the socket this session — wait, never emit twice.
        if (_emittedTempIds.contains(m.id) ||
            _globalFlushingTempIds.contains(m.id)) {
          if (_ackWaiters.containsKey(m.id)) {
            final ok = await _waitForAck(m.id);
            if (!ok) {
              skipIds.add(m.id);
              continue;
            }
            continue;
          }
          skipIds.add(m.id);
          continue;
        }

        final ok = await _emitQueuedAndWait(convOrRecipientKey, m);
        if (!ok) {
          skipIds.add(m.id);
          continue;
        }
      }
    } catch (_) {
    } finally {
      _flushInProgress = false;
      if (_flushCompleter != null && !_flushCompleter!.isCompleted) {
        _flushCompleter!.complete();
      }
      _flushCompleter = null;
    }
  }

  (String, ChatMessageModel)? _nextQueuedMessage(
    HiveStorageService storage, {
    Set<String> skipIds = const {},
  }) {
    final rejected = storage.getRejectedSendIds();
    for (final entry in storage.getAllPendingMessages().entries) {
      for (final m in entry.value) {
        if (m.content == null || m.content!.isEmpty) continue;
        // Attachments travel over REST (ChatAttachmentUploader). Emitting one
        // here would deliver its caption alone and drop the files.
        if (m.attachments.isNotEmpty) continue;
        if (skipIds.contains(m.id)) continue;
        if (rejected.contains(m.id)) continue;
        return (entry.key, m);
      }
    }
    return null;
  }

  Future<bool> _emitQueuedAndWait(String key, ChatMessageModel m) async {
    if (!isConnected) return false;
    final isConv = m.conversationId.isNotEmpty;
    sendMessage(
      conversationId: isConv ? m.conversationId : (key.isNotEmpty ? key : null),
      recipientId: !isConv && key.isNotEmpty ? key : null,
      content: m.content!,
      replyTo: m.replyTo?.id,
      tempId: m.id,
    );
    if (!_ackWaiters.containsKey(m.id)) return false;
    return _waitForAck(m.id);
  }

  /// Returns false when the ack timed out so the rest of the queue stays
  /// ordered and retries on the next reconnect.
  Future<bool> _waitForAck(String tempId) async {
    final waiter = _ackWaiters[tempId];
    if (waiter == null) return true;
    try {
      await waiter.future.timeout(const Duration(seconds: 15));
      return true;
    } on TimeoutException {
      _logger.w('ChatSocket: ack timeout for $tempId — pausing outbox flush');
      _completeAckWait(tempId);
      return false;
    }
  }

  void clearEmittedTempId(String? tempId) {
    if (tempId == null || tempId.isEmpty) return;
    _emittedTempIds.remove(tempId);
    _globalFlushingTempIds.remove(tempId);
    _completeAckWait(tempId);
  }

  void unlockTempId(String? tempId) {
    clearEmittedTempId(tempId);
  }

  // ── Parsing helpers ──────────────────────────────────────────────────────────
  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};

  ChatMessageModel? _extractMessage(dynamic data) {
    final map = _asMap(data);
    final raw = map['message'];
    if (raw is Map) {
      return ChatMessageModel.fromJson(Map<String, dynamic>.from(raw));
    }
    if (map.containsKey('id') ||
        map.containsKey('_id') ||
        map.containsKey('sender')) {
      try {
        return ChatMessageModel.fromJson(map);
      } catch (_) {}
    }
    return null;
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _backgroundDisconnectTimer?.cancel();
    _connectivitySub?.cancel();
    _authTokenWorker?.dispose();
    disconnect();
    _messageCtrl.close();
    _ackCtrl.close();
    _editedCtrl.close();
    _deletedCtrl.close();
    _readCtrl.close();
    _deliveredCtrl.close();
    _reactionCtrl.close();
    _typingCtrl.close();
    _presenceCtrl.close();
    _errorCtrl.close();
    _connectionCtrl.close();
    super.onClose();
  }
}

// ── Event payload value-objects ─────────────────────────────────────────────────
/// A `chat:error`. [tempId] and [conversationId]/[recipientId] are set when
/// the error is known to be about one particular send.
class ChatSocketError {
  final String message;
  final String? tempId;
  final String? conversationId;
  final String? recipientId;

  const ChatSocketError({
    required this.message,
    this.tempId,
    this.conversationId,
    this.recipientId,
  });

  bool get isAboutASend => tempId != null;
}

class MessageAck {
  final String? tempId;
  final ChatMessageModel message;
  MessageAck({required this.tempId, required this.message});
}

class MessageDeleted {
  final String messageId;
  final String conversationId;
  final bool forEveryone;
  MessageDeleted({
    required this.messageId,
    required this.conversationId,
    required this.forEveryone,
  });
}

class MessagesRead {
  final String conversationId;
  final String userId;
  MessagesRead({required this.conversationId, required this.userId});
}

/// Emitted when [userId] joins the room: the sender's pending `sent`
/// messages in [conversationId] became `delivered`.
class MessageDelivered {
  final String conversationId;
  final String userId;
  MessageDelivered({required this.conversationId, required this.userId});
}

/// Full authoritative reaction list for a message after react/unreact.
class ReactionUpdate {
  final String messageId;
  final List<ChatReaction> reactions;
  ReactionUpdate({required this.messageId, required this.reactions});
}

class TypingEvent {
  final String conversationId;
  final String userId;
  final bool isTyping;
  TypingEvent({
    required this.conversationId,
    required this.userId,
    required this.isTyping,
  });
}

class PresenceEvent {
  final String userId;
  final bool isOnline;

  /// Only present on `chat:user_offline`.
  final String? lastSeen;
  PresenceEvent({required this.userId, required this.isOnline, this.lastSeen});
}
