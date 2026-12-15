import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/network/network_response.dart';
import 'package:loci/features/subscription/data/models/verify_result.dart';
import 'package:loci/features/subscription/data/repositories/subscription_repository.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_controller.dart';

/// Answers GET by URL; records every call.
class _RoutedNetwork extends NetworkCaller {
  _RoutedNetwork(this.routes)
    : super(onUnAuthorize: () {}, accessToken: () => 'token');

  final Map<String, NetworkResponse> routes;
  final List<String> calls = <String>[];
  NetworkResponse post = NetworkResponse(isSuccess: true, statusCode: 200);

  NetworkResponse _answer(String url, Map<String, dynamic>? query) {
    final String key = query == null || query.isEmpty
        ? url
        : '$url?${Uri(queryParameters: query.map((k, v) => MapEntry(k, '$v'))).query}';
    calls.add(key);
    for (final MapEntry<String, NetworkResponse> r in routes.entries) {
      if (key.endsWith(r.key)) return r.value;
    }
    return NetworkResponse(isSuccess: false, statusCode: 404);
  }

  @override
  Future<NetworkResponse> getRequest({
    required String url,
    Map<String, dynamic>? queryParams,
    bool isRetry = false,
  }) async => _answer(url, queryParams);

  @override
  Future<NetworkResponse> postRequest({
    required String url,
    Map<String, dynamic>? body,
    bool isFromLogin = false,
    String? overrideToken,
    bool isRetry = false,
  }) async => post;
}

NetworkResponse _ok(Object? data) => NetworkResponse(
  isSuccess: true,
  statusCode: 200,
  body: <String, dynamic>{'success': true, 'data': data},
);

void main() {
  group('GET /subscriptions/me', () {
    test('asks the account endpoint, without a businessId', () async {
      final net = _RoutedNetwork({
        '/subscriptions/me': _ok(<String, dynamic>{'planId': 'yearly'}),
      });
      final body = await SubscriptionRepository(net).getMySubscription('b1');
      expect((body!['data'] as Map)['planId'], 'yearly');
      expect(net.calls, hasLength(1));
      expect(net.calls.single, endsWith('/subscriptions/me'));
    });

    test('an older server without /me falls back to /my?businessId', () async {
      final net = _RoutedNetwork({
        '/subscriptions/my?businessId=b1': _ok(<String, dynamic>{
          'planId': 'monthly',
        }),
      });
      final body = await SubscriptionRepository(net).getMySubscription('b1');
      expect((body!['data'] as Map)['planId'], 'monthly');
      expect(net.calls.last, endsWith('/subscriptions/my?businessId=b1'));
    });

    test('a server error still throws (network error is not "free")', () async {
      final net = _RoutedNetwork({
        '/subscriptions/me': NetworkResponse(
          isSuccess: false,
          statusCode: 500,
          errorMessage: 'boom',
        ),
      });
      await expectLater(
        SubscriptionRepository(net).getMySubscription('b1'),
        throwsException,
      );
      expect(net.calls, hasLength(1)); // no fallback on 500
    });
  });

  group('verify rejection reason', () {
    test('is read from the error body', () async {
      final net = _RoutedNetwork(const {})
        ..post = NetworkResponse(
          isSuccess: false,
          statusCode: 409,
          errorCode: 'INVALID_PURCHASE',
          body: <String, dynamic>{
            'success': false,
            'message': 'This purchase is linked to another Loci account.',
            'code': 'INVALID_PURCHASE',
            'reason': 'ACCOUNT_MISMATCH',
          },
        );
      final VerifyResult r = await SubscriptionRepository(
        net,
      ).verify(<String, dynamic>{});
      expect(r.kind, VerifyResultKind.invalid);
      expect(r.reason, PurchaseRejectionReasons.accountMismatch);
    });

    test('absent from older servers', () async {
      final net = _RoutedNetwork(const {})
        ..post = NetworkResponse(
          isSuccess: false,
          statusCode: 400,
          body: <String, dynamic>{'message': 'x', 'code': 'INVALID_PURCHASE'},
        );
      expect(
        (await SubscriptionRepository(net).verify(<String, dynamic>{})).reason,
        isNull,
      );
    });

    test('ACCOUNT_MISMATCH decides; the message is only a fallback', () {
      expect(
        isAccountMismatch(reason: 'ACCOUNT_MISMATCH', message: 'anything'),
        isTrue,
      );
      // A reason that says otherwise wins over words in the message.
      expect(
        isAccountMismatch(
          reason: 'EXPIRED',
          message: 'bought on a different account',
        ),
        isFalse,
      );
      expect(
        isAccountMismatch(
          message: 'This purchase is linked to another Loci account',
        ),
        isTrue,
      );
      expect(
        isAccountMismatch(message: 'This subscription has expired.'),
        isFalse,
      );
    });
  });
}
