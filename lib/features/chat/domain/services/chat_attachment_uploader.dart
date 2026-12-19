import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';
import 'package:loci/core/services/app_config/app_config_service.dart';
import 'package:loci/core/services/connectivity/connectivity_service.dart';
import 'package:loci/core/services/socket/chat_socket_service.dart';
import 'package:loci/core/storage/hive_storage_service.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/data/repositories/chat_repository.dart';
import 'package:loci/features/chat/domain/services/chat_audio_service.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';
import 'package:loci/features/chat/domain/services/chat_video_service.dart';
import 'package:loci/features/chat/presentation/controllers/chat_list_controller.dart';

enum UploadStage { compressing, sending, finishing }

/// Where one attachment send is, for the bubble's ring and label.
class UploadStatus {
  const UploadStatus(this.stage, this.fraction, {this.totalBytes = 0});

  final UploadStage stage;

  /// 0..1 within [stage].
  final double fraction;

  /// Upload size, once known (after compression).
  final int totalBytes;

  /// Short label under the ring: "Compressing 40%", "2.1 / 5.4 MB".
  String get label => switch (stage) {
    UploadStage.compressing => 'Compressing ${(fraction * 100).round()}%',
    UploadStage.sending when totalBytes >= _mb =>
      '${(totalBytes * fraction / _mb).toStringAsFixed(1)}'
          ' / ${(totalBytes / _mb).toStringAsFixed(1)} MB',
    UploadStage.sending => 'Sending ${(fraction * 100).round()}%',
    UploadStage.finishing => 'Finishing…',
  };

  static const int _mb = 1024 * 1024;

  /// Ring value; `null` spins (waiting for the server).
  double? get ringValue => switch (stage) {
    UploadStage.finishing => null,
    _ => fraction,
  };
}

/// Outcome of one attachment send.
sealed class AttachmentUploadResult {
  const AttachmentUploadResult(this.tempId);
  final String tempId;
}

class AttachmentUploadSucceeded extends AttachmentUploadResult {
  const AttachmentUploadSucceeded(super.tempId, this.message);
  final ChatMessageModel message;
}

/// A send began (first try, a manual retry, or an automatic one): the bubble
/// goes back to "sending".
class AttachmentUploadStarted extends AttachmentUploadResult {
  const AttachmentUploadStarted(super.tempId);
}

class AttachmentUploadFailed extends AttachmentUploadResult {
  const AttachmentUploadFailed(
    super.tempId, {
    required this.message,
    required this.retryable,
    required this.conversationKey,
    this.willRetry = false,
  });

  /// The uploader will try again by itself (after a pause, or as soon as the
  /// network is back), so the bubble should read "waiting", not "not sent".
  final bool willRetry;

  /// User-facing reason.
  final String message;

  /// Network trouble (retry when back online) rather than a refusal.
  final bool retryable;
  final String conversationKey;
}

class AttachmentUploadCancelled extends AttachmentUploadResult {
  const AttachmentUploadCancelled(super.tempId);
}

/// The pending message changed before upload (a video was compressed): the
/// open chat swaps it in so the bubble points at the new local file.
class AttachmentUploadPrepared extends AttachmentUploadResult {
  const AttachmentUploadPrepared(super.tempId, this.message);
  final ChatMessageModel message;
}

/// Sends attachment messages independently of any screen.
///
/// Text goes over the socket; attachments must go over REST multipart, and an
/// upload can outlive the chat that started it (the user sends a video and
/// goes back to the list). So the queue lives here: progress is observable by
/// whichever chat is open, and on success the cache, the outbox and the chat
/// list are updated even if no chat is open any more.
///
/// The staged message also sits in the Hive outbox, so a send interrupted by
/// the app being killed comes back as "Not sent · Tap to retry". The socket
/// outbox flush skips messages with attachments (they can't go over the
/// socket).
class ChatAttachmentUploader {
  ChatAttachmentUploader._();
  static final ChatAttachmentUploader instance = ChatAttachmentUploader._();

  /// tempId → where the send is, while it runs.
  final RxMap<String, UploadStatus> status = <String, UploadStatus>{}.obs;
  final Map<String, Completer<void>> _aborts = {};
  final StreamController<AttachmentUploadResult> _results =
      StreamController.broadcast();

  Stream<AttachmentUploadResult> get results => _results.stream;

  bool isActive(String tempId) => _aborts.containsKey(tempId);

  /// Waiting to retry on its own.
  bool isWaiting(String tempId) => _waiting.containsKey(tempId);

  /// Network-failed sends waiting for their next automatic try.
  final Map<String, _RetryJob> _waiting = {};

  /// Pauses between automatic tries. After the last one the bubble reads
  /// "Not sent · Tap to retry" (a reconnect still resumes it).
  /// Tests shorten these.
  static List<Duration> retryDelays = const [
    Duration(seconds: 3),
    Duration(seconds: 8),
    Duration(seconds: 20),
    Duration(seconds: 45),
    Duration(seconds: 90),
  ];

  final List<StreamSubscription<dynamic>> _resumeSubs = [];

  /// Resumes unsent attachment messages whenever the app gets back online:
  /// on every socket connect (app start included, so a send interrupted by
  /// the app being closed goes out without the user reopening that chat) and
  /// when the device's network returns.
  void bindAutoResume(ChatSocketService socket) {
    for (final sub in _resumeSubs) {
      sub.cancel();
    }
    _resumeSubs
      ..clear()
      ..add(
        socket.onConnectionChanged.listen((connected) {
          if (connected) resumeAll();
        }),
      )
      ..add(
        ConnectivityService.instance.onReconnect.listen((_) => resumeAll()),
      );
  }

  /// Starts every queued attachment send that is not running: the ones
  /// waiting for a retry, and the ones left in the outbox by an earlier run
  /// of the app. Safe to repeat: the server keeps one message per tempId.
  void resumeAll() {
    for (final job in _waiting.values.toList()) {
      _startJob(job);
    }
    final storage = HiveStorageService.isInitialized
        ? HiveStorageService.instance
        : null;
    if (storage == null) return;
    final rejected = storage.getRejectedSendIds();
    storage.getAllPendingMessages().forEach((key, list) {
      for (final m in list) {
        if (m.attachments.isEmpty || isActive(m.id)) continue;
        if (rejected.contains(m.id)) continue;
        final hasConv = m.conversationId.isNotEmpty;
        start(
          m,
          conversationId: hasConv ? m.conversationId : null,
          recipientId: hasConv ? null : key,
          outboxKey: key,
        );
      }
    });
  }

  /// Drops any automatic retry for [tempId] (the message was discarded).
  void forget(String tempId) => _waiting.remove(tempId)?.timer?.cancel();

  /// Starts sending [pending]. [conversationId] may be null for a brand-new
  /// chat, in which case the conversation with [recipientId] is created first.
  /// [outboxKey] is where [pending] sits in the Hive outbox.
  ///
  /// A call from outside (first send, Retry) starts the automatic-retry
  /// count afresh.
  void start(
    ChatMessageModel pending, {
    required String? conversationId,
    required String? recipientId,
    required String outboxKey,
  }) {
    forget(pending.id);
    _startJob(
      _RetryJob(
        pending: pending,
        conversationId: conversationId,
        recipientId: recipientId,
        outboxKey: outboxKey,
      ),
    );
  }

  void _startJob(_RetryJob job) {
    final id = job.pending.id;
    if (isActive(id)) return;
    _waiting.remove(id)?.timer?.cancel();
    final abort = Completer<void>();
    _aborts[id] = abort;
    status[id] = const UploadStatus(UploadStage.sending, 0);
    _results.add(AttachmentUploadStarted(id));
    unawaited(_run(job, abort));
  }

  /// Cancels an upload in flight (or a pending automatic retry). The caller
  /// removes the bubble.
  void cancel(String tempId) {
    forget(tempId);
    final abort = _aborts[tempId];
    if (abort != null && !abort.isCompleted) abort.complete();
  }

  /// Schedules the next automatic try for [job], or returns false when the
  /// tries are used up.
  bool _scheduleRetry(_RetryJob job) {
    if (job.attempts >= retryDelays.length) return false;
    final delay = retryDelays[job.attempts];
    job.attempts++;
    _waiting[job.pending.id] = job;
    job.timer = Timer(delay, () {
      job.timer = null;
      // Offline: wait for the reconnect, which calls resumeAll.
      if (ConnectivityService.isCurrentOffline) return;
      if (_waiting.containsKey(job.pending.id)) _startJob(job);
    });
    return true;
  }

  /// How long an m4a voice upload waits for the server's answer after the
  /// last byte has left (see [_run]).
  static const Duration _m4aResponseTimeout = Duration(seconds: 60);

  Future<void> _run(_RetryJob job, Completer<void> abort) async {
    final conversationId = job.conversationId;
    final recipientId = job.recipientId;
    final outboxKey = job.outboxKey;
    final service = Get.find<ChatService>();
    final storage = HiveStorageService.isInitialized
        ? HiveStorageService.instance
        : null;
    var pending = job.pending;
    try {
      pending = await _compressVideos(pending, outboxKey, abort, storage);

      var convId = conversationId;
      if (convId == null || convId.isEmpty) {
        final rid = recipientId;
        if (rid == null || rid.isEmpty) {
          throw const ChatMediaException('This chat is not available.');
        }
        convId = (await service.createConversation(rid)).id;
      }

      Future<ChatMessageModel> send(ChatMessageModel m) async {
        final parts = await ChatMediaService.uploadPartsFor(m.attachments);
        if (abort.isCompleted) throw const UploadCancelledException();
        final total = parts.fold<int>(0, (sum, p) => sum + p.length);
        final id = m.id;
        status[id] = UploadStatus(UploadStage.sending, 0, totalBytes: total);
        return service.sendMessageWithAttachments(
          convId!,
          parts: parts,
          content: m.content,
          replyTo: m.replyTo?.id,
          tempId: id,
          abortTrigger: abort.future,
          // An m4a voice note gets a shorter wait for the server's answer, so
          // a server that never answers m4a falls back to WAV in a minute,
          // not after 3. The clock starts after the last byte, so a slow
          // uplink doesn't eat into it.
          responseTimeout: _hasM4aVoice(m) ? _m4aResponseTimeout : null,
          onProgress: (p) => status[id] = p >= 1
              ? UploadStatus(UploadStage.finishing, 1, totalBytes: total)
              : UploadStatus(UploadStage.sending, p, totalBytes: total),
        );
      }

      ChatMessageModel stored;
      try {
        stored = await send(pending);
      } on ChatRequestException catch (e) {
        // The server doesn't take m4a (flag turned on too early, or turned
        // back off), or took the whole m4a and never answered: send the same
        // voice note again as WAV, same tempId. If the m4a was stored after
        // all, the server matches the tempId and returns that message
        // instead of storing a second copy.
        final m4aFailed = e.isUnsupportedFileType || e.isNoAnswer;
        if (!m4aFailed || !_hasM4aVoice(pending)) rethrow;
        AppConfigService.maybe?.markVoiceM4aRefused();
        pending = await _voiceToWav(pending, outboxKey, storage);
        stored = await send(pending);
      }

      final attachments = await ChatMediaService.retireStaged(
        pending.attachments,
        stored.attachments,
      );
      // Keep the moment the user pressed send, so the bubble doesn't jump.
      final message = stored.copyWith(
        attachments: attachments,
        createdAt: pending.createdAt,
      );

      storage?.removePendingByTempId(pending.id);
      storage?.appendOrUpdateMessage(convId, message, tempId: pending.id);
      if (Get.isRegistered<ChatListController>()) {
        final list = Get.find<ChatListController>();
        if (conversationId == null || conversationId.isEmpty) {
          unawaited(list.fetchConversations());
        } else {
          list.bumpWithMessage(message);
        }
      }
      _results.add(AttachmentUploadSucceeded(pending.id, message));
    } on ChatVideoCancelled {
      storage?.removePendingByTempId(pending.id);
      await ChatMediaService.discardStaged(pending.attachments);
      _results.add(AttachmentUploadCancelled(pending.id));
    } on UploadCancelledException {
      storage?.removePendingByTempId(pending.id);
      await ChatMediaService.discardStaged(pending.attachments);
      _results.add(AttachmentUploadCancelled(pending.id));
    } catch (e) {
      final refusal = e is ChatRequestException && e.isRefusal;
      final missingFile = e is ChatMediaException;
      final retryable = !refusal && !missingFile;
      final failed = pending.copyWith(status: 'failed');
      storage?.addPendingMessage(outboxKey, failed);
      // A refusal or a missing file fails the same way every time: never
      // resume it by itself (only the user's Retry clears this).
      if (!retryable) storage?.markSendRejected(pending.id);
      final willRetry =
          retryable &&
          _scheduleRetry(
            _RetryJob(
              pending: failed,
              conversationId: conversationId,
              recipientId: recipientId,
              outboxKey: outboxKey,
              attempts: job.attempts,
            ),
          );
      _results.add(
        AttachmentUploadFailed(
          pending.id,
          message: e.toString(),
          retryable: retryable,
          conversationKey: outboxKey,
          willRetry: willRetry,
        ),
      );
    } finally {
      _aborts.remove(pending.id);
      status.remove(pending.id);
    }
  }

  /// Marks a staged video that has been through compression (whether or not
  /// a smaller copy was kept), so a retry goes straight to the upload.
  static const String _preparedPrefix = 'cv_';

  /// Compresses the message's staged videos in place and re-saves the outbox
  /// entry, so a retry after a failed upload doesn't compress again.
  Future<ChatMessageModel> _compressVideos(
    ChatMessageModel pending,
    String outboxKey,
    Completer<void> abort,
    HiveStorageService? storage,
  ) async {
    final videos = <int>[
      for (var i = 0; i < pending.attachments.length; i++)
        if (_needsCompression(pending.attachments[i])) i,
    ];
    if (videos.isEmpty) return pending;

    final attachments = [...pending.attachments];
    for (var n = 0; n < videos.length; n++) {
      final i = videos[n];
      final a = attachments[i];
      final source = File(ChatLocalPaths.resolve(a.localPath)!);
      status[pending.id] = const UploadStatus(UploadStage.compressing, 0);

      File? smaller;
      try {
        smaller = await ChatVideoCompressor.instance.compress(
          source,
          cancel: abort.future,
          // Several videos share one ring: each gets an equal slice.
          onProgress: (p) => status[pending.id] = UploadStatus(
            UploadStage.compressing,
            (n + p) / videos.length,
          ),
        );
      } on ChatVideoCancelled {
        rethrow;
      } catch (e) {
        // The original still goes if the server would take it.
        if ((a.size ?? await source.length()) > ChatMediaService.maxFileBytes) {
          throw const ChatMediaException(
            "Couldn't prepare this video. Try a shorter one.",
          );
        }
      }
      if (abort.isCompleted) throw const ChatVideoCancelled();

      final dir = source.parent.path;
      final base = source.uri.pathSegments.last;
      final File kept;
      if (smaller != null) {
        final stem = base.contains('.')
            ? base.substring(0, base.lastIndexOf('.'))
            : base;
        kept = await _moveInto(smaller, '$dir/$_preparedPrefix$stem.mp4');
        try {
          await source.delete();
        } catch (_) {}
      } else {
        kept = await source.rename('$dir/$_preparedPrefix$base');
      }
      final size = await kept.length();
      if (size > ChatMediaService.maxFileBytes) {
        try {
          await kept.delete();
        } catch (_) {}
        throw const ChatMediaException(
          'This video is too long to send. Try one under about 3 minutes.',
        );
      }
      attachments[i] = smaller == null
          ? a.copyWith(localPath: kept.path, size: size)
          : a.copyWith(
              localPath: kept.path,
              size: size,
              mimeType: 'video/mp4',
              originalName: _withMp4(a.displayName),
            );
    }

    final prepared = pending.copyWith(attachments: attachments);
    storage?.addPendingMessage(outboxKey, prepared);
    _results.add(AttachmentUploadPrepared(prepared.id, prepared));
    return prepared;
  }

  static bool _isM4aVoice(ChatAttachment a) =>
      ChatMediaService.isVoiceNote(a) &&
      (a.mimeType == 'audio/mp4' ||
          a.displayName.toLowerCase().endsWith('.m4a'));

  static bool _hasM4aVoice(ChatMessageModel m) =>
      m.attachments.any(_isM4aVoice);

  /// Replaces every m4a voice note in [pending] with a WAV copy and saves the
  /// swap in the outbox, so a later retry or relaunch sends the WAV too.
  Future<ChatMessageModel> _voiceToWav(
    ChatMessageModel pending,
    String outboxKey,
    HiveStorageService? storage,
  ) async {
    final attachments = [...pending.attachments];
    for (var i = 0; i < attachments.length; i++) {
      final a = attachments[i];
      if (!_isM4aVoice(a)) continue;
      final path = ChatLocalPaths.resolve(a.localPath);
      if (path == null) {
        throw const ChatMediaException(
          'The file for this message is no longer on your phone. '
          'Delete it and send it again.',
        );
      }
      final File wav;
      try {
        wav = await VoiceNoteConverter.m4aToWav(File(path));
      } catch (_) {
        throw const ChatMediaException(
          "Couldn't send this voice note. Record it again.",
        );
      }
      try {
        await File(path).delete();
      } catch (_) {}
      final name = a.displayName;
      final dot = name.lastIndexOf('.');
      attachments[i] = a.copyWith(
        localPath: wav.path,
        size: await wav.length(),
        mimeType: 'audio/wav',
        originalName: '${dot > 0 ? name.substring(0, dot) : name}.wav',
      );
    }
    final prepared = pending.copyWith(attachments: attachments);
    storage?.addPendingMessage(outboxKey, prepared);
    _results.add(AttachmentUploadPrepared(prepared.id, prepared));
    return prepared;
  }

  static bool _needsCompression(ChatAttachment a) {
    final path = ChatLocalPaths.resolve(a.localPath);
    return a.isVideo &&
        path != null &&
        path.contains('/chat_outbox/') &&
        !File(path).uri.pathSegments.last.startsWith(_preparedPrefix);
  }

  /// Rename, falling back to copy when the compressor's cache is on another
  /// volume.
  static Future<File> _moveInto(File file, String target) async {
    try {
      return await file.rename(target);
    } on FileSystemException {
      final copy = await file.copy(target);
      try {
        await file.delete();
      } catch (_) {}
      return copy;
    }
  }

  static String _withMp4(String name) {
    final dot = name.lastIndexOf('.');
    return '${dot > 0 ? name.substring(0, dot) : name}.mp4';
  }
}

/// One attachment send, kept between automatic tries.
class _RetryJob {
  _RetryJob({
    required this.pending,
    required this.conversationId,
    required this.recipientId,
    required this.outboxKey,
    this.attempts = 0,
  });

  final ChatMessageModel pending;
  final String? conversationId;
  final String? recipientId;
  final String outboxKey;

  /// Automatic tries used so far.
  int attempts;
  Timer? timer;
}
