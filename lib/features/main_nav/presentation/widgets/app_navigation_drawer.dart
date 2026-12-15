import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/main_nav/presentation/controllers/nav_controller.dart';
import 'package:loci/features/subscription/presentation/controllers/subscription_status_controller.dart';
import 'package:loci/features/subscription/presentation/subscription_entry.dart';
import 'package:loci/features/raffles/presentation/pages/active_raffles_screen.dart';
import 'package:loci/features/routes/presentation/pages/explore_routes_screen.dart';
import 'package:loci/features/chat/presentation/widgets/chat_avatar.dart';
import 'package:loci/routes/app_routes.dart';
import 'package:loci/shared/widgets/confirm_dialog.dart';

/// Side navigation drawer for the main shell.
///
/// - Top: a brand-coloured profile card (tap: the Profile tab).
/// - Middle: menu items in titled, rounded groups that scroll if needed.
/// - Bottom: a pinned Sign Out button.
export 'package:loci/features/subscription/presentation/subscription_entry.dart'
    show subscriptionRouteFor;

/// One drawer row: an SVG from assets/icons, or a Material icon.
class _DrawerItem {
  const _DrawerItem(this.title, {this.svg, this.icon});

  final String title;
  final String? svg;
  final IconData? icon;
}

class _DrawerSection {
  const _DrawerSection(this.label, this.items);

  final String label;
  final List<_DrawerItem> items;
}

class AppNavigationDrawer extends StatelessWidget {
  const AppNavigationDrawer({super.key});

  /// Subscription is listed for everyone: locked for members until their
  /// business claim is approved (see [_buildTile]).
  static const List<_DrawerSection> _sections = [
    _DrawerSection('Explore', [
      _DrawerItem('Explore Routes', svg: 'map'),
      _DrawerItem('Upcoming Events', svg: 'calander'),
      _DrawerItem('Active Raffles', svg: 'rafel'),
      _DrawerItem('Business Profiles', svg: 'building'),
    ]),
    _DrawerSection('Your account', [
      _DrawerItem('My QR-Code', svg: 'qr_code'),
      _DrawerItem('Recent Activity', icon: Icons.history_rounded),
      _DrawerItem('Subscription', svg: 'qrown'),
      _DrawerItem('Settings', svg: 'setting'),
    ]),
    _DrawerSection('Legal & info', [
      _DrawerItem('About App', svg: 'about'),
      _DrawerItem('Privacy Policy', icon: Icons.privacy_tip_outlined),
      _DrawerItem('Terms & Conditions', icon: Icons.description_outlined),
    ]),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;

    return Drawer(
      backgroundColor: colors.surface,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _buildHeader(context),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              physics: const BouncingScrollPhysics(),
              children: [
                for (final section in _sections)
                  _buildSection(context, section),
              ],
            ),
          ),
          _buildSignOut(context),
        ],
      ),
    );
  }

  /// Brand-coloured card with the user's avatar, name, email and role.
  Widget _buildHeader(BuildContext context) {
    final authController = Get.find<AuthController>();
    final colors = context.colorScheme;
    final topPadding = MediaQuery.paddingOf(context).top;
    // White in light and dark mode: the card is always the brand teal.
    const onBrand = Colors.white;

    return Obx(() {
      final user = authController.userModel;
      final userName = (user?.name ?? '').trim().isNotEmpty
          ? user!.name
          : 'Guest User';
      final userEmail = (user?.email ?? '').trim();

      return Padding(
        padding: EdgeInsets.fromLTRB(12, topPadding + 10, 12, 8),
        child: Material(
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colors.primary,
                  Color.lerp(colors.primary, Colors.black, 0.25)!,
                ],
              ),
            ),
            child: InkWell(
              onTap: () => _handleItem(context, 'Profile'),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 16, 10, 16),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: onBrand.withValues(alpha: 0.85),
                          width: 2,
                        ),
                      ),
                      child: ChatAvatar(
                        name: userName,
                        avatarUrl: user?.avatar,
                        size: 50,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            userName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.textMd(
                              color: onBrand,
                              weight: FontWeight.w700,
                            ),
                          ),
                          if (userEmail.isNotEmpty) ...[
                            const SizedBox(height: 1),
                            Text(
                              userEmail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.textXs(
                                color: onBrand.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                          const SizedBox(height: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: onBrand.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _roleLabel(user?.role),
                              maxLines: 1,
                              style: AppTextStyle.textXs(
                                color: onBrand,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: onBrand.withValues(alpha: 0.8),
                      semanticLabel: 'Open profile',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  /// A small uppercase label over a rounded card of rows.
  Widget _buildSection(BuildContext context, _DrawerSection section) {
    final colors = context.colorScheme;
    final rows = <Widget>[];
    for (var i = 0; i < section.items.length; i++) {
      if (i > 0) {
        rows.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: 52,
            endIndent: 12,
            color: colors.outline.withValues(alpha: 0.5),
          ),
        );
      }
      rows.add(_buildTile(context, section.items[i]));
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
            child: Text(
              section.label.toUpperCase(),
              style: AppTextStyle.textXs(
                color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                weight: FontWeight.w700,
              ).copyWith(letterSpacing: 0.8),
            ),
          ),
          Material(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Column(children: rows),
          ),
        ],
      ),
    );
  }

  Widget _buildTile(BuildContext context, _DrawerItem item) {
    if (item.title == 'Subscription') {
      // Reactive: unlocks the moment the role becomes business_owner, and
      // the badge follows the server-side plan (no request of its own).
      return Obx(() {
        final SubscriptionBadge badge = subscriptionBadgeFor(
          locked: subscriptionLocked(Get.find<AuthController>()),
          status: Get.isRegistered<SubscriptionStatusController>()
              ? Get.find<SubscriptionStatusController>()
              : null,
        );
        return _buildTileBody(context, item, subscriptionBadge: badge);
      });
    }
    return _buildTileBody(context, item);
  }

  Widget _buildTileBody(
    BuildContext context,
    _DrawerItem item, {
    SubscriptionBadge? subscriptionBadge,
  }) {
    final colors = context.colorScheme;
    final bool locked = subscriptionBadge == SubscriptionBadge.locked;
    final Color textColor = locked ? colors.onSurfaceVariant : colors.onSurface;
    final Color iconColor = locked ? colors.onSurfaceVariant : colors.primary;

    return InkWell(
      onTap: () => _handleItem(context, item.title),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: item.svg != null
                  ? SvgPicture.asset(
                      'assets/icons/${item.svg}.svg',
                      width: 18,
                      height: 18,
                      colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
                    )
                  : Icon(item.icon, size: 19, color: iconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.textSm(
                  color: textColor,
                  weight: FontWeight.w500,
                ),
              ),
            ),

            /// Locked for members; PRO / UPGRADE for owners once the
            /// plan is known.
            if (locked)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 17,
                  color: colors.onSurfaceVariant,
                  semanticLabel: 'Locked',
                ),
              )
            else if (subscriptionBadge != null &&
                subscriptionBadge != SubscriptionBadge.none)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: SubscriptionBadgeChip(
                    key: ValueKey<SubscriptionBadge>(subscriptionBadge),
                    badge: subscriptionBadge,
                  ),
                ),
              ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: colors.onSurfaceVariant.withValues(alpha: 0.4),
            ),
          ],
        ),
      ),
    );
  }

  /// Pinned at the bottom, apart from the menu.
  Widget _buildSignOut(BuildContext context) {
    final colors = context.colorScheme;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
        child: SizedBox(
          width: double.infinity,
          child: Material(
            color: colors.error.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _handleItem(context, 'Sign Out'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SvgPicture.asset(
                      'assets/icons/logout.svg',
                      width: 18,
                      height: 18,
                      colorFilter: ColorFilter.mode(
                        colors.error,
                        BlendMode.srcIn,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Sign Out',
                      style: AppTextStyle.textSm(
                        color: colors.error,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Human-readable label for a user's role (header subtitle).
  String _roleLabel(String? role) {
    switch (role) {
      case 'admin':
        return 'Admin';
      case 'business_owner':
        return 'Business Owner';
      case 'user':
      default:
        return 'Member';
    }
  }

  /// Routes a tapped drawer item. Closes the drawer first, then navigates.
  void _handleItem(BuildContext context, String title) {
    FocusScope.of(context).unfocus();
    Get.back();

    final navController = Get.find<NavController>();

    switch (title) {
      case 'Profile':
        navController.changeIndex(4);
        break;

      case "Recent Activity":
        Get.toNamed(AppRoutes.recentActivity);
        break;

      case "Explore Routes":
        navController.openDrawerPage(
          const ExploreRoutesPage(),
          title: 'Explore Routes',
        );
        break;

      case "Active Raffles":
        navController.openDrawerPage(
          const ActiveRafflesPage(),
          title: 'Active Raffles',
        );
        break;

      case "My QR-Code":
        Get.toNamed(AppRoutes.myQrCode);
        break;

      case "Business Profiles":
        Get.toNamed(AppRoutes.searchBusiness);
        break;

      case "Upcoming Events":
        navController.changeIndex(2);
        break;

      case 'Terms & Conditions':
        Get.toNamed(AppRoutes.terms);
        break;
      case 'Privacy Policy':
        Get.toNamed(AppRoutes.privacyPolicy);
        break;

      case 'Settings':
        Get.toNamed(AppRoutes.settings);
        break;

      case 'About App':
        Get.toNamed(AppRoutes.about);
        break;

      case "Subscription":
        unawaited(openSubscription());
        break;

      case "Sign Out":
        _showSignOutConfirmation(context);
        break;
    }
  }

  Future<void> _showSignOutConfirmation(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Sign Out',
      message: 'Are you sure you want to sign out?',
      confirmText: 'Sign Out',
      cancelText: 'Cancel',
      icon: Icons.logout_rounded,
      isDestructive: true,
    );

    if (confirmed) {
      if (context.mounted) {
        Navigator.of(context).pop();
      }
      Get.find<AuthController>().logout();
    }
  }
}

/// Compact pill for the drawer's Subscription entry.
///
/// * PRO — gold gradient with a crown: the owner has a paid plan.
/// * UPGRADE — tinted brand pill with an arrow: Free owner, invites to the
///   plans.
class SubscriptionBadgeChip extends StatelessWidget {
  const SubscriptionBadgeChip({super.key, required this.badge});

  final SubscriptionBadge badge;

  static const Color _goldLight = Color(0xFFF6D365);
  static const Color _goldDark = Color(0xFFE0A526);
  static const Color _goldText = Color(0xFF5B3A00);

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    final bool pro = badge == SubscriptionBadge.pro;
    final Color foreground = pro ? _goldText : colors.primary;

    return Semantics(
      label: pro ? 'Pro plan' : 'Upgrade available',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
        decoration: BoxDecoration(
          gradient: pro
              ? const LinearGradient(
                  colors: <Color>[_goldLight, _goldDark],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          color: pro ? null : colors.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(999),
          border: pro
              ? null
              : Border.all(
                  color: colors.primary.withValues(alpha: 0.35),
                  width: 0.8,
                ),
          boxShadow: pro
              ? <BoxShadow>[
                  BoxShadow(
                    color: _goldDark.withValues(alpha: 0.35),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              pro
                  ? Icons.workspace_premium_rounded
                  : Icons.arrow_upward_rounded,
              size: 12,
              color: foreground,
            ),
            const SizedBox(width: 3),
            Text(
              pro ? 'PRO' : 'UPGRADE',
              style: AppTextStyle.textXs(
                color: foreground,
                weight: FontWeight.w800,
              ).copyWith(letterSpacing: 0.6, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }
}
