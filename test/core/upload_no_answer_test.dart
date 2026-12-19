import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/network/network_caller.dart';

/// A real socket, no TestWidgetsFlutterBinding (it would fake every HTTP
/// call as 400): the server reads the whole upload and never answers.
void main() {
  test('every byte sent, no answer: reported as no-answer, not a stall',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final received = Completer<int>();
    server.listen((req) async {
      var n = 0;
      await for (final chunk in req) {
        n += chunk.length;
      }
      received.complete(n);
      // ...and never respond.
    });
    final dir = await Directory.systemTemp.createTemp('upload_no_answer');
    final file = File('${dir.path}/voice.m4a')
      ..writeAsBytesSync(List.filled(4096, 7));

    final caller = NetworkCaller(onUnAuthorize: () {}, accessToken: () => '');
    final watch = Stopwatch()..start();
    final res = await caller.uploadMultipart(
      url: 'http://127.0.0.1:${server.port}/upload',
      parts: [
        UploadPart(
          field: 'attachments',
          file: file,
          length: 4096,
          filename: 'voice.m4a',
          mimeType: 'audio/mp4',
        ),
      ],
      responseTimeout: const Duration(seconds: 2),
    );
    watch.stop();

    expect(await received.future, greaterThan(4096));
    expect(res.isSuccess, isFalse);
    expect(res.statusCode, NetworkCaller.uploadNoAnswerStatusCode);
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));

    await server.close(force: true);
    await dir.delete(recursive: true);
  });
}
