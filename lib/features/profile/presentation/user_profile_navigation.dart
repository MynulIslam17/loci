import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/main_nav/presentation/controllers/nav_controller.dart';
import 'package:loci/routes/app_routes.dart';

/// The one way to open a member's profile from anywhere (post, comment,
/// community member, chat). Tapping your own name opens your Profile tab.
abstract final class UserProfileNavigation {
  static const int _profileTab = 4;

  static void open({
    required String userId,
    String name = '',
    String avatar = '',
    bool fromChat = false,
  }) {
    final id = userId.trim();
    if (id.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final me = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().userModel?.id
        : null;
    if (me != null && me == id) {
      Get.until((route) => route.isFirst);
      if (Get.isRegistered<NavController>()) {
        Get.find<NavController>().changeIndex(_profileTab);
      }
      return;
    }

    Get.toNamed(
      AppRoutes.userProfile,
      arguments: {
        'userId': id,
        'name': name,
        'avatar': avatar,
        'fromChat': fromChat,
      },
      // The same person twice in a row (profile → chat → profile) stacks
      // a fresh page instead of being refused as a duplicate route.
      preventDuplicates: false,
    );
  }
}
