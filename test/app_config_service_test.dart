import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/services/app_config/app_config_service.dart';
import 'package:loci/features/chat/data/repositories/chat_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppConfigService make() => AppConfigService(
    NetworkCaller(onUnAuthorize: () {}, accessToken: () => ''),
  );

  group('voice_m4a flag', () {
    test('off by default', () {
      expect(make().useM4aVoice, isFalse);
    });

    test('on only for a literal true', () {
      final c = make();
      c.apply({
        'data': {'voice_m4a': true},
      });
      expect(c.useM4aVoice, isTrue);

      for (final value in ['true', 1, null, false, 'yes']) {
        c.apply({
          'data': {'voice_m4a': value},
        });
        expect(c.useM4aVoice, isFalse, reason: 'value: $value');
      }
    });

    test('a flat body works too', () {
      final c = make()..apply({'voice_m4a': true});
      expect(c.useM4aVoice, isTrue);
    });

    test('missing endpoint or failed request means WAV', () {
      final c = make()
        ..apply({
          'data': {'voice_m4a': true},
        });
      c.apply(null);
      expect(c.useM4aVoice, isFalse);
    });

    test('a refused m4a upload keeps WAV even if the flag says m4a', () {
      final c = make()
        ..apply({
          'data': {'voice_m4a': true},
        });
      c.markVoiceM4aRefused();
      expect(c.useM4aVoice, isFalse);
    });
  });

  group('ChatRequestException.isUnsupportedFileType', () {
    bool unsupported(String msg, int code, [String? errorCode]) =>
        ChatRequestException(
          msg,
          statusCode: code,
          code: errorCode,
        ).isUnsupportedFileType;

    test("today's upload filter answer", () {
      expect(unsupported('File type audio/mp4 is not allowed', 400), isTrue);
    });

    test('415 and the planned error code', () {
      expect(unsupported('Unsupported Media Type', 415), isTrue);
      expect(unsupported('Nope', 400, 'UNSUPPORTED_FILE_TYPE'), isTrue);
    });

    test('other refusals are not format problems', () {
      expect(unsupported('You cannot message this user', 403), isFalse);
      expect(unsupported('Content is required', 400), isFalse);
      expect(unsupported('File too large', 413), isFalse);
      expect(unsupported('File type audio/mp4 is not allowed', 500), isFalse);
    });
  });
}
