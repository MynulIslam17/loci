/// Which backend the app talks to, fixed at build time.
///
/// | Build                                   | Backend                     |
/// |-----------------------------------------|-----------------------------|
/// | `flutter run` (debug / profile)         | local server (default)      |
/// | `flutter build ipa` / `appbundle`       | production (release builds) |
/// | any build + `--dart-define=LOCI_ENV=…`  | `local` or `production`     |
///
/// The local server's address defaults to `http://127.0.0.1:6002` (the iOS
/// simulator reaches the Mac directly). Override it for other targets:
///   - Android emulator: `--dart-define=LOCI_LOCAL_ORIGIN=http://10.0.2.2:6002`
///   - Physical phone:   `--dart-define=LOCI_LOCAL_ORIGIN=http://<mac-lan-ip>:6002`
///
/// The values can also go in a define file, e.g.
/// `flutter run --dart-define-from-file=api_keys.json --dart-define-from-file=env/production.json`.
abstract final class AppEnvironment {
  /// True in release builds (same flag Flutter's `kReleaseMode` reads).
  static const bool _isRelease = bool.fromEnvironment('dart.vm.product');

  /// `local` or `production`. Anything else is treated as `local`.
  static const String name = String.fromEnvironment(
    'LOCI_ENV',
    defaultValue: _isRelease ? 'production' : 'local',
  );

  static const bool isProduction = name == 'production';

  static const String productionOrigin = 'https://api.lociapp.io';

  static const String localOrigin = String.fromEnvironment(
    'LOCI_LOCAL_ORIGIN',
    defaultValue: 'http://127.0.0.1:6002',
  );

  /// Scheme + host (+ port) of the backend, without a trailing slash.
  static const String origin = isProduction ? productionOrigin : localOrigin;

  /// REST API root, e.g. `http://127.0.0.1:6002/api/v1`.
  static const String apiBaseUrl = '$origin/api/v1';

  /// Socket.IO server (same host as the API).
  static const String socketUrl = origin;
}
