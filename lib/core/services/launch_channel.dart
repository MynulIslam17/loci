import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What started the app on iOS, read from the native side once.
///
/// With the UIScene lifecycle iOS hands the link or notification tap that
/// started the app to the scene delegate before plugins are registered, so
/// `app_links` and `firebase_messaging` report nothing for a cold start. The
/// scene delegate keeps both and this channel hands each out once
/// (`ios/Runner/AppDelegate.swift`). Elsewhere it returns null.
class LaunchChannel {
  LaunchChannel._();

  static const MethodChannel _channel = MethodChannel('loci/launch');

  /// The link that started the app, if any. Returns it only once.
  static Future<Uri?> takeLaunchLink() async {
    final link = await _take<String>('takeLaunchLink');
    return link == null ? null : Uri.tryParse(link);
  }

  /// The data of the notification whose tap started the app, if any. Returns
  /// it only once.
  static Future<Map<String, dynamic>?> takeLaunchNotification() async {
    final data = await _take<Map<Object?, Object?>>('takeLaunchNotification');
    if (data == null) return null;
    return {
      for (final e in data.entries)
        if (e.key is String) e.key! as String: e.value,
    };
  }

  /// Whether the clipboard may hold a link, asked without reading it.
  ///
  /// On iOS reading the clipboard shows an "Allow Paste" prompt, so the app
  /// asks iOS first and reads only when a web link is there. Other platforms
  /// have no prompt: always true.
  static Future<bool> clipboardMayHaveLink() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return true;
    return await _take<bool>('pasteboardHasWebURL') ?? false;
  }

  static Future<T?> _take<T>(String method) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return null;
    try {
      return await _channel.invokeMethod<T>(method);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('[launch] $method failed: $e');
      return null;
    }
  }
}
