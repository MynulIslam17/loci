import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/subscription/presentation/widgets/subscription_legal_footer.dart';

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  test('Terms of Use is Apple\'s standard EULA on iOS, Loci terms on Android', () {
    expect(
      termsOfUseUri(isIOS: true).toString(),
      'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/',
    );
    expect(termsOfUseUri(isIOS: false).toString(), 'https://lociapp.io/terms');
    expect(lociPrivacyUri.toString(), 'https://lociapp.io/privacy');
  });

  test('auto-renew disclosure names the right store and the 24-hour rule', () {
    final String ios = autoRenewDisclosure(isIOS: true);
    expect(ios, contains('Apple ID'));
    expect(ios, contains('renews automatically'));
    expect(ios, contains('24 hours'));
    expect(ios, contains('App Store account settings'));

    final String android = autoRenewDisclosure(isIOS: false);
    expect(android, contains('Google Play account'));
    expect(android, isNot(contains('Apple')));
  });

  Future<List<Uri>> pumpFooter(WidgetTester tester, {required bool isIOS}) async {
    final List<Uri> opened = <Uri>[];
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SubscriptionLegalFooter(
            isIOS: isIOS,
            openUrl: (Uri uri) async {
              opened.add(uri);
              return true;
            },
          ),
        ),
      ),
    );
    return opened;
  }

  testWidgets('iOS footer shows the disclosure and opens EULA and privacy', (
    tester,
  ) async {
    final List<Uri> opened = await pumpFooter(tester, isIOS: true);

    expect(find.text(autoRenewDisclosure(isIOS: true)), findsOneWidget);
    await tester.tap(find.text('Terms of Use (EULA)'));
    await tester.tap(find.text('Privacy Policy'));
    await tester.pump();

    expect(opened, <Uri>[appleStandardEulaUri, lociPrivacyUri]);
  });

  testWidgets('Android footer links Loci terms', (tester) async {
    final List<Uri> opened = await pumpFooter(tester, isIOS: false);

    expect(find.text('Terms of Use (EULA)'), findsNothing);
    await tester.tap(find.text('Terms of Use'));
    await tester.pump();

    expect(opened, <Uri>[lociTermsUri]);
  });
}
