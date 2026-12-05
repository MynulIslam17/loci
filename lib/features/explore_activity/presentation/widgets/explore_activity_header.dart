import 'package:flutter/material.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/routes/app_routes.dart';
import 'package:get/get.dart';
import 'package:loci/features/explore_activity/presentation/utils/explore_activity_search_focus.dart';
import 'package:loci/shared/widgets/custom_button.dart';

class ExploreActivityHeader extends StatelessWidget {
  const ExploreActivityHeader({
    super.key,
    required this.businessId,
    required this.businessName,
    required this.searchFocus,
  });

  final String businessId;
  final String businessName;
  final ExploreActivitySearchFocus searchFocus;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CustomButton(
            backgroundColor: colorScheme.primary,
            onPressed: () {
              searchFocus.guard(
                () => Get.toNamed(
                  AppRoutes.createActivity,
                  arguments: {
                    'businessName': businessName,
                    'businessId': businessId,
                  },
                ),
              );
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add, color: colorScheme.onPrimary, size: 20),
                const SizedBox(width: 4),
                Text(
                  'Create New Activity',
                  style: AppTextStyle.textSm(
                    weight: FontWeight.w600,
                    color: colorScheme.onPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Explore Activities',
            style: AppTextStyle.textLg(
              weight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Track ongoing activities like events, routes or raffles',
            style: AppTextStyle.textSm(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  StickyTabBarDelegate(this.tabBar, {required this.color});

  final PreferredSizeWidget tabBar;
  final Color color;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    // Fill the whole extent so the header never paints less than it reports.
    return ColoredBox(
      color: color,
      child: Padding(
        padding: const EdgeInsets.only(top: _topGap, bottom: _bottomGap),
        child: Center(child: tabBar),
      ),
    );
  }

  /// Breathing room between the app bar and the pinned tabs.
  static const double _topGap = 10;
  static const double _bottomGap = 4;

  @override
  double get maxExtent => tabBar.preferredSize.height + _topGap + _bottomGap;

  @override
  double get minExtent => maxExtent;

  @override
  bool shouldRebuild(covariant StickyTabBarDelegate oldDelegate) => false;
}
