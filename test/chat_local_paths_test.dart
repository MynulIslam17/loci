import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:loci/features/chat/domain/services/chat_media_service.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('chat_paths');
    final temp = Directory('${root.path}/new/Library/Caches')
      ..createSync(recursive: true);
    final support = Directory('${root.path}/new/Library/Application Support')
      ..createSync(recursive: true);
    ChatLocalPaths.setRootsForTest(temp: temp.path, support: support.path);
    File('${temp.path}/chat_media/a.jpg')
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
    File('${support.path}/chat_outbox/v.mp4')
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('an existing path is returned as is', () {
    final p = '${root.path}/new/Library/Caches/chat_media/a.jpg';
    expect(ChatLocalPaths.resolve(p), p);
  });

  test('a cache path from the old app folder is re-rooted', () {
    expect(
      ChatLocalPaths.resolve('/old-container/Library/Caches/chat_media/a.jpg'),
      '${root.path}/new/Library/Caches/chat_media/a.jpg',
    );
  });

  test('an outbox path is re-rooted under application support', () {
    expect(
      ChatLocalPaths.resolve(
        '/old-container/Library/Application Support/chat_outbox/v.mp4',
      ),
      '${root.path}/new/Library/Application Support/chat_outbox/v.mp4',
    );
  });

  test('a file that is gone resolves to null', () {
    expect(
      ChatLocalPaths.resolve('/old/Library/Caches/chat_media/missing.jpg'),
      isNull,
    );
    expect(ChatLocalPaths.resolve('/somewhere/else.jpg'), isNull);
    expect(ChatLocalPaths.resolve(null), isNull);
  });
}
