import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:loci/core/services/connectivity/connectivity_service.dart';
import 'package:loci/core/services/socket/chat_socket_service.dart';
import 'package:loci/core/storage/hive_storage_service.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/data/models/chat_user_model.dart';
import 'package:loci/features/chat/domain/services/chat_attachment_uploader.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';
import 'package:loci/features/chat/presentation/controllers/chat_list_controller.dart';
import 'package:loci/features/push_notification/domain/services/local_notification_service.dart';

/// Drives a single open conversation: loads history over REST, joins the socket
/// room, sends messages optimistically, and reflects realtime events (incoming
/// messages, edits, deletes, read receipts, the other user typing).
class ChatController extends GetxController {
  final ChatService _service;
  final HiveStorageService _storage;
  final ChatSocketService _socket = Get.find<ChatSocketService>();

  /// Existing conversation id, or null when the chat is being started fresh
  /// (in which case [recipientId] is used for the first send).
  String? conversationId;
  final String? recipientId;
  final ChatUserModel other;

  ChatController(
    this._service, {
    required this.conversationId,
    required this.recipientId,
    required this.other,
    HiveStorageService? storage,
  }) : _storage =
           storage ??
           (Get.isRegistered<HiveStorageService>()
               ? Get.find<HiveStorageService>()
               : (HiveStorageService.isInitialized
                     ? HiveStorageService.instance
                     : throw Exception('HiveStorageService not registered')));

  final RxBool isLoading = false.obs;
  final RxBool isLoadingMore = false.obs;
  final RxBool hasMore = false.obs;
  final RxnString errorMessage = RxnString();
  final RxBool otherIsTyping = false.obs;

  /// Message currently being edited inline in the input box, if any.
  final Rxn<ChatMessageModel> editingMessage = Rxn<ChatMessageModel>();

  /// Message the next send replies to (swipe or "Reply"), if any.
  final Rxn<ChatMessageModel> replyingTo = Rxn<ChatMessageModel>();

  /// The quoted text for a reply: its text, or a description of its
  /// attachment ("📷 Photo"). The server may send only the original's id, so
  /// fall back to the copy already in this thread.
  String? replyPreviewText(ChatReplyPreview reply) {
    if ((reply.content ?? '').isNotEmpty) return reply.content;
    if (reply.attachments.isNotEmpty) {
      return describeAttachments(reply.attachments);
    }
    for (final m in messages) {
      if (m.id != reply.id) continue;
      if (m.isDeleted) return null;
      if (m.hasText) return m.content;
      if (m.hasAttachments) return describeAttachments(m.attachments);
    }
    return null;
  }

  /// "📷 Photo", "📷 3 photos", "🎤 Voice message", "📎 report.pdf".
  static String describeAttachments(List<ChatAttachment> attachments) {
    if (attachments.isEmpty) return '';
    final first = attachments.first;
    final n = attachments.length;
    final allSame = attachments.every((a) => a.type == first.type);
    if (!allSame) return '📎 $n attachments';
    return switch (first.type) {
      AttachmentKind.image => n == 1 ? '📷 Photo' : '📷 $n photos',
      AttachmentKind.video => n == 1 ? '🎥 Video' : '🎥 $n videos',
      AttachmentKind.audio =>
        ChatMediaService.isVoiceNote(first)
            ? '🎤 Voice message'
            : (n == 1 ? '🎵 ${first.displayName}' : '🎵 $n audio files'),
      _ => n == 1 ? '📎 ${first.displayName}' : '📎 $n files',
    };
  }

  final ChatAttachmentUploader _uploader = ChatAttachmentUploader.instance;

  /// tempId → where each attachment send is (compressing, sending…).
  RxMap<String, UploadStatus> get uploadStatus => _uploader.status;

  /// Failed attachment sends that failed for network reasons: retried
  /// automatically when the connection comes back, like queued text.
  final Set<String> _autoRetryUploads = {};

  /// Attachment sends that did not go through but will retry by themselves
  /// (network trouble): shown as "Waiting for network", not "Not sent".
  final RxSet<String> waitingUploads = <String>{}.obs;

  /// Oldest → newest for display.
  final RxList<ChatMessageModel> messages = <ChatMessageModel>[].obs;

  String? _nextCursor;

  String get myId => Get.find<AuthController>().userModel?.id ?? '';
  String get _myId => myId;

  final List<StreamSubscription> _subs = [];
  Timer? _typingDebounce;

  String get _outboxKey => conversationId ?? recipientId ?? '';

  /// An attachment message read back from the outbox is only "sending" if its
  /// upload is actually running (the app may have been killed mid-upload).
  ///
  /// Such an interrupted send is queued to resume automatically: retrying is
  /// safe because the server returns the stored message for a repeated
  /// tempId instead of creating a second one.
  ChatMessageModel _reviveUpload(ChatMessageModel m) {
    if (m.attachments.isEmpty || _uploader.isActive(m.id)) return m;
    if (m.status != 'sending' && m.status != 'failed') return m;
    // A send the server refused (or whose file is gone) stays "Not sent".
    if (!_storage.getRejectedSendIds().contains(m.id)) {
      _autoRetryUploads.add(m.id);
      waitingUploads.add(m.id);
    }
    return m.copyWith(status: 'failed');
  }

  /// Index in [server] of my message that is the stored copy of the
  /// attachment send [p], or -1. Same caption, same files in the same order
  /// (the server keeps each file's original name and type), stored no
  /// earlier than a minute before [p] was created and within the hour after.
  int _matchUploadedAttachments(
    ChatMessageModel p,
    List<ChatMessageModel> server,
    Set<int> used,
  ) {
    final pTime = DateTime.tryParse(p.createdAt ?? '');
    if (pTime == null) return -1;
    String? caption(String? c) =>
        (c == null || c.trim().isEmpty) ? null : c.trim();
    for (var i = server.length - 1; i >= 0; i--) {
      if (used.contains(i)) continue;
      final s = server[i];
      if (!isMine(s) || s.attachments.length != p.attachments.length) continue;
      if (caption(s.content) != caption(p.content)) continue;
      final sTime = DateTime.tryParse(s.createdAt ?? '');
      if (sTime == null) continue;
      final delta = sTime.difference(pTime);
      if (delta < const Duration(minutes: -1) ||
          delta > const Duration(hours: 1)) {
        continue;
      }
      var same = true;
      for (var k = 0; k < s.attachments.length && same; k++) {
        final a = s.attachments[k];
        final b = p.attachments[k];
        same = a.type == b.type && a.displayName == b.displayName;
      }
      if (same) return i;
    }
    return -1;
  }

  bool _typingSent = false;
  static final _rng = Random.secure();
  int _tempCounter = 0;

  bool isMine(ChatMessageModel m) {
    if (_myId.isNotEmpty && m.sender.id == _myId) return true;
    if (m.sender.id == 'me') return true;
    return false;
  }

  final Set<String> _flushingTempIds = {};
  final Map<String, Timer> _liveSendTimers = {};

  void _deduplicateMessages() {
    final seenIds = <String>{};
    final unique = <ChatMessageModel>[];

    for (final m in messages) {
      if (m.id.isNotEmpty && !seenIds.add(m.id)) {
        continue;
      }
      // Ack already landed (maybe after we left the thread) — drop the clock bubble.
      if (HiveStorageService.isOptimistic(m) && _socket.wasAcked(m.id)) {
        continue;
      }
      unique.add(m);
    }

    unique.sort((a, b) {
      final ta =
          DateTime.tryParse(a.createdAt ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final tb =
          DateTime.tryParse(b.createdAt ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return ta.compareTo(tb);
    });

    messages.assignAll(unique);
  }

  @override
  void onInit() {
    super.onInit();
    _bindSocket();
    final outboxKey = conversationId ?? recipientId ?? '';
    if (conversationId != null) {
      // Synchronously read local cache on frame 0 for instant UI rendering.
      final cached = _storage.getCachedMessages(conversationId!);
      _dropAckedOutbox(outboxKey);
      final pending = _storage
          .getPendingMessages(outboxKey)
          .where((p) => !_socket.wasAcked(p.id))
          .map(_reviveUpload)
          .toList();

      // Merge cached messages with any in-flight pending outbox messages
      final cachedIds = cached.map((m) => m.id).toSet();
      final allInitial = [
        ...cached,
        ...pending.where((p) => !cachedIds.contains(p.id)),
      ];

      if (allInitial.isNotEmpty) {
        messages.assignAll(allInitial);
        _deduplicateMessages();
        isLoading.value = false;
      } else {
        // First-time fallback for brand new or uncached chat
        isLoading.value = true;
      }

      _socket.joinConversation(conversationId!);
      // Trigger background sync
      loadMessages(silent: allInitial.isNotEmpty);
      _markRead();
    } else {
      _dropAckedOutbox(outboxKey);
      final pending = _storage
          .getPendingMessages(outboxKey)
          .where((p) => !_socket.wasAcked(p.id))
          .map(_reviveUpload)
          .toList();
      if (pending.isNotEmpty) {
        messages.assignAll(pending);
        _deduplicateMessages();
      }
      isLoading.value = false;
    }

    if (_socket.isConnected) {
      unawaited(_socket.flushGlobalOutbox());
    }
  }

  void _bindSocket() {
    _subs.add(_socket.onMessage.listen(_onMessage));
    _subs.add(_socket.onAck.listen(_onAck));
    _subs.add(_socket.onEdited.listen(_onEdited));
    _subs.add(_socket.onDeleted.listen(_onDeleted));
    _subs.add(_socket.onTyping.listen(_onTyping));
    _subs.add(_socket.onRead.listen(_onReadReceipt));
    _subs.add(_socket.onDelivered.listen(_onDelivered));
    _subs.add(_socket.onReaction.listen(_onReactionUpdate));
    _subs.add(_socket.onError.listen(_onSocketError));
    _subs.add(_socket.onConnectionChanged.listen(_onConnectionChanged));
    _subs.add(_uploader.results.listen(_onUploadResult));
  }

  /// Room membership does not survive a reconnect: re-join the
  /// open thread, flush the outbox in order, then refetch the tail.
  bool _connectionDropped = false;
  void _onConnectionChanged(bool connected) {
    if (!connected) {
      _connectionDropped = true;
      for (final timer in _liveSendTimers.values) {
        timer.cancel();
      }
      _liveSendTimers.clear();
      _flushingTempIds.clear();
      return;
    }
    final shouldResync = _connectionDropped;
    _connectionDropped = false;
    if (conversationId != null) {
      _socket.joinConversation(conversationId!);
    }
    if (shouldResync) {
      unawaited(_resyncAfterReconnect());
    } else {
      unawaited(_socket.flushGlobalOutbox());
    }
    _retryUploadsAfterReconnect();
  }

  void _retryUploadsAfterReconnect() {
    final ids = _autoRetryUploads.toList();
    _autoRetryUploads.clear();
    for (final id in ids) {
      final m = messages.firstWhereOrNull((m) => m.id == id);
      if (m != null && m.status == 'failed') retryMessage(m);
    }
  }

  Future<void> _resyncAfterReconnect() async {
    await _socket.flushGlobalOutbox();
    if (conversationId != null) {
      await loadMessages(silent: true);
      _markRead();
    }
  }

  void _dropAckedOutbox(String outboxKey) {
    for (final p in _storage.getPendingMessages(outboxKey)) {
      if (_socket.wasAcked(p.id)) {
        _storage.removePendingByTempId(p.id);
      }
    }
  }

  /// [silent] refetches in background without showing a loading spinner — used
  /// when cached messages are already displayed or on reconnect.
  Future<void> loadMessages({bool silent = false}) async {
    if (conversationId == null) return;

    // Fast Offline Guard: short-circuit immediately if offline
    if (ConnectivityService.isCurrentOffline) {
      isLoading.value = false;
      return;
    }

    if (!silent) isLoading.value = true;
    errorMessage.value = null;
    try {
      final page = await _service.getMessages(conversationId!);
      _nextCursor = page.nextCursor;
      hasMore.value = page.hasMore;

      final outboxKey = conversationId ?? recipientId ?? '';
      _dropAckedOutbox(outboxKey);
      final pending = _storage
          .getPendingMessages(outboxKey)
          .where((p) => !_socket.wasAcked(p.id))
          .map(_reviveUpload)
          .toList();
      final server = List<ChatMessageModel>.from(page.messages);
      final usedServer = <int>{};
      final reconciled = <String>{};

      for (final p in pending) {
        if (p.attachments.isNotEmpty) {
          // A running upload settles itself through the uploader's result.
          if (_uploader.isActive(p.id)) continue;
          // Otherwise the send may have reached the server while the app
          // never heard back (killed, or the reply was lost). The server
          // strips tempId from messages, so match by what was sent.
          final i = _matchUploadedAttachments(p, server, usedServer);
          if (i != -1) {
            usedServer.add(i);
            reconciled.add(p.id);
            _autoRetryUploads.remove(p.id);
            _storage.removePendingMessage(outboxKey, p.id);
            unawaited(ChatMediaService.discardStaged(p.attachments));
          }
          continue;
        }
        var matchIdx = -1;
        for (var i = 0; i < server.length; i++) {
          if (usedServer.contains(i)) continue;
          final serverMsg = server[i];
          if (serverMsg.id == p.id) {
            matchIdx = i;
            break;
          }
          final mineOnServer =
              isMine(serverMsg) ||
              _myId.isEmpty ||
              serverMsg.sender.id == p.sender.id;
          if (mineOnServer &&
              serverMsg.content != null &&
              p.content != null &&
              serverMsg.content == p.content) {
            final pTime = DateTime.tryParse(p.createdAt ?? '');
            final sTime = DateTime.tryParse(serverMsg.createdAt ?? '');
            if (pTime != null && sTime != null) {
              final diffSec = (sTime.difference(pTime).inSeconds).abs();
              if (diffSec <= 15) {
                matchIdx = i;
                break;
              }
            }
          }
        }
        if (matchIdx != -1) {
          usedServer.add(matchIdx);
          _flushingTempIds.remove(p.id);
          _socket.unlockTempId(p.id);
          _storage.removePendingMessage(outboxKey, p.id);
        }
      }

      final stillPending = _storage
          .getPendingMessages(outboxKey)
          .map(_reviveUpload)
          .toList();
      final serverIds = server.map((m) => m.id).toSet();
      final pendingIds = stillPending.map((m) => m.id).toSet();

      // Keep recently-acked bubbles the REST snapshot has not caught yet.
      final localKeep = messages.where((m) {
        // A send the server refused is no longer queued, but the user must
        // still see it (failed, with Retry) rather than have it vanish.
        if (m.id.startsWith('temp_')) {
          return m.status == 'failed' &&
              !pendingIds.contains(m.id) &&
              !reconciled.contains(m.id);
        }
        if (serverIds.contains(m.id) || pendingIds.contains(m.id)) return false;
        return isMine(m);
      }).toList();

      final merged = [
        ...server,
        ...localKeep,
        ...stillPending.where((m) => !serverIds.contains(m.id)),
      ];
      merged.sort((a, b) {
        final ta =
            DateTime.tryParse(a.createdAt ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final tb =
            DateTime.tryParse(b.createdAt ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return ta.compareTo(tb);
      });

      messages.assignAll(merged);
      _deduplicateMessages();
      _storage.saveMessages(conversationId!, messages.toList());
      // Sends interrupted by the app closing resume on their own.
      if (_socket.isConnected) _retryUploadsAfterReconnect();
    } catch (e) {
      if (silent || messages.isNotEmpty) return;
      errorMessage.value = AppErrorMessages.sanitize(e);
    } finally {
      isLoading.value = false;
    }
  }

  /// Prepends the next (older) page when the user scrolls to the top.
  Future<void> loadOlderMessages() async {
    if (conversationId == null) return;
    if (!hasMore.value || isLoadingMore.value || isLoading.value) return;

    // Fast Offline Guard: do not paginate when offline
    if (ConnectivityService.isCurrentOffline) return;

    isLoadingMore.value = true;
    try {
      final page = await _service.getMessages(
        conversationId!,
        before: _nextCursor,
      );
      _nextCursor = page.nextCursor;
      hasMore.value = page.hasMore;
      final known = messages.map((m) => m.id).toSet();
      messages.insertAll(0, page.messages.where((m) => !known.contains(m.id)));
      _deduplicateMessages();
      _storage.saveMessages(conversationId!, messages.toList());
    } catch (e) {
      SnackbarService.error(AppErrorMessages.sanitize(e));
    } finally {
      isLoadingMore.value = false;
    }
  }

  void sendMessage(String text) {
    final content = text.trim();
    if (content.isEmpty) return;

    final quoted = replyingTo.value;
    replyingTo.value = null;
    final replyTo = quoted == null
        ? null
        : ChatReplyPreview.fromMessage(quoted);

    final now = DateTime.now().toUtc();
    final tempId =
        'temp_${now.millisecondsSinceEpoch}_${_tempCounter++}_'
        '${_rng.nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

    final pending = ChatMessageModel(
      id: tempId,
      conversationId: conversationId ?? '',
      sender: ChatUserModel(id: _myId.isNotEmpty ? _myId : 'me', name: 'me'),
      content: content,
      status: 'sending',
      createdAt: now.toIso8601String(),
      replyTo: replyTo,
    );

    messages.add(pending);
    _deduplicateMessages();

    final outboxKey = conversationId ?? recipientId ?? '';
    _storage.addPendingMessage(outboxKey, pending);

    // Persist optimistic message in room history & bump the list preview
    // after the outbox write so the list can read pending.last.
    if (conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
      if (Get.isRegistered<ChatListController>()) {
        Get.find<ChatListController>().bumpWithMessage(pending);
      }
    }

    _stopTyping();
    final canSendLive = _socket.isConnected && !_socket.isFlushing;
    if (canSendLive) {
      _flushingTempIds.add(tempId);
      _liveSendTimers[tempId]?.cancel();
      _liveSendTimers[tempId] = Timer(const Duration(seconds: 15), () {
        _handleSendTimeout(tempId);
      });
      _socket.sendMessage(
        conversationId: conversationId,
        recipientId: conversationId == null ? recipientId : null,
        content: content,
        replyTo: replyTo?.id,
        tempId: tempId,
      );
    }
  }

  String _newTempId() {
    final now = DateTime.now().toUtc();
    return 'temp_${now.millisecondsSinceEpoch}_${_tempCounter++}_'
        '${_rng.nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  }

  /// Sends [staged] files as ONE message (the server takes up to 10), with
  /// [caption] as its text. Shows immediately with an upload ring; the
  /// upload itself runs in [ChatAttachmentUploader] so it survives leaving
  /// the chat, and the outbox copy survives the app being killed.
  void sendAttachments(List<StagedAttachment> staged, {String? caption}) {
    if (staged.isEmpty) return;
    final text = caption?.trim();
    final quoted = replyingTo.value;
    replyingTo.value = null;

    final pending = ChatMessageModel(
      id: _newTempId(),
      conversationId: conversationId ?? '',
      sender: ChatUserModel(id: _myId.isNotEmpty ? _myId : 'me', name: 'me'),
      content: (text == null || text.isEmpty) ? null : text,
      attachments: staged.map((s) => s.toLocalAttachment()).toList(),
      status: 'sending',
      createdAt: DateTime.now().toUtc().toIso8601String(),
      replyTo: quoted == null ? null : ChatReplyPreview.fromMessage(quoted),
    );

    messages.add(pending);
    _deduplicateMessages();
    _storage.addPendingMessage(_outboxKey, pending);
    if (conversationId != null && Get.isRegistered<ChatListController>()) {
      Get.find<ChatListController>().bumpWithMessage(pending);
    }
    _stopTyping();
    _startUpload(pending);
  }

  void _startUpload(ChatMessageModel pending) {
    _uploader.start(
      pending,
      conversationId: conversationId,
      recipientId: recipientId,
      outboxKey: _outboxKey,
    );
  }

  /// Stops an upload in flight and removes its bubble.
  void cancelUpload(ChatMessageModel msg) {
    if (_uploader.isActive(msg.id)) {
      _uploader.cancel(msg.id); // the result handler removes the bubble
    } else {
      discardFailed(msg);
    }
  }

  /// Removes a message that never reached the server.
  void discardFailed(ChatMessageModel msg) {
    _autoRetryUploads.remove(msg.id);
    waitingUploads.remove(msg.id);
    _uploader.forget(msg.id);
    messages.removeWhere((m) => m.id == msg.id);
    _storage.removePendingByTempId(msg.id);
    _storage.clearSendRejected(msg.id);
    unawaited(ChatMediaService.discardStaged(msg.attachments));
  }

  void _onUploadResult(AttachmentUploadResult result) {
    final idx = messages.indexWhere((m) => m.id == result.tempId);
    switch (result) {
      case AttachmentUploadSucceeded(:final message):
        waitingUploads.remove(result.tempId);
        if (conversationId == null && message.conversationId.isNotEmpty) {
          conversationId = message.conversationId;
          _socket.joinConversation(conversationId!);
        }
        if (message.conversationId != conversationId) return;
        final existing = messages.indexWhere((m) => m.id == message.id);
        if (idx != -1 && existing != -1) {
          messages.removeAt(idx);
          messages[messages.indexWhere((m) => m.id == message.id)] = message;
        } else if (idx != -1) {
          messages[idx] = message;
        } else if (existing == -1) {
          messages.add(message);
        }
        _deduplicateMessages();
      case AttachmentUploadStarted():
        waitingUploads.remove(result.tempId);
        if (idx != -1 && messages[idx].status != 'sending') {
          messages[idx] = messages[idx].copyWith(status: 'sending');
        }
      case AttachmentUploadCancelled():
        waitingUploads.remove(result.tempId);
        if (idx != -1) messages.removeAt(idx);
      case AttachmentUploadPrepared(:final message):
        // Same message, its video swapped for the compressed copy.
        if (idx != -1) messages[idx] = message;
      case AttachmentUploadFailed(
        :final message,
        :final retryable,
        :final willRetry,
      ):
        if (idx == -1) return;
        messages[idx] = messages[idx].copyWith(status: 'failed');
        if (willRetry) {
          waitingUploads.add(result.tempId);
        } else {
          waitingUploads.remove(result.tempId);
        }
        if (retryable) {
          _autoRetryUploads.add(result.tempId);
        } else {
          SnackbarService.error(message);
        }
    }
  }

  void _handleSendTimeout(String tempId) {
    _liveSendTimers.remove(tempId);
    _flushingTempIds.remove(tempId);
    _socket.clearEmittedTempId(tempId);
    final idx = messages.indexWhere((m) => m.id == tempId);
    if (idx != -1 && messages[idx].status == 'sending') {
      messages[idx] = messages[idx].copyWith(status: 'failed');
      final outboxKey = conversationId ?? recipientId ?? '';
      _storage.addPendingMessage(outboxKey, messages[idx]);
      if (conversationId != null) {
        _storage.saveMessages(conversationId!, messages.toList());
      }
    }
  }

  /// Retries sending a failed message with the same tempId.
  void retryMessage(ChatMessageModel msg) {
    final idx = messages.indexWhere((m) => m.id == msg.id);
    if (idx == -1) return;
    if (msg.attachments.isNotEmpty) {
      _autoRetryUploads.remove(msg.id);
      waitingUploads.remove(msg.id);
      // The user's own Retry overrides an earlier refusal.
      _storage.clearSendRejected(msg.id);
      final updated = msg.copyWith(status: 'sending');
      messages[idx] = updated;
      _storage.addPendingMessage(_outboxKey, updated);
      _startUpload(updated);
      return;
    }

    final updated = msg.copyWith(status: 'sending');
    messages[idx] = updated;
    _deduplicateMessages();

    final outboxKey = conversationId ?? recipientId ?? '';
    _storage.addPendingMessage(outboxKey, updated);
    // An explicit Retry overrides an earlier server refusal.
    _storage.clearSendRejected(msg.id);
    if (conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }

    _socket.clearEmittedTempId(msg.id);
    _liveSendTimers[msg.id]?.cancel();

    final canSendLive = _socket.isConnected && !_socket.isFlushing;
    if (canSendLive) {
      _flushingTempIds.add(msg.id);
      _liveSendTimers[msg.id] = Timer(const Duration(seconds: 15), () {
        _handleSendTimeout(msg.id);
      });
      _socket.sendMessage(
        conversationId: conversationId,
        recipientId: conversationId == null ? recipientId : null,
        content: msg.content ?? '',
        replyTo: msg.replyTo?.id,
        tempId: msg.id,
      );
    } else if (_socket.isConnected) {
      unawaited(_socket.flushGlobalOutbox());
    }
  }

  void _onAck(MessageAck ack) {
    if (ack.tempId != null) {
      _liveSendTimers[ack.tempId]?.cancel();
      _liveSendTimers.remove(ack.tempId);
      _flushingTempIds.remove(ack.tempId);
      _socket.clearEmittedTempId(ack.tempId);
      _storage.removePendingByTempId(ack.tempId!);
    }

    var tempIdx = ack.tempId != null
        ? messages.indexWhere((m) => m.id == ack.tempId)
        : -1;

    final existingServerIdx = messages.indexWhere(
      (m) => m.id == ack.message.id,
    );

    final localCreatedAt = tempIdx != -1
        ? messages[tempIdx].createdAt
        : (existingServerIdx != -1
              ? messages[existingServerIdx].createdAt
              : null);

    final msgToApply = (localCreatedAt != null && localCreatedAt.isNotEmpty)
        ? ack.message.copyWith(createdAt: localCreatedAt)
        : ack.message;

    if (existingServerIdx != -1 &&
        tempIdx != -1 &&
        existingServerIdx != tempIdx) {
      // Both server message (from loadMessages) and temp message exist!
      // Remove temp bubble so only 1 copy remains.
      messages.removeAt(tempIdx);
      final sIdx = messages.indexWhere((m) => m.id == ack.message.id);
      if (sIdx != -1) messages[sIdx] = msgToApply;
    } else if (tempIdx != -1) {
      messages[tempIdx] = msgToApply;
    } else if (existingServerIdx != -1) {
      messages[existingServerIdx] = msgToApply;
    } else {
      messages.add(msgToApply);
    }

    _deduplicateMessages();

    if (conversationId == null && ack.message.conversationId.isNotEmpty) {
      conversationId = ack.message.conversationId;
      _socket.joinConversation(conversationId!);
      _refreshChatList();
    } else if (Get.isRegistered<ChatListController>()) {
      // The server acks my own sends instead of echoing new_message, so the
      // chat list must be bumped to the top from here.
      Get.find<ChatListController>().bumpWithMessage(ack.message);
    }

    if (conversationId != null) {
      _storage.appendOrUpdateMessage(
        conversationId!,
        ack.message,
        tempId: ack.tempId,
      );
    }
  }

  void _onMessage(ChatMessageModel msg) {
    if (msg.conversationId != conversationId) return;
    if (isMine(msg)) return;
    if (messages.any((m) => m.id == msg.id)) return;

    messages.add(msg);
    _deduplicateMessages();
    if (conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }
    _markRead();
  }

  void _onEdited(ChatMessageModel msg) {
    if (msg.conversationId != conversationId) return;
    final idx = messages.indexWhere((m) => m.id == msg.id);
    if (idx != -1) {
      messages[idx] = msg;
      if (conversationId != null) {
        _storage.saveMessages(conversationId!, messages.toList());
      }
    }
  }

  void _onDeleted(MessageDeleted e) {
    if (e.conversationId != conversationId) return;
    final idx = messages.indexWhere((m) => m.id == e.messageId);
    if (idx == -1) return;
    if (e.forEveryone) {
      messages[idx] = messages[idx].copyWith(
        isDeleted: true,
        clearContent: true,
      );
    } else {
      messages.removeAt(idx);
    }
    if (conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }
  }

  /// The other participant read the conversation — flip my ticks to read.
  void _onReadReceipt(MessagesRead e) {
    if (e.conversationId != conversationId) return;
    if (e.userId == _myId) return;
    var changed = false;
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      if (isMine(m) && m.status != 'read' && m.status != 'sending') {
        messages[i] = m.copyWith(status: 'read');
        changed = true;
      }
    }
    if (changed && conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }
  }

  /// The other participant came into the room — my sent messages delivered.
  void _onDelivered(MessageDelivered e) {
    if (e.conversationId != conversationId) return;
    if (e.userId == _myId) return;
    var changed = false;
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      if (isMine(m) && m.status == 'sent') {
        messages[i] = m.copyWith(status: 'delivered');
        changed = true;
      }
    }
    if (changed && conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }
  }

  void _onReactionUpdate(ReactionUpdate e) {
    final idx = messages.indexWhere((m) => m.id == e.messageId);
    if (idx == -1) return;
    messages[idx] = messages[idx].copyWith(reactions: e.reactions);
    if (conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }
  }

  void _onSocketError(ChatSocketError e) {
    if (e.isAboutASend) {
      final here =
          (e.conversationId != null && e.conversationId == conversationId) ||
          (conversationId == null &&
              e.recipientId != null &&
              e.recipientId == recipientId);
      // A queued message for another chat was refused during a background
      // retry. It is not about this thread and must not show up here as
      // "you can't send messages" while this chat works fine.
      if (!here) return;
      _markSendFailed(e.tempId!);
    } else if (_flushingTempIds.isEmpty) {
      // Nothing of mine is in flight here: the error belongs elsewhere.
      return;
    }
    // The text is already user-facing (matches what REST would return, incl.
    // the deliberately generic block/not-connected message).
    SnackbarService.error(e.message);
    // A rejection means an optimistic change may be stale — quietly resync
    // instead of tracking per-action rollbacks.
    loadMessages(silent: true);
  }

  /// The server refused [tempId]: show it as failed now (with Retry) instead
  /// of a clock that only gives up after the 15 s ack timeout.
  void _markSendFailed(String tempId) {
    _liveSendTimers.remove(tempId)?.cancel();
    _flushingTempIds.remove(tempId);
    final idx = messages.indexWhere((m) => m.id == tempId);
    if (idx == -1) return;
    messages[idx] = messages[idx].copyWith(status: 'failed');
    if (conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }
  }

  // ── Message actions (windows are server-enforced; UI pre-checks) ──────────

  /// Edit own message within its 24h window.
  /// Edit, unsend and delete-for-me only exist on the socket. Applied
  /// offline they would show as done here and might never reach the server,
  /// so they are refused up front instead.
  bool _requireConnection() {
    if (_socket.isConnected) return true;
    SnackbarService.error("You're offline. Try again when you're back online.");
    return false;
  }

  void editMessage(ChatMessageModel msg, String newContent) {
    final content = newContent.trim();
    if (content.isEmpty || content == msg.content) return;
    if (!_requireConnection()) return;
    final idx = messages.indexWhere((m) => m.id == msg.id);
    if (idx != -1) {
      messages[idx] = messages[idx].copyWith(content: content, isEdited: true);
      if (conversationId != null) {
        _storage.saveMessages(conversationId!, messages.toList());
      }
    }
    _socket.editMessage(msg.id, content);
  }

  /// Delete for everyone (within the 15-minute unsend window). Socket event
  /// so the server broadcasts `message_deleted` to the other participant in
  /// realtime; rejections come back over `chat:error`.
  void unsendMessage(ChatMessageModel msg) {
    final idx = messages.indexWhere((m) => m.id == msg.id);
    if (idx == -1) return;
    if (!_requireConnection()) return;
    messages[idx] = messages[idx].copyWith(isDeleted: true, clearContent: true);
    if (conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }
    _socket.deleteMessage(msg.id, forEveryone: true);
  }

  /// Hide the message for this user only (realtime socket event).
  void deleteForMe(ChatMessageModel msg) {
    if (!_requireConnection()) return;
    messages.removeWhere((m) => m.id == msg.id);
    if (conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }
    _socket.deleteMessage(msg.id, forEveryone: false);
  }

  /// Tap the same emoji to remove the reaction, another emoji to switch.
  /// One reaction per user per message — re-reacting replaces the previous
  /// one server-side. Uses the socket so the authoritative reaction list
  /// comes back as our own `message_reaction_updated` ack and reconciles the
  /// optimistic update below.
  void toggleReaction(ChatMessageModel msg, String emoji) {
    final mine = msg.myReaction(_myId);
    final idx = messages.indexWhere((m) => m.id == msg.id);
    if (idx == -1) return;

    final original = messages[idx];
    final others = original.reactions.where((r) => r.userId != _myId).toList();
    messages[idx] = original.copyWith(
      reactions: mine == emoji
          ? others
          : [...others, ChatReaction(userId: _myId, emoji: emoji)],
    );
    if (conversationId != null) {
      _storage.saveMessages(conversationId!, messages.toList());
    }

    if (mine == emoji) {
      _socket.unreact(msg.id);
    } else {
      _socket.react(msg.id, emoji);
    }
  }

  void _onTyping(TypingEvent e) {
    if (e.conversationId != conversationId) return;
    if (e.userId == _myId) return;
    otherIsTyping.value = e.isTyping;
  }

  void onInputChanged(String value) {
    if (conversationId == null) return;
    if (value.trim().isEmpty) {
      _stopTyping();
      return;
    }
    if (!_typingSent) {
      _typingSent = true;
      _socket.startTyping(conversationId!);
    }
    _typingDebounce?.cancel();
    _typingDebounce = Timer(const Duration(seconds: 2), _stopTyping);
  }

  void _stopTyping() {
    _typingDebounce?.cancel();
    if (_typingSent && conversationId != null) {
      _typingSent = false;
      _socket.stopTyping(conversationId!);
    }
  }

  void _markRead() {
    if (conversationId == null) return;
    // Socket event so the other participant's ticks turn blue in realtime.
    _socket.markRead(conversationId!);
    if (Get.isRegistered<ChatListController>()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (Get.isRegistered<ChatListController>() && conversationId != null) {
          Get.find<ChatListController>().clearUnread(conversationId!);
        }
      });
    }
    // The user is reading the thread, so anything still in the tray about it is
    // stale.
    LocalNotificationService.clearConversation(conversationId!);
  }

  void _refreshChatList() {
    if (Get.isRegistered<ChatListController>()) {
      Get.find<ChatListController>().fetchConversations();
    }
  }

  @override
  void onClose() {
    waitingUploads.close();
    _stopTyping();
    for (final t in _liveSendTimers.values) {
      t.cancel();
    }
    _liveSendTimers.clear();
    if (conversationId != null) _socket.leaveConversation(conversationId!);
    for (final s in _subs) {
      s.cancel();
    }
    _typingDebounce?.cancel();
    super.onClose();
  }
}
