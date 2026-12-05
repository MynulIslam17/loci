import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/config/app_environment.dart';
import 'package:loci/core/constants/app_url.dart';

/// Tests run as a debug build without defines: the app must point at the
/// local server, never at production.
void main() {
  test('debug builds default to the local server', () {
    expect(AppEnvironment.name, 'local');
    expect(AppEnvironment.isProduction, isFalse);
    expect(AppEnvironment.apiBaseUrl, 'http://127.0.0.1:6002/api/v1');
    expect(AppEnvironment.socketUrl, 'http://127.0.0.1:6002');
  });

  test('every API URL is built on the selected environment', () {
    expect(AppUrl.baseUrl, AppEnvironment.apiBaseUrl);
    expect(AppUrl.socketUrl, AppEnvironment.socketUrl);
    expect(AppUrl.login, startsWith(AppEnvironment.apiBaseUrl));
    expect(AppUrl.login, isNot(contains('lociapp.io')));
  });
}
