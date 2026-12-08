import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:loci/core/services/launch_channel.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/community/data/community_api_exception.dart';
import 'package:loci/features/community/domain/community_qr_code.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/all_community_controller.dart';
import 'package:loci/routes/app_routes.dart';

/// Opens community join links: `https://lociapp.io/c/<code>` (from the
/// phone camera, once the domain is linked to the app) and `loci://c/<code>`.
///
/// A link never joins on its own: the user is asked first. A link opened
/// while signed out (or before the app has started) waits until the user is
/// on the home screen.
class CommunityLinkHandler {
  CommunityLinkHandler._();

  static final CommunityLinkHandler instance = CommunityLinkHandler._();

  StreamSubscription<Uri>? _links;
  String? _pendingCode;
  String? _lastCode;
  DateTime? _lastCodeAt;
  bool _homeReady = false;
  bool _asking = false;

  /// The code waiting to be offered (for tests and debugging).
  String? get pendingCode => _pendingCode;

  /// Listens for links, including the one that opened the app.
  void start() {
    if (_links != null) return;
    _links = AppLinks().uriLinkStream.listen(
      handleLink,
      onError: (Object e) => debugPrint('[links] $e'),
    );
    // On iOS app_links misses the link that started the app (it reaches the
    // scene delegate before plugins exist), so the join dialog never showed
    // after a cold start. The scene delegate keeps it for us.
    unawaited(
      LaunchChannel.takeLaunchLink().then((uri) {
        if (uri != null) handleLink(uri);
      }),
    );
  }

  /// Remembers the join code in [uri] (other links are ignored) and offers it
  /// as soon as the user can join.
  void handleLink(Uri uri) {
    final code = communityJoinCodeFromLink(uri);
    if (code == null) return;
    // The same launch link can arrive from both app_links and the scene
    // delegate; ask once.
    final now = DateTime.now();
    if (code == _lastCode &&
        _lastCodeAt != null &&
        now.difference(_lastCodeAt!) < const Duration(seconds: 10)) {
      return;
    }
    _lastCode = code;
    _lastCodeAt = now;
    _pendingCode = code;
    _offerPending();
  }

  /// Called on every route change (`GetMaterialApp.routingCallback`).
  void onRoute(String? route) {
    if (route == AppRoutes.bottomNav) {
      _homeReady = true;
      _offerPending();
    } else if (route == AppRoutes.login || route == AppRoutes.splash) {
      _homeReady = false;
    }
    if (route == AppRoutes.onBoarding || route == AppRoutes.login) {
      unawaited(checkDeferredInvite());
    }
  }

  static const _deferredInviteCheckedKey = 'deferred_invite_checked';

  /// Someone without the app scans a community QR code, gets the invitation
  /// page, taps the store button (which copies the invite link) and installs
  /// Loci. On the first signed-out screen after that, this finds the invite on
  /// the clipboard and offers to join once they have signed in.
  ///
  /// Runs once per install. Signed-in users never reach it (they skip the
  /// sign-in screens), so updating the app shows them nothing.
  Future<void> checkDeferredInvite({
    Future<bool> Function()? firstTime,
    Future<bool> Function()? mayHaveLink,
    Future<String?> Function()? readClipboard,
  }) async {
    if (!await (firstTime ?? _firstDeferredInviteCheck)()) return;

    if (!await (mayHaveLink ?? LaunchChannel.clipboardMayHaveLink)()) return;
    final text = await (readClipboard ?? _readClipboard)();
    final uri = text == null ? null : Uri.tryParse(text.trim());
    if (uri == null || communityJoinCodeFromLink(uri) == null) return;
    debugPrint('[links] invite found on the clipboard after install');
    handleLink(uri);
  }

  /// True only the first time it is called on this install.
  static Future<bool> _firstDeferredInviteCheck() async {
    final box = GetStorage();
    if (box.read<bool>(_deferredInviteCheckedKey) == true) return false;
    await box.write(_deferredInviteCheckedKey, true);
    return true;
  }

  static Future<String?> _readClipboard() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text;

  bool get _signedIn =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().isLoggedIn;

  Future<void> _offerPending() async {
    final code = _pendingCode;
    if (code == null || _asking || !_homeReady || !_signedIn) return;
    _asking = true;
    // Let the home screen finish building before showing a dialog on it.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    try {
      final join = await Get.dialog<bool>(
        AlertDialog(
          title: const Text('Join community?'),
          content: const Text(
            'You opened a Loci community invite. Join this community to see '
            'its posts, polls and offers?',
          ),
          actions: [
            TextButton(
              onPressed: () => Get.back(result: false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Get.back(result: true),
              child: const Text('Join'),
            ),
          ],
        ),
      );
      if (_pendingCode == code) _pendingCode = null;
      if (join == true) await _join(code);
    } finally {
      _asking = false;
    }
    // Another link may have arrived while the dialog was open.
    if (_pendingCode != null) unawaited(_offerPending());
  }

  Future<void> _join(String code) async {
    try {
      final message = await Get.find<CommunityService>().joinCommunity(
        qrCode: code,
      );
      if (Get.isRegistered<AllCommunityController>()) {
        Get.find<AllCommunityController>().refreshCommunities();
      }
      SnackbarService.success(message);
    } catch (e) {
      final message = e.toString().replaceFirst('Exception: ', '');
      if (CommunityApiException.codeOf(e) == CommunityErrorCode.alreadyJoined) {
        SnackbarService.info(message);
      } else {
        SnackbarService.error(message);
      }
    }
  }
}
