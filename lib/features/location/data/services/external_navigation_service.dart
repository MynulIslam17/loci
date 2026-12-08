import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where the user can take the trip from the live navigation screen.
enum NavigationApp {
  /// Loci's own map (route preview, next-turn text, rerouting, arrival).
  inApp,

  /// The Google Maps app.
  googleMaps,

  /// Apple Maps (iOS only).
  appleMaps,

  /// Google Maps in the browser — shown when the Google Maps app isn't
  /// installed. Works on every platform without an app.
  googleMapsWeb,
}

/// Opens the current destination in another navigation app.
///
/// Only the destination is sent: the other app starts from the phone's own
/// live location. Availability checks and launches are local system calls
/// (no API requests). [canOpen], [opener] and [platform] can be replaced
/// in tests.
class ExternalNavigationService {
  ExternalNavigationService({
    Future<bool> Function(Uri uri)? canOpen,
    Future<bool> Function(Uri uri)? opener,
    TargetPlatform? platform,
  }) : _canLaunch = canOpen ?? canLaunchUrl,
       _launch =
           opener ??
           ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication)),
       _platform = platform;

  final Future<bool> Function(Uri uri) _canLaunch;
  final Future<bool> Function(Uri uri) _launch;
  final TargetPlatform? _platform;

  TargetPlatform get _os => _platform ?? defaultTargetPlatform;
  bool get _isIOS => _os == TargetPlatform.iOS;
  bool get _isAndroid => _os == TargetPlatform.android;

  // Probe links. The schemes are already declared in Info.plist
  // (LSApplicationQueriesSchemes) and AndroidManifest (<queries>).
  static final Uri _googleMapsIOSProbe = Uri.parse('comgooglemaps://');
  static final Uri _googleMapsAndroidProbe = Uri.parse(
    'google.navigation:q=0,0',
  );
  static final Uri _appleMapsProbe = Uri.parse('maps://');

  /// Options to offer, in display order. [NavigationApp.inApp] is always
  /// first; the browser is offered only when the Google Maps app is not.
  Future<List<NavigationApp>> availableApps() async {
    final bool hasGoogleMaps = await _safeCanLaunch(
      _isIOS
          ? _googleMapsIOSProbe
          : _isAndroid
          ? _googleMapsAndroidProbe
          : null,
    );
    final bool hasAppleMaps = _isIOS && await _safeCanLaunch(_appleMapsProbe);
    return [
      NavigationApp.inApp,
      if (hasGoogleMaps) NavigationApp.googleMaps,
      if (hasAppleMaps) NavigationApp.appleMaps,
      if (!hasGoogleMaps) NavigationApp.googleMapsWeb,
    ];
  }

  /// Whether [app] has no two-wheeler mode, so Ride opens as driving.
  /// Google Maps on Android supports two-wheeler; the iOS app, the web link
  /// and Apple Maps do not.
  bool ridesAsDriving(NavigationApp app, String travelMode) {
    if (travelMode != 'twoWheeler') return false;
    return switch (app) {
      NavigationApp.inApp => false,
      NavigationApp.googleMaps => !_isAndroid,
      NavigationApp.appleMaps || NavigationApp.googleMapsWeb => true,
    };
  }

  /// The link that opens [app] with directions to the destination, or null
  /// for [NavigationApp.inApp].
  Uri? directionsUri(
    NavigationApp app, {
    required double latitude,
    required double longitude,
    required String travelMode,
  }) {
    final String destination = '$latitude,$longitude';
    final bool walking = travelMode == 'walking';
    switch (app) {
      case NavigationApp.inApp:
        return null;
      case NavigationApp.googleMaps:
        if (_isAndroid) {
          // w = walking, l = two-wheeler.
          return Uri.parse(
            'google.navigation:q=$destination&mode=${walking ? 'w' : 'l'}',
          );
        }
        return Uri.parse(
          'comgooglemaps://?daddr=$destination'
          '&directionsmode=${walking ? 'walking' : 'driving'}',
        );
      case NavigationApp.appleMaps:
        // w = walking, d = driving.
        return Uri.parse(
          'maps://?daddr=$destination&dirflg=${walking ? 'w' : 'd'}',
        );
      case NavigationApp.googleMapsWeb:
        return Uri.https('www.google.com', '/maps/dir/', {
          'api': '1',
          'destination': destination,
          'travelmode': walking ? 'walking' : 'driving',
        });
    }
  }

  /// Opens [app]. If the Google Maps app won't open, falls back to Google
  /// Maps in the browser. Returns false when nothing could be opened (the
  /// caller keeps the user on the in-app map).
  Future<bool> open(
    NavigationApp app, {
    required double latitude,
    required double longitude,
    required String travelMode,
  }) async {
    final Uri? uri = directionsUri(
      app,
      latitude: latitude,
      longitude: longitude,
      travelMode: travelMode,
    );
    if (uri == null) return false;
    if (await _safeLaunch(uri)) return true;
    if (app == NavigationApp.googleMaps) {
      return _safeLaunch(
        directionsUri(
          NavigationApp.googleMapsWeb,
          latitude: latitude,
          longitude: longitude,
          travelMode: travelMode,
        )!,
      );
    }
    return false;
  }

  Future<bool> _safeCanLaunch(Uri? uri) async {
    if (uri == null) return false;
    try {
      return await _canLaunch(uri);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _safeLaunch(Uri uri) async {
    try {
      return await _launch(uri);
    } catch (_) {
      return false;
    }
  }
}
