import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_url.dart';
import 'package:loci/core/network/network_caller.dart';

/// Feature flags the server can turn on without an app release
/// (`GET /config`).
///
/// Every flag is off unless the latest answer explicitly says `true`: a
/// missing endpoint, an error, no network or an unexpected value all keep the
/// safe default. Refreshed at launch and when the app comes back to the
/// foreground (at most every [_minInterval]).
class AppConfigService extends GetxService with WidgetsBindingObserver {
  AppConfigService(this._network);

  final NetworkCaller _network;

  static const Duration _minInterval = Duration(minutes: 15);

  /// Record voice notes as m4a (AAC) instead of WAV — about 8x smaller.
  /// Turn on only once the server accepts `audio/mp4`.
  final RxBool voiceM4a = false.obs;

  /// Set when the server refused an m4a upload: WAV for the rest of this run,
  /// whatever the flag says.
  bool _voiceM4aRefused = false;

  DateTime? _lastFetch;
  Future<void>? _inFlight;

  /// Null-safe accessor for code that may run before DI (tests, early boot).
  static AppConfigService? get maybe => Get.isRegistered<AppConfigService>()
      ? Get.find<AppConfigService>()
      : null;

  /// Developer testing only (`--dart-define=FORCE_VOICE_M4A=true`): record
  /// m4a whatever the server says, to exercise the WAV fallback against a
  /// server that refuses m4a. Never set in store builds.
  static const bool _forceVoiceM4a = bool.fromEnvironment('FORCE_VOICE_M4A');

  /// Whether the next voice note should be m4a.
  bool get useM4aVoice =>
      (voiceM4a.value || _forceVoiceM4a) && !_voiceM4aRefused;

  /// The server rejected an m4a voice note as unsupported.
  void markVoiceM4aRefused() => _voiceM4aRefused = true;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    unawaited(refresh());
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  /// Fetches the flags; [force] ignores the minimum interval.
  Future<void> refresh({bool force = false}) {
    final last = _lastFetch;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < _minInterval) {
      return Future.value();
    }
    return _inFlight ??= _fetch().whenComplete(() => _inFlight = null);
  }

  Future<void> _fetch() async {
    try {
      final res = await _network.getRequest(url: AppUrl.appConfig);
      _lastFetch = DateTime.now();
      if (!res.isSuccess || res.body == null) {
        apply(null);
        return;
      }
      apply(res.body);
    } catch (_) {
      apply(null);
    }
  }

  /// Reads the flags from a `/config` body (`{data: {...}}` or flat).
  /// Anything but a literal `true` means off.
  @visibleForTesting
  void apply(Map<String, dynamic>? body) {
    final data = body?['data'];
    final flags = data is Map ? data : (body ?? const {});
    voiceM4a.value = flags['voice_m4a'] == true;
  }
}
