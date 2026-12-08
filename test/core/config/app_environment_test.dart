import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/config/app_environment.dart';
import 'package:loci/core/constants/app_url.dart';

/// Tests run without defines, so they see the default: the live backend.
void main() {
  test('builds default to the production server', () {
    expect(AppEnvironment.name, 'production');
    expect(AppEnvironment.isProduction, isTrue);
    expect(AppEnvironment.apiBaseUrl, 'https://api.lociapp.io/api/v1');
    expect(AppEnvironment.socketUrl, 'https://api.lociapp.io');
  });

  test('every API URL is built on the selected environment', () {
    expect(AppUrl.baseUrl, AppEnvironment.apiBaseUrl);
    expect(AppUrl.socketUrl, AppEnvironment.socketUrl);
    expect(AppUrl.login, startsWith(AppEnvironment.apiBaseUrl));
  });
}
