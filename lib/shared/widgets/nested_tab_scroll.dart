import 'package:flutter/material.dart';
import 'package:loci/shared/widgets/adaptive_refresh.dart';

/// One tab's list inside a [NestedScrollView] with a pinned tab bar:
/// injects the header overlap, adds pull-to-refresh, and asks for the next
/// page near the bottom.
class NestedTabScroll extends StatelessWidget {
  const NestedTabScroll({
    super.key,
    required this.sliver,
    required this.onRefresh,
    required this.onLoadMore,
    required this.isLoading,
    required this.isRefreshing,
    required this.isPaginationLoading,
    this.padding = const EdgeInsets.fromLTRB(6, 6, 6, 20),
  });

  final Widget sliver;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final bool isLoading;
  final bool isRefreshing;
  final bool isPaginationLoading;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) {
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification is ScrollUpdateNotification) {
              if (notification.metrics.extentAfter < 300 &&
                  !isLoading &&
                  !isRefreshing &&
                  !isPaginationLoading) {
                onLoadMore();
              }
            }
            return false;
          },
          child: AdaptiveRefresh(
            onRefresh: onRefresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                SliverOverlapInjector(
                  handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                    context,
                  ),
                ),
                SliverPadding(padding: padding, sliver: sliver),
              ],
            ),
          ),
        );
      },
    );
  }
}
