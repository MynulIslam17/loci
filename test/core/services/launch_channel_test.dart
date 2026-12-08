import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/services/launch_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('loci/launch');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  // What the native side holds; each value is handed out once, like
  // AppDelegate.swift does.
  String? link;
  Map<String, Object?>? notification;

  setUp(() {
    link = null;
    notification = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'takeLaunchLink':
          final v = link;
          link = null;
          return v;
        case 'takeLaunchNotification':
          final v = notification;
          notification = null;
          return v;
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('iOS: the link that started the app is handed out once', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    link = 'loci://c/COMMUNITY-TECHFIX-1';

    expect(
      await LaunchChannel.takeLaunchLink(),
      Uri.parse('loci://c/COMMUNITY-TECHFIX-1'),
    );
    expect(await LaunchChannel.takeLaunchLink(), isNull);
  });

  test('iOS: the tapped notification data comes back with its type', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    notification = {
      'type': 'route_cancelled',
      'entityId': '6b1123e36a0ca5f1ad6665cf',
      'gcm.message_id': '123',
    };

    final data = await LaunchChannel.takeLaunchNotification();
    expect(data?['type'], 'route_cancelled');
    expect(data?['entityId'], '6b1123e36a0ca5f1ad6665cf');
    expect(await LaunchChannel.takeLaunchNotification(), isNull);
  });

  test('other platforms never ask the native side', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    link = 'loci://c/COMMUNITY-X';
    notification = {'type': 'route_cancelled'};

    expect(await LaunchChannel.takeLaunchLink(), isNull);
    expect(await LaunchChannel.takeLaunchNotification(), isNull);
    expect(link, isNotNull, reason: 'the channel was not called');
  });
}
