/// Which backend the app talks to, fixed at build time.
///
/// Every build uses production (`https://api.lociapp.io`) unless
/// `LOCI_ENV=local` is given, e.g. with `--dart-define-from-file=env/local.json`.
///
/// The local server's address defaults to `http://127.0.0.1:6002` (the iOS
/// simulator reaches the Mac directly). Override it for other targets:
///   - Android emulator: `--dart-define=LOCI_LOCAL_ORIGIN=http://10.0.2.2:6002`
///   - Physical phone:   `--dart-define=LOCI_LOCAL_ORIGIN=http://<mac-lan-ip>:6002`
///
/// The values can also go in a define file, e.g.
/// `flutter run --dart-define-from-file=api_keys.json --dart-define-from-file=env/production.json`.
abstract final class AppEnvironment {
  /// `production` (the default) or `local`. Anything else is treated as
  /// `production`.
  static const String name = String.fromEnvironment(
    'LOCI_ENV',
    defaultValue: 'production',
  );

  static const bool isProduction = name != 'local';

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
