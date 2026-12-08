import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/services/connectivity/connectivity_service.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/subscription/data/models/store_subscription_plan.dart';
import 'package:loci/features/subscription/data/models/my_subscription_model.dart';
import 'package:loci/features/subscription/presentation/controllers/my_subscription_controller.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_controller.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_status_controller.dart';
import 'package:loci/features/subscription/presentation/widgets/subscription_plan_card.dart';
import 'package:loci/features/subscription/presentation/widgets/subscription_dialogs.dart';
import 'package:loci/routes/app_routes.dart';
import 'package:loci/shared/widgets/custom_button.dart';

/// Whether the plans screen knows the user's current plan yet.
enum PlanStatusGate { confirmed, loading, failed, offline }

/// Purchases are allowed only once the current plan is [PlanStatusGate.
/// confirmed] (loaded at least once — a later failed refresh keeps the last
/// known plan) and the device is online. Without a status controller there
/// is nothing to wait for. Pure for testing.
PlanStatusGate planStatusGate(
  SubscriptionStatusController? status, {
  bool offline = false,
}) {
  if (offline && status != null) return PlanStatusGate.offline;
  if (status == null || status.hasLoaded.value) {
    return PlanStatusGate.confirmed;
  }
  if (status.errorMessage.value != null && !status.isLoading.value) {
    return PlanStatusGate.failed;
  }
  return PlanStatusGate.loading;
}

/// Label and enabled state of the plans screen's main button, given the
/// selected plan and the user's current server-side subscription. Pure for
/// testing.
({String label, bool enabled}) planButtonState({
  required String? selectedName,
  required String? selectedProductId,
  required bool selectedIsPaid,
  required MySubscriptionModel? current,
  String? scheduledProductId,
  bool storeAccountInUseElsewhere = false,
  bool? isIOS,
}) {
  if (selectedName == null) return (label: 'Choose a plan', enabled: false);
  // The device's Apple ID pays for another Loci account: no purchase from
  // here can succeed (the store won't sell a second plan in the group).
  if (current == null && selectedIsPaid && storeAccountInUseElsewhere) {
    return (label: 'Apple ID used by another account', enabled: false);
  }
  if (current != null) {
    final String? currentProduct = MySubscriptionController.productIdFor(
      current,
    );
    if (selectedProductId != null && selectedProductId == currentProduct) {
      return (label: 'Your current plan', enabled: false);
    }
    if (!selectedIsPaid) {
      return (label: 'Included in your plan', enabled: false);
    }
    // Billed by another store (or outside the stores): buying here would
    // start a second, separately billed subscription.
    if (isIOS != null &&
        !MySubscriptionController.managedOnThisDevice(current, isIOS: isIOS)) {
      return switch (current.provider) {
        'apple' => (label: 'Change it in the App Store', enabled: false),
        'google' => (label: 'Change it in Google Play', enabled: false),
        _ => (label: 'Contact support to change plan', enabled: false),
      };
    }
    // Scheduled per the backend (pendingPlanId) or this device's store reply.
    if (selectedProductId != null &&
        (selectedProductId == scheduledProductId ||
            selectedProductId ==
                MySubscriptionController.pendingProductIdFor(current))) {
      return (label: 'Switch scheduled', enabled: false);
    }
    return (label: 'Switch to $selectedName', enabled: true);
  }
  // No paid plan means the user is on Free.
  if (!selectedIsPaid) return (label: 'Your current plan', enabled: false);
  return (label: 'Continue with $selectedName', enabled: true);
}

/// Whether [plan]'s card shows the "Current plan" badge. Comes only from the
/// server status, never from the selection: a paid plan when the backend
/// says so; Free only once the status has loaded with no paid plan (an
/// unknown or failed status marks nothing). Pure for testing.
bool isCurrentPlanCard(
  StoreSubscriptionPlan plan, {
  required MySubscriptionModel? current,
  required bool statusLoaded,
}) {
  if (current != null) {
    final String? product = MySubscriptionController.productIdFor(current);
    return product != null && plan.productId == product;
  }
  return statusLoaded && !plan.isPaid;
}

/// Badge for the plan a scheduled switch moves to ("Starts Dec 3"). Pure
/// for testing.
String? scheduledBadgeFor(
  StoreSubscriptionPlan plan,
  PendingPlanSwitch? pending,
) {
  if (pending == null || plan.productId == null) return null;
  if (pending.productId != plan.productId) return null;
  final DateTime? at = pending.at;
  return at == null
      ? 'Starts at renewal'
      : 'Starts ${DateFormat('MMM d').format(at.toLocal())}';
}

class SubscriptionSelectionView extends StatelessWidget {
  const SubscriptionSelectionView({
    super.key,
    required this.controller,
    required this.onContinue,
  });

  final SubscriptionController controller;
  final VoidCallback onContinue;

  Future<void> _restore(BuildContext context) async {
    final RestoreOutcome outcome = await controller.restorePurchases();
    if (!context.mounted) return;
    final DialogCopy copy = restoreResultCopy(
      outcome,
      info: controller.infoMessage.value,
      error: controller.errorMessage.value,
      isIOS: Platform.isIOS,
    );
    if (outcome == RestoreOutcome.restored) {
      final bool viewPlan = await confirmSubscriptionAction(
        context,
        copy,
        confirmText: 'View my plan',
        cancelText: 'Close',
        icon: Icons.check_circle_outline_rounded,
      );
      controller.clearMessages();
      if (viewPlan) _openMyPlan();
      return;
    }
    await showSubscriptionInfo(context, copy);
    controller.clearMessages();
  }

  /// My Subscription opens on top of the plans, so Back returns here; when
  /// the plans were opened from My Subscription, go back to it instead.
  void _openMyPlan() {
    if (Get.previousRoute == AppRoutes.mySubscription) {
      Get.back<void>();
    } else {
      Get.toNamed<void>(AppRoutes.mySubscription);
    }
  }

  SubscriptionStatusController? get _status =>
      Get.isRegistered<SubscriptionStatusController>()
      ? Get.find<SubscriptionStatusController>()
      : null;

  MySubscriptionModel? get _current => _status?.subscription.value;

  /// Live device connectivity (the global offline strip uses the same flag).
  bool get _offline =>
      Get.isRegistered<ConnectivityService>() &&
      Get.find<ConnectivityService>().isOffline.value;

  /// Retry: re-check the connection first (connectivity events can lag),
  /// then fetch the plan.
  Future<void> _retry(SubscriptionStatusController? status) async {
    if (Get.isRegistered<ConnectivityService>()) {
      final bool online = await Get.find<ConnectivityService>()
          .checkActualInternet();
      if (!online) return;
    }
    await status?.reload(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;

    return Column(
      children: <Widget>[
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              children: <Widget>[
                Obx(() {
                  final SubscriptionStatusController? status = _status;
                  final PlanStatusGate gate = planStatusGate(
                    status,
                    offline: _offline,
                  );
                  if (gate != PlanStatusGate.confirmed) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: PlanStatusBanner(
                        failed: gate != PlanStatusGate.loading,
                        offline: gate == PlanStatusGate.offline,
                        message: status?.errorMessage.value,
                        onRetry: () => _retry(status),
                      ),
                    );
                  }
                  final MySubscriptionModel? current = _current;
                  if (current == null || current.isFreePlan) {
                    if (controller.storeAccountInUseElsewhere.value) {
                      return const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: StoreAccountElsewhereBanner(),
                      );
                    }
                    return const _BusinessPlanHero();
                  }
                  final String? productId =
                      MySubscriptionController.productIdFor(current);
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: CurrentPlanBanner(
                      subscription: current,
                      pendingSwitch: controller.pendingSwitchFor(current),
                      price: MySubscriptionController.displayPrice(
                        current,
                        storePrice: controller.productFor(productId)?.price,
                        isIOS: Platform.isIOS,
                      ),
                      onManage: _openMyPlan,
                    ),
                  );
                }),
                const SizedBox(height: 26),
                Obx(() {
                  final MySubscriptionModel? current = _current;
                  final bool statusLoaded =
                      Get.isRegistered<SubscriptionStatusController>() &&
                      Get.find<SubscriptionStatusController>().hasLoaded.value;
                  final PendingPlanSwitch? pending = controller
                      .pendingSwitchFor(current);
                  return Column(
                    children: controller.plans
                        .map(
                          (StoreSubscriptionPlan plan) => Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: SubscriptionPlanCard(
                              plan: plan,
                              isSelected:
                                  controller.selectedPlan.value?.id == plan.id,
                              onTap: () => controller.selectPlan(plan),
                              storePrice: controller
                                  .productFor(plan.productId)
                                  ?.price,
                              isCurrent: isCurrentPlanCard(
                                plan,
                                current: current,
                                statusLoaded: statusLoaded,
                              ),
                              scheduledLabel: scheduledBadgeFor(plan, pending),
                            ),
                          ),
                        )
                        .toList(),
                  );
                }),
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(color: colors.surface),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Obx(() {
                final StoreSubscriptionPlan? plan =
                    controller.selectedPlan.value;
                final PlanStatusGate gate = planStatusGate(
                  _status,
                  offline: _offline,
                );
                final ({String label, bool enabled}) button =
                    gate != PlanStatusGate.confirmed
                    ? (
                        label: switch (gate) {
                          PlanStatusGate.loading => 'Checking your plan…',
                          PlanStatusGate.offline => "You're offline",
                          _ => 'Plan status unavailable',
                        },
                        enabled: false,
                      )
                    : planButtonState(
                        selectedName: plan?.name,
                        selectedProductId: plan?.productId,
                        selectedIsPaid: plan?.isPaid ?? false,
                        current: _current,
                        scheduledProductId: controller.upcomingSwitchProductId,
                        storeAccountInUseElsewhere:
                            controller.storeAccountInUseElsewhere.value,
                        isIOS: Platform.isIOS,
                      );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    CustomButton(
                      text: button.label,
                      onPressed:
                          plan == null ||
                              !button.enabled ||
                              (plan.isPaid &&
                                  (controller.productFor(plan.productId) ==
                                          null ||
                                      controller.isPurchasing.value ||
                                      controller.isRestoring.value))
                          ? null
                          : onContinue,
                      borderRadius: 16,
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed:
                          controller.isLoading.value ||
                              controller.isRestoring.value ||
                              controller.isPurchasing.value
                          ? null
                          : () => _restore(context),
                      child: Text(
                        controller.isRestoring.value
                            ? 'Restoring…'
                            : 'Restore Purchases',
                      ),
                    ),
                    if (controller.errorMessage.value != null) ...<Widget>[
                      Text(
                        controller.errorMessage.value!,
                        textAlign: TextAlign.center,
                        style: AppTextStyle.textXs(color: colors.error),
                      ),
                      if (controller.plansUnavailable &&
                          !controller.isLoading.value)
                        TextButton.icon(
                          onPressed: controller.retryLoadingPlans,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Try again'),
                        ),
                    ] else if (controller.infoMessage.value != null)
                      Text(
                        controller.infoMessage.value!,
                        textAlign: TextAlign.center,
                        style: AppTextStyle.textXs(color: colors.primary),
                      ),
                    Text(
                      Platform.isIOS
                          ? 'You can change or cancel your subscription anytime in your App Store account settings.'
                          : 'You can change or cancel your subscription anytime in Google Play.',
                      textAlign: TextAlign.center,
                      style: AppTextStyle.textXs(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                );
              }),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shown instead of the plan summary while the current plan is unknown:
/// loading, or failed with a retry. Purchases stay disabled meanwhile.
class PlanStatusBanner extends StatelessWidget {
  const PlanStatusBanner({
    super.key,
    required this.failed,
    required this.onRetry,
    this.message,
    this.offline = false,
  });

  final bool failed;

  /// The device is offline: the last known plan may be out of date.
  final bool offline;
  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: failed
            ? colors.errorContainer.withValues(alpha: 0.35)
            : colors.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: failed
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  offline
                      ? "You're offline"
                      : "Couldn't load your current plan",
                  style: AppTextStyle.textMd(weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  offline
                      ? 'Connect to the internet to check your current plan.'
                      : message ?? 'Check your connection and try again.',
                  style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 4),
                Text(
                  offline
                      ? "Purchases are paused until you're back online."
                      : 'Purchases are paused until we can confirm your plan.',
                  style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            )
          : Row(
              children: <Widget>[
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Checking your current plan…',
                    style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
    );
  }
}

/// "Your plan" summary shown above the plans when the user already
/// subscribes, so the plans screen never looks like they have nothing.
class CurrentPlanBanner extends StatelessWidget {
  const CurrentPlanBanner({
    super.key,
    required this.subscription,
    required this.price,
    required this.onManage,
    this.pendingSwitch,
  });

  final MySubscriptionModel subscription;
  final String price;
  final VoidCallback onManage;

  /// A plan change starting at the next renewal (server or this device).
  final PendingPlanSwitch? pendingSwitch;

  static String? _date(String? iso) {
    final DateTime? parsed = iso == null ? null : DateTime.tryParse(iso);
    return parsed == null
        ? null
        : DateFormat('MMM d, yyyy').format(parsed.toLocal());
  }

  /// Second line: renewal / end date, or a scheduled switch.
  static String? detailFor(
    MySubscriptionModel sub, {
    PendingPlanSwitch? pendingSwitch,
  }) {
    final String? end = _date(sub.currentPeriodEnd);
    final PendingPlanSwitch? pending = pendingSwitch ?? pendingPlanSwitch(sub);
    if (pending != null) {
      final String? on = pending.at == null
          ? end
          : DateFormat('MMM d, yyyy').format(pending.at!.toLocal());
      return on == null
          ? 'Switching to ${pending.name} at renewal'
          : 'Switching to ${pending.name} on $on';
    }
    if (sub.cancelAtPeriodEnd) {
      final String? ends = _date(sub.accessEndsAt);
      return ends == null ? 'Cancelled — ends at period end' : 'Ends on $ends';
    }
    if (sub.isPastDue) return 'Payment issue — update billing';
    return end == null ? null : 'Renews on $end';
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    final String name = subscription.planName?.isNotEmpty == true
        ? subscription.planName!
        : 'Loci Business';
    final String? detail = detailFor(
      subscription,
      pendingSwitch: pendingSwitch,
    );
    return Material(
      key: const Key('current_plan_banner'),
      color: colors.primary.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.primary.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onManage,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(
            children: <Widget>[
              Icon(Icons.workspace_premium_rounded, color: colors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Your plan',
                      style: AppTextStyle.textXs(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$name · $price',
                      style: AppTextStyle.textMd(
                        color: colors.onSurface,
                        weight: FontWeight.w700,
                      ),
                    ),
                    if (detail != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        style: AppTextStyle.textXs(
                          color: subscription.isPastDue
                              ? colors.error
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              TextButton(onPressed: onManage, child: const Text('Manage')),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown before any purchase attempt when the device's Apple ID already
/// pays for Loci Business on a different Loci account.
class StoreAccountElsewhereBanner extends StatelessWidget {
  const StoreAccountElsewhereBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    return Container(
      key: const Key('store_account_elsewhere_banner'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.info_outline_rounded, color: colors.error),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Subscribed on another Loci account',
                  style: AppTextStyle.textMd(
                    color: colors.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'The Apple ID on this device already pays for Loci '
                  'Business on a different Loci account, so it can\'t buy '
                  'another plan here.\n\n'
                  '• Sign in to that Loci account to use or manage it, or\n'
                  '• Sign in with another Apple ID in Settings › App Store '
                  'to subscribe this account.',
                  style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BusinessPlanHero extends StatelessWidget {
  const _BusinessPlanHero();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: <Widget>[
          Text(
            'Grow Your Business\nwith Loci',
            textAlign: TextAlign.center,
            style: AppTextStyle.displayXs(
              color: context.colorScheme.onSurface,
              weight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Get the tools to create events, routes, raffles, and promote your business in the community.',
            textAlign: TextAlign.center,
            style: AppTextStyle.textSm(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
