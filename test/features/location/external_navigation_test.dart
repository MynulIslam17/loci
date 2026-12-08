import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/features/location/data/services/external_navigation_service.dart';
import 'package:loci/features/location/presentation/controllers/live_navigation_controller.dart';
import 'package:loci/features/location/presentation/widgets/navigation_app_sheet.dart';

/// Fake system: which links "open", and what was launched.
class _FakeSystem {
  _FakeSystem({this.installed = const {}, this.failing = const {}});

  final Set<String> installed;
  final Set<String> failing;
  final List<Uri> launched = [];

  Future<bool> canOpen(Uri uri) async => installed.contains(uri.scheme);

  Future<bool> open(Uri uri) async {
    launched.add(uri);
    return !failing.contains(uri.scheme);
  }

  ExternalNavigationService service(TargetPlatform platform) =>
      ExternalNavigationService(
        canOpen: canOpen,
        opener: open,
        platform: platform,
      );
}

const double _lat = 23.794798;
const double _lng = 90.4142694;

void main() {
  group('options per platform', () {
    test(
      'iOS with Google Maps installed: Loci, Google Maps, Apple Maps',
      () async {
        final apps = await _FakeSystem(
          installed: {'comgooglemaps', 'maps'},
        ).service(TargetPlatform.iOS).availableApps();
        expect(apps, [
          NavigationApp.inApp,
          NavigationApp.googleMaps,
          NavigationApp.appleMaps,
        ]);
      },
    );

    test('iOS without Google Maps: browser replaces the app', () async {
      final apps = await _FakeSystem(
        installed: {'maps'},
      ).service(TargetPlatform.iOS).availableApps();
      expect(apps, [
        NavigationApp.inApp,
        NavigationApp.appleMaps,
        NavigationApp.googleMapsWeb,
      ]);
    });

    test('Android never offers Apple Maps', () async {
      final apps = await _FakeSystem(
        installed: {'google.navigation', 'maps'},
      ).service(TargetPlatform.android).availableApps();
      expect(apps, [NavigationApp.inApp, NavigationApp.googleMaps]);
    });

    test('nothing installed: Loci first, browser as the fallback', () async {
      final apps = await _FakeSystem()
          .service(TargetPlatform.android)
          .availableApps();
      expect(apps, [NavigationApp.inApp, NavigationApp.googleMapsWeb]);
    });

    test('a failing availability check is treated as not installed', () async {
      final service = ExternalNavigationService(
        canOpen: (_) async => throw Exception('platform error'),
        opener: (_) async => true,
        platform: TargetPlatform.iOS,
      );
      expect(await service.availableApps(), [
        NavigationApp.inApp,
        NavigationApp.googleMapsWeb,
      ]);
    });
  });

  group('links carry destination and travel mode', () {
    String link(TargetPlatform platform, NavigationApp app, String mode) =>
        _FakeSystem()
            .service(platform)
            .directionsUri(
              app,
              latitude: _lat,
              longitude: _lng,
              travelMode: mode,
            )
            .toString();

    test('Google Maps on Android: walking and two-wheeler', () {
      expect(
        link(TargetPlatform.android, NavigationApp.googleMaps, 'walking'),
        'google.navigation:q=$_lat,$_lng&mode=w',
      );
      expect(
        link(TargetPlatform.android, NavigationApp.googleMaps, 'twoWheeler'),
        'google.navigation:q=$_lat,$_lng&mode=l',
      );
    });

    test('Google Maps on iOS: ride falls back to driving', () {
      expect(
        link(TargetPlatform.iOS, NavigationApp.googleMaps, 'walking'),
        'comgooglemaps://?daddr=$_lat,$_lng&directionsmode=walking',
      );
      expect(
        link(TargetPlatform.iOS, NavigationApp.googleMaps, 'twoWheeler'),
        'comgooglemaps://?daddr=$_lat,$_lng&directionsmode=driving',
      );
    });

    test('Apple Maps: walking / driving flags', () {
      expect(
        link(TargetPlatform.iOS, NavigationApp.appleMaps, 'walking'),
        'maps://?daddr=$_lat,$_lng&dirflg=w',
      );
      expect(
        link(TargetPlatform.iOS, NavigationApp.appleMaps, 'twoWheeler'),
        'maps://?daddr=$_lat,$_lng&dirflg=d',
      );
    });

    test('browser link uses the Maps URLs format', () {
      final uri = Uri.parse(
        link(TargetPlatform.iOS, NavigationApp.googleMapsWeb, 'walking'),
      );
      expect(uri.host, 'www.google.com');
      expect(uri.path, '/maps/dir/');
      expect(uri.queryParameters, {
        'api': '1',
        'destination': '$_lat,$_lng',
        'travelmode': 'walking',
      });
    });

    test('in-app has no link', () {
      expect(
        _FakeSystem()
            .service(TargetPlatform.iOS)
            .directionsUri(
              NavigationApp.inApp,
              latitude: _lat,
              longitude: _lng,
              travelMode: 'walking',
            ),
        isNull,
      );
    });
  });

  group('ride falls back to driving where two-wheeler is unsupported', () {
    test('per app and platform', () {
      final ios = _FakeSystem().service(TargetPlatform.iOS);
      final android = _FakeSystem().service(TargetPlatform.android);
      expect(ios.ridesAsDriving(NavigationApp.googleMaps, 'twoWheeler'), true);
      expect(ios.ridesAsDriving(NavigationApp.appleMaps, 'twoWheeler'), true);
      expect(
        ios.ridesAsDriving(NavigationApp.googleMapsWeb, 'twoWheeler'),
        true,
      );
      expect(
        android.ridesAsDriving(NavigationApp.googleMaps, 'twoWheeler'),
        false,
      );
      expect(ios.ridesAsDriving(NavigationApp.inApp, 'twoWheeler'), false);
      expect(ios.ridesAsDriving(NavigationApp.appleMaps, 'walking'), false);
    });
  });

  group('opening', () {
    test('Google Maps app failing falls back to the browser', () async {
      final system = _FakeSystem(failing: {'comgooglemaps'});
      final opened = await system
          .service(TargetPlatform.iOS)
          .open(
            NavigationApp.googleMaps,
            latitude: _lat,
            longitude: _lng,
            travelMode: 'walking',
          );
      expect(opened, isTrue);
      expect(system.launched.map((u) => u.scheme), ['comgooglemaps', 'https']);
    });

    test('Apple Maps failing reports false (user stays in Loci)', () async {
      final system = _FakeSystem(failing: {'maps'});
      final opened = await system
          .service(TargetPlatform.iOS)
          .open(
            NavigationApp.appleMaps,
            latitude: _lat,
            longitude: _lng,
            travelMode: 'walking',
          );
      expect(opened, isFalse);
      expect(system.launched, hasLength(1));
    });

    test('a launcher exception is handled', () async {
      final service = ExternalNavigationService(
        canOpen: (_) async => true,
        opener: (_) async => throw Exception('no activity'),
        platform: TargetPlatform.iOS,
      );
      expect(
        await service.open(
          NavigationApp.appleMaps,
          latitude: _lat,
          longitude: _lng,
          travelMode: 'walking',
        ),
        isFalse,
      );
    });
  });

  group('sheet', () {
    Future<void> pumpSheet(
      WidgetTester tester, {
      required List<NavigationApp> apps,
      bool Function(NavigationApp)? ridesAsDriving,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NavigationAppSheet(
              apps: apps,
              destinationTitle: 'Gulshan, Dhaka',
              ridesAsDriving: ridesAsDriving ?? (_) => false,
            ),
          ),
        ),
      );
    }

    testWidgets('lists the given options with Loci first', (tester) async {
      await pumpSheet(
        tester,
        apps: [
          NavigationApp.inApp,
          NavigationApp.googleMaps,
          NavigationApp.appleMaps,
        ],
      );
      expect(find.text('Navigate with'), findsOneWidget);
      expect(find.text('Gulshan, Dhaka'), findsOneWidget);
      final loci = tester.getTopLeft(find.text('Continue in Loci'));
      final google = tester.getTopLeft(find.text('Google Maps'));
      final apple = tester.getTopLeft(find.text('Apple Maps'));
      expect(loci.dy, lessThan(google.dy));
      expect(google.dy, lessThan(apple.dy));
      expect(find.text('Google Maps in browser'), findsNothing);
      expect(find.text('Ride opens as driving directions'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('marks options where Ride opens as driving', (tester) async {
      await pumpSheet(
        tester,
        apps: [NavigationApp.inApp, NavigationApp.googleMapsWeb],
        ridesAsDriving: (app) => app == NavigationApp.googleMapsWeb,
      );
      expect(find.text('Ride opens as driving directions'), findsOneWidget);
    });
  });

  group('chooser flow', () {
    late LiveNavigationController controller;

    setUp(() {
      Get.testMode = true;
      controller = Get.put(LiveNavigationController());
    });
    tearDown(Get.reset);

    Future<void> openChooser(
      WidgetTester tester,
      ExternalNavigationService service,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showNavigationAppChooser(
                  context,
                  controller,
                  service: service,
                ),
                child: const Text('Start'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
    }

    testWidgets('choosing Google Maps launches it with the destination', (
      tester,
    ) async {
      final system = _FakeSystem(installed: {'comgooglemaps', 'maps'});
      await openChooser(tester, system.service(TargetPlatform.iOS));
      await tester.tap(find.text('Google Maps'));
      await tester.pumpAndSettle();
      expect(system.launched, hasLength(1));
      expect(system.launched.single.scheme, 'comgooglemaps');
      expect(controller.isNavigating.value, isFalse);
    });

    testWidgets('Continue in Loci launches nothing external', (tester) async {
      final system = _FakeSystem(installed: {'comgooglemaps', 'maps'});
      await openChooser(tester, system.service(TargetPlatform.iOS));
      await tester.tap(find.text('Continue in Loci'));
      await tester.pumpAndSettle();
      expect(system.launched, isEmpty);
      expect(find.text('Navigate with'), findsNothing);
    });

    testWidgets('dismissing the sheet does nothing', (tester) async {
      final system = _FakeSystem(installed: {'comgooglemaps', 'maps'});
      await openChooser(tester, system.service(TargetPlatform.iOS));
      expect(find.text('Navigate with'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.text('Navigate with'), findsNothing);
      expect(system.launched, isEmpty);
      expect(controller.isNavigating.value, isFalse);
    });
  });
}
