import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/services/connectivity/connectivity_service.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_controller.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_status_controller.dart';
import 'package:loci/features/subscription/presentation/pages/subscription_details_screen.dart';
import 'package:loci/features/subscription/presentation/widgets/subscription_selection_view.dart';
import 'package:loci/shared/widgets/adaptive_progress.dart';

/// First page of the business subscription flow.
///
/// Every visit starts on the user's current plan (from the backend) with no
/// leftover selection or error from an earlier visit or another account.
class SubscriptionPlanScreen extends StatefulWidget {
  const SubscriptionPlanScreen({super.key});

  @override
  State<SubscriptionPlanScreen> createState() => _SubscriptionPlanScreenState();
}

class _SubscriptionPlanScreenState extends State<SubscriptionPlanScreen> {
  final SubscriptionController controller = Get.find<SubscriptionController>();
  Worker? _currentPlanWorker;
  Worker? _statusLoadedWorker;
  StreamSubscription<void>? _reconnectSub;

  @override
  void initState() {
    super.initState();
    // openPlans() changes observables that other mounted Obx widgets read;
    // doing that inside initState (mid-build) throws "setState() or
    // markNeedsBuild() called during build". Run it right after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controller.openPlans();
      // Purchases wait for the current plan; make sure it is being fetched.
      if (Get.isRegistered<SubscriptionStatusController>()) {
        final SubscriptionStatusController status =
            Get.find<SubscriptionStatusController>();
        if (!status.hasLoaded.value) unawaited(status.reload());
      }
    });
    if (Get.isRegistered<SubscriptionStatusController>()) {
      final SubscriptionStatusController status =
          Get.find<SubscriptionStatusController>();
      _currentPlanWorker = ever(
        status.subscription,
        (_) => controller.syncSelectionWithCurrent(),
      );
      // A Free user's status can load without the plan value changing.
      _statusLoadedWorker = ever(
        status.hasLoaded,
        (_) => controller.syncSelectionWithCurrent(),
      );
      // Back online while the plans are open: fetch the current plan again
      // so the screen is right without reopening it.
      if (Get.isRegistered<ConnectivityService>()) {
        _reconnectSub = Get.find<ConnectivityService>().onReconnect.listen(
          (_) => unawaited(status.reload(force: true)),
        );
      }
    }
  }

  @override
  void dispose() {
    _currentPlanWorker?.dispose();
    _statusLoadedWorker?.dispose();
    _reconnectSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colorScheme.surface,
      appBar: AppBar(
        backgroundColor: context.colorScheme.surface,
        centerTitle: true,
        title: Text(
          'Loci Business',
          style: AppTextStyle.textLg(weight: FontWeight.w800),
        ),
      ),
      body: Obx(() {
        if (controller.isLoading.value) {
          return const Center(child: AdaptiveProgress());
        }
        return SubscriptionSelectionView(
          controller: controller,
          onContinue: () {
            controller.clearMessages();
            Get.to<void>(() => const SubscriptionDetailsScreen());
          },
        );
      }),
    );
  }
}
