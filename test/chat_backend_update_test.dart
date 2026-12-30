import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/network/network_response.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';
import 'package:loci/features/push_notification/domain/services/chat_notification_bridge.dart';

/// No TestWidgetsFlutterBinding: it would fake every HTTP call as 400.
void main() {
  ChatAttachment audio(Map<String, dynamic> extra) => ChatAttachment.fromJson({
    'url': 'https://x/a',
    'type': 'audio',
    ...extra,
  });

  group('attachment duration', () {
    test('reads the server field in milliseconds and survives the cache', () {
      final a = audio({'originalName': 'note.m4a', 'duration': 12345});
      expect(
        ChatMediaService.voiceDuration(a),
        const Duration(milliseconds: 12345),
      );
      expect(ChatAttachment.fromJson(a.toJson()).durationMs, 12345);
    });

    test('older messages without it still use the file name', () {
      final a = audio({'originalName': 'voice-4200ms-1.wav'});
      expect(a.durationMs, isNull);
      expect(
        ChatMediaService.voiceDuration(a),
        const Duration(milliseconds: 4200),
      );
    });

    test('the length recorded on this device wins', () {
      expect(audio({'durationMs': 5000, 'duration': 4900}).durationMs, 5000);
    });

    test('null, zero or a wrong type is ignored', () {
      for (final v in [null, 0, -1, '12345', double.nan]) {
        expect(audio({'duration': v}).durationMs, isNull, reason: '$v');
      }
    });
  });

  group('notification text', () {
    String preview(List<String> types, {String? content}) =>
        ChatNotificationBridge.previewFor(
          ChatMessageModel.fromJson({
            '_id': 'm1',
            'conversationId': 'c1',
            'sender': {'_id': 'u1', 'name': 'Alice'},
            'content': content,
            'attachments': [
              for (final t in types) {'url': 'https://x/a', 'type': t},
            ],
          }),
        );

    test('matches the server wording', () {
      expect(preview(['audio']), 'Sent a voice message');
      expect(preview(['image']), 'Sent a photo');
      expect(preview(['video']), 'Sent a video');
      expect(preview(['document']), 'Sent a file');
      expect(preview(['image', 'video', 'image']), 'Sent 3 attachments');
    });

    test('text still comes first', () {
      expect(preview(['image'], content: 'look'), 'look');
      expect(preview([]), 'New message');
    });
  });

  test('413 says whether the file was too large or there were too many',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      await req.drain<void>();
      req.response
        ..statusCode = 413
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'success': false,
            'message': 'x',
            'code': req.uri.queryParameters['code'],
          }),
        );
      await req.response.close();
    });
    final dir = await Directory.systemTemp.createTemp('upload_413');
    final file = File('${dir.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
    final caller = NetworkCaller(onUnAuthorize: () {}, accessToken: () => '');

    Future<NetworkResponse> upload(String code) => caller.uploadMultipart(
      url: 'http://127.0.0.1:${server.port}/upload?code=$code',
      parts: [
        UploadPart(
          field: 'attachments',
          file: file,
          length: 3,
          filename: 'a.jpg',
          mimeType: 'image/jpeg',
        ),
      ],
    );

    final size = await upload('LIMIT_FILE_SIZE');
    expect(size.statusCode, 413);
    expect(size.errorMessage, 'That file is too large to send.');
    final count = await upload('LIMIT_FILE_COUNT');
    expect(count.errorMessage, 'Too many files in one message.');

    await server.close(force: true);
    await dir.delete(recursive: true);
  });
}
