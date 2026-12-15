import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:loci/core/network/network_caller.dart';

void main() {
  const notFound = '{"success":false,"message":"User not found"}';

  Future<int> unauthorizeCalls({
    required String url,
    required int status,
    String token = 'token',
    String body = notFound,
  }) async {
    var calls = 0;
    final caller = NetworkCaller(
      onUnAuthorize: () => calls++,
      accessToken: () => token,
    );
    await http.runWithClient(
      () => caller.getRequest(url: url),
      () => MockClient((_) async => http.Response(body, status)),
    );
    return calls;
  }

  test('404 from /auth/me signs the user out', () async {
    expect(
      await unauthorizeCalls(
        url: 'https://api.lociapp.io/api/v1/auth/me',
        status: 404,
      ),
      1,
    );
  });

  test('404 from another endpoint does not sign out', () async {
    expect(
      await unauthorizeCalls(
        url: 'https://api.lociapp.io/api/v1/questions/abc',
        status: 404,
      ),
      0,
    );
  });

  test('404 from /auth/me without a token does not sign out', () async {
    expect(
      await unauthorizeCalls(
        url: 'https://api.lociapp.io/api/v1/auth/me',
        status: 404,
        token: '',
      ),
      0,
    );
  });

  test('server error from /auth/me does not sign out', () async {
    expect(
      await unauthorizeCalls(
        url: 'https://api.lociapp.io/api/v1/auth/me',
        status: 500,
      ),
      0,
    );
  });

  test('gateway 404 (not the API) from /auth/me does not sign out', () async {
    expect(
      await unauthorizeCalls(
        url: 'https://api.lociapp.io/api/v1/auth/me',
        status: 404,
        body: '<html>404 Not Found</html>',
      ),
      0,
    );
  });
}
