import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/services/app_config/app_config_service.dart';
import 'package:loci/core/services/connectivity/connectivity_service.dart';
import 'package:loci/core/storage/hive_storage_service.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/data/models/chat_user_model.dart';
import 'package:loci/features/chat/data/repositories/chat_repository.dart';
import 'package:loci/features/chat/domain/services/chat_attachment_uploader.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';

import 'chat_local_caching_test.dart' show createTestHiveService;

/// Answers each attachment send from [outcomes] in turn: an exception is
/// thrown, anything else means "stored".
class _ScriptedChatService implements ChatService {
  final List<Object?> outcomes = [];
  int calls = 0;
  final List<String?> tempIds = [];

  /// `filename (mime)` of every part sent, per call.
  final List<List<String>> sentParts = [];

  /// The response timeout asked for, per call (null: the default).
  final List<Duration?> responseTimeouts = [];

  @override
  Future<ChatMessageModel> sendMessageWithAttachments(
    String conversationId, {
    required List<UploadPart> parts,
    String? content,
    String? replyTo,
    String? tempId,
    void Function(double progress)? onProgress,
    Future<void>? abortTrigger,
    Duration? responseTimeout,
  }) async {
    calls++;
    responseTimeouts.add(responseTimeout);
    tempIds.add(tempId);
    sentParts.add([for (final p in parts) '${p.filename} (${p.mimeType})']);
    final outcome = outcomes.isEmpty ? null : outcomes.removeAt(0);
    if (outcome is Exception) throw outcome;
    return ChatMessageModel(
      id: 'srv_$calls',
      conversationId: conversationId,
      sender: ChatUserModel(id: 'me', name: 'Me'),
      content: content,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late HiveStorageService storage;
  late _ScriptedChatService service;
  final uploader = ChatAttachmentUploader.instance;
  final results = <AttachmentUploadResult>[];
  StreamSubscription<AttachmentUploadResult>? sub;

  ChatMessageModel photoMessage(String id) {
    final file = File('${root.path}/support/chat_outbox/$id.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(64, 1));
    return ChatMessageModel(
      id: id,
      conversationId: 'conv_1',
      sender: ChatUserModel(id: 'me', name: 'Me'),
      content: 'Lol',
      status: 'sending',
      createdAt: DateTime.now().toUtc().toIso8601String(),
      attachments: [
        ChatAttachment(
          url: '',
          type: 'image',
          originalName: '$id.jpg',
          mimeType: 'image/jpeg',
          size: 64,
          localPath: file.path,
        ),
      ],
    );
  }

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  setUp(() {
    Get.reset();
    root = Directory.systemTemp.createTempSync('chat_retry_');
    ChatLocalPaths.setRootsForTest(
      temp: '${root.path}/tmp',
      support: '${root.path}/support',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => '${root.path}/tmp',
        );
    storage = createTestHiveService();
    HiveStorageService.setInstanceForTest(storage);
    service = _ScriptedChatService();
    Get.put<ChatService>(service);
    final conn = ConnectivityService.instance;
    conn.isOnline.value = true;
    conn.isOffline.value = false;
    ChatAttachmentUploader.retryDelays = const [
      Duration(milliseconds: 20),
      Duration(milliseconds: 20),
    ];
    results.clear();
    sub = uploader.results.listen(results.add);
  });

  tearDown(() async {
    await sub?.cancel();
    root.deleteSync(recursive: true);
    Get.reset();
  });

  test('a network failure retries by itself with the same tempId and then '
      'goes through', () async {
    final m = photoMessage('temp_net');
    storage.addPendingMessage('conv_1', m);
    service.outcomes.add(const ChatRequestException('offline', statusCode: -1));

    uploader.start(
      m,
      conversationId: 'conv_1',
      recipientId: null,
      outboxKey: 'conv_1',
    );
    await settle();

    final failed = results.whereType<AttachmentUploadFailed>().single;
    expect(failed.willRetry, isTrue);
    expect(service.calls, 2);
    expect(service.tempIds, ['temp_net', 'temp_net']);
    expect(results.whereType<AttachmentUploadStarted>().length, 2);
    expect(results.last, isA<AttachmentUploadSucceeded>());
    expect(storage.getPendingMessages('conv_1'), isEmpty);
  });

  test(
    'automatic tries stop after the last delay and leave it "Not sent"',
    () async {
      final m = photoMessage('temp_down');
      storage.addPendingMessage('conv_1', m);
      for (var i = 0; i < 3; i++) {
        service.outcomes.add(
          const ChatRequestException('server down', statusCode: 503),
        );
      }

      uploader.start(
        m,
        conversationId: 'conv_1',
        recipientId: null,
        outboxKey: 'conv_1',
      );
      await settle();

      final fails = results.whereType<AttachmentUploadFailed>().toList();
      expect(service.calls, 3);
      expect(fails.map((f) => f.willRetry), [true, true, false]);
      expect(uploader.isWaiting('temp_down'), isFalse);
      // Still queued, so a reconnect can send it.
      expect(storage.getPendingMessages('conv_1').single.status, 'failed');
    },
  );

  test(
    'a refusal is not retried, is remembered, and a resume skips it',
    () async {
      final m = photoMessage('temp_refused');
      storage.addPendingMessage('conv_1', m);
      service.outcomes.add(
        const ChatRequestException(
          'You cannot message this user',
          statusCode: 403,
        ),
      );

      uploader.start(
        m,
        conversationId: 'conv_1',
        recipientId: null,
        outboxKey: 'conv_1',
      );
      await settle();

      final failed = results.whereType<AttachmentUploadFailed>().single;
      expect(failed.retryable, isFalse);
      expect(failed.willRetry, isFalse);
      expect(storage.getRejectedSendIds(), contains('temp_refused'));

      uploader.resumeAll();
      await settle();
      expect(service.calls, 1);
    },
  );

  test('a send left in the outbox by an earlier run goes out on resume, '
      'without its chat being opened', () async {
    final m = photoMessage('temp_killed');
    storage.addPendingMessage('conv_1', m);

    uploader.resumeAll();
    await settle();

    expect(service.calls, 1);
    expect(service.tempIds.single, 'temp_killed');
    expect(results.last, isA<AttachmentUploadSucceeded>());
    expect(storage.getPendingMessages('conv_1'), isEmpty);
  });

  test('a file that is gone fails once, as not retryable', () async {
    final m = photoMessage('temp_gone');
    File(m.attachments.single.localPath!).deleteSync();
    storage.addPendingMessage('conv_1', m);

    uploader.start(
      m,
      conversationId: 'conv_1',
      recipientId: null,
      outboxKey: 'conv_1',
    );
    await settle();

    final failed = results.whereType<AttachmentUploadFailed>().single;
    expect(failed.retryable, isFalse);
    expect(service.calls, 0);
    expect(storage.getRejectedSendIds(), contains('temp_gone'));
  });

  test('cancelling while a retry is pending drops it', () async {
    final m = photoMessage('temp_cancel');
    storage.addPendingMessage('conv_1', m);
    ChatAttachmentUploader.retryDelays = const [Duration(seconds: 1)];
    service.outcomes.add(const ChatRequestException('offline', statusCode: -1));

    uploader.start(
      m,
      conversationId: 'conv_1',
      recipientId: null,
      outboxKey: 'conv_1',
    );
    await settle();
    expect(uploader.isWaiting('temp_cancel'), isTrue);

    uploader.cancel('temp_cancel');
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(uploader.isWaiting('temp_cancel'), isFalse);
    expect(service.calls, 1);
  });

  test('session refresh, timeouts and rate limits are not refusals', () {
    bool refusal(int code) =>
        ChatRequestException('x', statusCode: code).isRefusal;
    expect(refusal(400), isTrue);
    expect(refusal(403), isTrue);
    expect(refusal(413), isTrue);
    expect(refusal(401), isFalse);
    expect(refusal(408), isFalse);
    expect(refusal(429), isFalse);
    expect(refusal(500), isFalse);
    expect(refusal(-1), isFalse);
  });

  group('m4a voice notes', () {
    late List<MethodCall> conversions;

    ChatMessageModel voiceMessage(String id) {
      final file = File('${root.path}/support/chat_outbox/${id}_voice.m4a')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(128, 3));
      return ChatMessageModel(
        id: id,
        conversationId: 'conv_1',
        sender: ChatUserModel(id: 'me', name: 'Me'),
        status: 'sending',
        createdAt: DateTime.now().toUtc().toIso8601String(),
        attachments: [
          ChatAttachment(
            url: '',
            type: 'audio',
            originalName: 'voice-4200ms-1.m4a',
            mimeType: 'audio/mp4',
            size: 128,
            localPath: file.path,
            durationMs: 4200,
          ),
        ],
      );
    }

    setUp(() {
      conversions = [];
      Get.put<AppConfigService>(
        AppConfigService(
          NetworkCaller(onUnAuthorize: () {}, accessToken: () => ''),
        ),
      );
      // Stands in for AVFoundation / MediaCodec: writes a small WAV.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('loci/audio'), (
            call,
          ) async {
            conversions.add(call);
            final out = (call.arguments as Map)['output'] as String;
            File(out).writeAsBytesSync(List.filled(44 + 320, 0));
            return out;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('loci/audio'), null);
    });

    test('refused as unsupported: converted to WAV and sent again once, '
        'same tempId', () async {
      final config = Get.find<AppConfigService>();
      config.apply({
        'data': {'voice_m4a': true},
      });
      expect(config.useM4aVoice, isTrue);

      final m = voiceMessage('temp_voice');
      storage.addPendingMessage('conv_1', m);
      // Today's server answer to an m4a upload.
      service.outcomes.add(
        const ChatRequestException(
          'File type audio/mp4 is not allowed',
          statusCode: 400,
        ),
      );

      uploader.start(
        m,
        conversationId: 'conv_1',
        recipientId: null,
        outboxKey: 'conv_1',
      );
      await settle();

      expect(conversions, hasLength(1));
      expect(service.calls, 2);
      expect(service.tempIds, ['temp_voice', 'temp_voice']);
      expect(service.sentParts.first.single, 'voice-4200ms-1.m4a (audio/mp4)');
      expect(service.sentParts.last.single, 'voice-4200ms-1.wav (audio/wav)');
      expect(results.last, isA<AttachmentUploadSucceeded>());
      expect(storage.getPendingMessages('conv_1'), isEmpty);
      // Later recordings go straight to WAV for the rest of this run.
      expect(config.useM4aVoice, isFalse);
      // The m4a original is cleaned up.
      expect(
        File(
          '${root.path}/support/chat_outbox/temp_voice_voice.m4a',
        ).existsSync(),
        isFalse,
      );
    });

    test('no answer to the m4a: converted to WAV and sent again once, '
        'same tempId, after a 60 s wait instead of 3 min', () async {
      final config = Get.find<AppConfigService>();
      config.apply({
        'data': {'voice_m4a': true},
      });

      final m = voiceMessage('temp_voice_silent');
      storage.addPendingMessage('conv_1', m);
      // Every byte sent, the server never answered.
      service.outcomes.add(
        const ChatRequestException(
          'The upload stopped. Check your connection and try again.',
          statusCode: NetworkCaller.uploadNoAnswerStatusCode,
        ),
      );

      uploader.start(
        m,
        conversationId: 'conv_1',
        recipientId: null,
        outboxKey: 'conv_1',
      );
      await settle();

      expect(conversions, hasLength(1));
      expect(service.calls, 2);
      expect(service.tempIds, ['temp_voice_silent', 'temp_voice_silent']);
      expect(service.sentParts.last.single, 'voice-4200ms-1.wav (audio/wav)');
      // The m4a gets the short wait; the WAV gets the usual one.
      expect(service.responseTimeouts, [const Duration(seconds: 60), null]);
      expect(results.last, isA<AttachmentUploadSucceeded>());
      expect(config.useM4aVoice, isFalse);
    });

    test('no answer to a WAV note: no conversion, retried as usual', () async {
      final file = File('${root.path}/support/chat_outbox/temp_wav_voice.wav')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(128, 3));
      final m = ChatMessageModel(
        id: 'temp_wav',
        conversationId: 'conv_1',
        sender: ChatUserModel(id: 'me', name: 'Me'),
        status: 'sending',
        createdAt: DateTime.now().toUtc().toIso8601String(),
        attachments: [
          ChatAttachment(
            url: '',
            type: 'audio',
            originalName: 'voice-4200ms-1.wav',
            mimeType: 'audio/wav',
            size: 128,
            localPath: file.path,
            durationMs: 4200,
          ),
        ],
      );
      storage.addPendingMessage('conv_1', m);
      service.outcomes.add(
        const ChatRequestException(
          'The upload stopped. Check your connection and try again.',
          statusCode: NetworkCaller.uploadNoAnswerStatusCode,
        ),
      );

      uploader.start(
        m,
        conversationId: 'conv_1',
        recipientId: null,
        outboxKey: 'conv_1',
      );
      await settle();

      // Treated as a network hiccup: the same WAV is sent again, unchanged.
      expect(conversions, isEmpty);
      expect(service.calls, 2);
      expect(service.tempIds, ['temp_wav', 'temp_wav']);
      expect(service.sentParts.last.single, 'voice-4200ms-1.wav (audio/wav)');
      expect(service.responseTimeouts, [null, null]);
      expect(results.last, isA<AttachmentUploadSucceeded>());
    });

    test('other refusals are not mistaken for an unsupported format', () async {
      final m = voiceMessage('temp_voice_blocked');
      storage.addPendingMessage('conv_1', m);
      service.outcomes.add(
        const ChatRequestException(
          'You cannot message this user',
          statusCode: 403,
        ),
      );

      uploader.start(
        m,
        conversationId: 'conv_1',
        recipientId: null,
        outboxKey: 'conv_1',
      );
      await settle();

      expect(conversions, isEmpty);
      expect(service.calls, 1);
      expect(
        results.whereType<AttachmentUploadFailed>().single.retryable,
        isFalse,
      );
    });

    test('a WAV voice note refused as unsupported is not converted', () async {
      final m = photoMessage('temp_photo_type');
      storage.addPendingMessage('conv_1', m);
      service.outcomes.add(
        const ChatRequestException(
          'File type image/jpeg is not allowed',
          statusCode: 400,
        ),
      );

      uploader.start(
        m,
        conversationId: 'conv_1',
        recipientId: null,
        outboxKey: 'conv_1',
      );
      await settle();

      expect(conversions, isEmpty);
      expect(service.calls, 1);
    });
  });
}
