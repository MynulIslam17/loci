import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/network/network_response.dart';
import 'package:loci/features/my_business/data/models/submit_ad_request_model.dart';
import 'package:loci/features/my_business/data/repositories/my_business_repository.dart';
import 'package:loci/features/my_business/domain/services/my_business_service.dart';
import 'package:loci/features/my_business/presentation/controllers/create_ad_controller.dart';
import 'package:loci/features/subscription/data/models/plan_rejection.dart';

class HeaderNetwork extends NetworkCaller {
  HeaderNetwork({this.reply}) : super(onUnAuthorize: () {}, accessToken: () => '');
  final List<Map<String, String>?> headers = <Map<String, String>?>[];
  final NetworkResponse? reply;

  @override
  Future<NetworkResponse> multipartRequest({
    required String url,
    String method = 'POST',
    Map<String, String>? fields,
    Map<String, File>? files,
    Map<String, List<File>>? multiFiles,
    Map<String, String>? headers,
    bool isFromLogin = false,
    bool isRetry = false,
  }) async {
    this.headers.add(headers);
    if (reply != null) return reply!;
    return NetworkResponse(
      isSuccess: true,
      statusCode: 201,
      body: <String, dynamic>{'message': 'ok', 'creditsCharged': 10},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SubmitAdRequestModel request({String title = 'Grand opening'}) =>
      SubmitAdRequestModel(
        title: title,
        businessId: 'biz-1',
        endDate: DateTime.utc(2026, 12, 31),
        image: File('banner.jpg'),
      );

  test('same submission reuses the key; any edit gets a new one', () {
    final CreateAdController c = CreateAdController(
      MyBusinessService(MyBusinessRepository(HeaderNetwork())),
    );
    final String first = c.idempotencyKeyFor(request());
    expect(c.idempotencyKeyFor(request()), first, reason: 'retry');
    final String edited = c.idempotencyKeyFor(request(title: 'Grand opening!'));
    expect(edited, isNot(first));
    expect(RegExp(r'^[0-9a-f-]{36}$').hasMatch(edited), isTrue);
  });

  test('repository sends the Idempotency-Key header and businessId field', () async {
    final HeaderNetwork network = HeaderNetwork();
    final MyBusinessService service = MyBusinessService(
      MyBusinessRepository(network),
    );
    await service.submitAd(request(), idempotencyKey: 'key-1');
    expect(network.headers.single, <String, String>{'Idempotency-Key': 'key-1'});
    expect(request().toFields()['businessId'], 'biz-1');
  });

  group('plan rejections', () {
    NetworkResponse rejected(String code, String message) => NetworkResponse(
      isSuccess: false,
      statusCode: 403,
      body: <String, dynamic>{'success': false, 'code': code, 'message': 'raw'},
      errorMessage: message,
    );

    for (final String code in <String>[
      'SUBSCRIPTION_REQUIRED',
      'INSUFFICIENT_SPOTLIGHT_CREDITS',
    ]) {
      test('$code → PlanRejectionException with the app message', () async {
        final MyBusinessService service = MyBusinessService(
          MyBusinessRepository(
            HeaderNetwork(reply: rejected(code, 'Insufficient Spotlight credits.')),
          ),
        );
        await expectLater(
          service.submitAd(request(), idempotencyKey: 'k'),
          throwsA(
            isA<PlanRejectionException>()
                .having((e) => e.code, 'code', code)
                .having((e) => e.toString(), 'text', 'Insufficient Spotlight credits.'),
          ),
        );
      });
    }

    test('other failures stay ordinary exceptions', () async {
      final MyBusinessService service = MyBusinessService(
        MyBusinessRepository(
          HeaderNetwork(
            reply: NetworkResponse(
              isSuccess: false,
              statusCode: 400,
              body: <String, dynamic>{'message': 'Bad date'},
              errorMessage: 'Bad date',
            ),
          ),
        ),
      );
      await expectLater(
        service.submitAd(request(), idempotencyKey: 'k'),
        throwsA(isNot(isA<PlanRejectionException>())),
      );
    });
  });

  test('a failed validation never re-shows the previous server error', () async {
    final CreateAdController c = CreateAdController(
      MyBusinessService(MyBusinessRepository(HeaderNetwork())),
    );
    c.errorMessage.value = 'Insufficient Spotlight credits.';
    expect(await c.submit(), isFalse); // no form → validation fails
    expect(c.errorMessage.value, isNull);
  });
}
