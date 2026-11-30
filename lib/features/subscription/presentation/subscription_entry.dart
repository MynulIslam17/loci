import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_status_controller.dart';
import 'package:loci/routes/app_routes.dart';
import 'package:loci/shared/widgets/confirm_dialog.dart';

/// Where the Subscription entry leads: always the plans screen, for Free and
/// paid users alike. It highlights the current plan, and subscribers reach
/// "My Subscription" (credits, billing, manage) from its "Manage" link. If
/// the status couldn't be loaded, the plans screen shows a retry and keeps
/// purchases disabled until the current plan is known.
String subscriptionRouteFor(SubscriptionStatusController? status) =>
    AppRoutes.subscription;

/// Subscription is shown to everyone but only business owners (and admins)
/// can use it — members see it locked until a business claim is approved.
bool subscriptionLocked(AuthController auth) => !auth.canAccessSubscription;

/// Badge next to the drawer's Subscription entry.
enum SubscriptionBadge {
  /// Member: the existing lock icon.
  locked,

  /// Owner with no paid plan (server says Free).
  upgrade,

  /// Owner with a paid plan the server confirms.
  pro,

  /// Plan not known yet (loading, failed, just switched account).
  none,
}

/// Reads the app-wide [SubscriptionStatusController] only — no request of
/// its own. It follows that controller, which already reloads after login /
/// account switch, purchase or restore, and on app resume (renewal, expiry,
/// cancellation). A failed refresh keeps the last known plan, as everywhere
/// else. Pure for testing.
SubscriptionBadge subscriptionBadgeFor({
  required bool locked,
  required SubscriptionStatusController? status,
}) {
  if (locked) return SubscriptionBadge.locked;
  if (status == null || !status.hasLoaded.value) return SubscriptionBadge.none;
  return status.subscription.value != null
      ? SubscriptionBadge.pro
      : SubscriptionBadge.upgrade;
}

/// Copy for the locked state (members).
const String subscriptionLockedTitle = 'Unlock Loci Business';
const String subscriptionLockedMessage =
    'Subscriptions are for business owners. Claim your business to unlock '
    'Loci Business plans and Spotlight credits.\n\n'
    'Already submitted a claim? It unlocks automatically as soon as your '
    'claim is approved.';

/// Single entry point for the drawer and Settings.
///
/// * Member: re-checks the role first (a claim may have just been approved),
///   then either opens the plans or explains how to unlock them.
/// * Owner: gives the status a moment to load (so the plans open on the
///   current plan), then opens the plans screen.
///
/// [context] may already be gone (e.g. the drawer closed); the app's
/// navigator context is used for the dialog then.
Future<void> openSubscription([BuildContext? context]) async {
  final AuthController auth = Get.find<AuthController>();

  if (subscriptionLocked(auth)) {
    await auth
        .refreshUser(force: false)
        .timeout(const Duration(seconds: 3), onTimeout: () => false);
    if (subscriptionLocked(auth)) {
      final BuildContext? dialogContext = (context?.mounted ?? false)
          ? context
          : Get.context;
      if (dialogContext == null || !dialogContext.mounted) return;
      final bool claim = await showConfirmDialog(
        dialogContext,
        title: subscriptionLockedTitle,
        message: subscriptionLockedMessage,
        confirmText: 'Claim my business',
        cancelText: 'Not now',
        icon: Icons.lock_outline_rounded,
      );
      if (claim) Get.toNamed<void>(AppRoutes.searchBusiness);
      return;
    }
  }

  final SubscriptionStatusController? status =
      Get.isRegistered<SubscriptionStatusController>()
      ? Get.find<SubscriptionStatusController>()
      : null;
  if (status != null && !status.hasLoaded.value) {
    await status.reload().timeout(const Duration(seconds: 4), onTimeout: () {});
  }
  Get.toNamed<void>(subscriptionRouteFor(status));
}
