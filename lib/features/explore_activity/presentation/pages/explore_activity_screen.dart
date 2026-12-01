import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/explore_activity/presentation/controllers/business_event_list_controller.dart';
import 'package:loci/features/explore_activity/presentation/controllers/business_raffles_list_controller.dart';
import 'package:loci/features/explore_activity/presentation/controllers/business_route_list_controller.dart';
import 'package:loci/features/explore_activity/presentation/utils/explore_activity_search_focus.dart';
import 'package:loci/features/explore_activity/presentation/widgets/explore_activity_events_tab.dart';
import 'package:loci/features/explore_activity/presentation/widgets/explore_activity_header.dart';
import 'package:loci/features/explore_activity/presentation/widgets/explore_activity_raffles_tab.dart';
import 'package:loci/features/explore_activity/presentation/widgets/explore_activity_routes_tab.dart';
import 'package:loci/shared/widgets/adaptive_tab_bar.dart';
import 'package:loci/shared/widgets/custom_appbar.dart';
import 'package:loci/shared/widgets/custom_text_field.dart';

class ExploreActivityScreen extends StatefulWidget {
  const ExploreActivityScreen({super.key});

  @override
  State<ExploreActivityScreen> createState() => _ExploreActivityScreenState();
}

class _ExploreActivityScreenState extends State<ExploreActivityScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  final _eventListController = Get.find<BusinessEventListController>();
  final _routeListController = Get.find<BusinessRouteListController>();
  final _raffleListController = Get.find<BusinessRafflesListController>();

  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  /// The compact search field shown in the app bar once the page's own
  /// search bar has scrolled away.
  final _appBarSearchFocusNode = FocusNode();
  final _outerScroll = ScrollController();

  /// Scrolled past the page's search bar → offer search from the app bar.
  bool _searchScrolledAway = false;
  bool _appBarSearchOpen = false;

  /// Height of the page's search bar block; past it, the bar is hidden.
  static const double _searchBlockHeight = 64;
  late final ExploreActivitySearchFocus _searchFocus;
  Timer? _searchDebounce;

  // Preserves separate search query for each tab: [0: Events, 1: Routes, 2: Raffles]
  final List<String> _tabSearchQueries = ['', '', ''];

  late final String businessId;
  late final String businessName;

  @override
  void initState() {
    super.initState();

    _tabController = TabController(length: 3, vsync: this);

    final args = Get.arguments as Map<String, dynamic>?;
    businessId = args?['businessId'] ?? '';
    businessName = args?['businessName'] ?? '';

    _searchFocus = ExploreActivitySearchFocus(_searchFocusNode);
    _outerScroll.addListener(_onOuterScroll);

    _loadTab(0);

    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      _searchDebounce?.cancel();

      // Sync search field with the active tab's stored query
      final tabQuery = _tabSearchQueries[_tabController.index];
      if (_searchController.text != tabQuery) {
        _searchController.text = tabQuery;
        _searchController.selection = TextSelection.fromPosition(
          TextPosition(offset: tabQuery.length),
        );
      }

      setState(() {});
      _loadTab(_tabController.index);
    });
  }

  void _onOuterScroll() {
    final bool away =
        _outerScroll.hasClients && _outerScroll.offset > _searchBlockHeight - 8;
    if (away == _searchScrolledAway) return;
    setState(() {
      _searchScrolledAway = away;
      if (!away && _appBarSearchOpen) {
        // Back at the top: the page's own search bar is visible again.
        final bool wasTyping = _appBarSearchFocusNode.hasFocus;
        _appBarSearchOpen = false;
        if (wasTyping) _searchFocusNode.requestFocus();
      }
    });
  }

  void _openAppBarSearch() {
    setState(() => _appBarSearchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _appBarSearchOpen) _appBarSearchFocusNode.requestFocus();
    });
  }

  void _closeAppBarSearch() {
    _appBarSearchFocusNode.unfocus();
    setState(() => _appBarSearchOpen = false);
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _tabSearchQueries[_tabController.index] = '';
    _searchController.clear();
    _applySearchToTab(_tabController.index, '');
  }

  String get _searchHint {
    switch (_tabController.index) {
      case 0:
        return 'Search events';
      case 1:
        return 'Search routes';
      case 2:
        return 'Search raffles';
      default:
        return 'Search activities';
    }
  }

  void _onSearchChanged(String query) {
    _tabSearchQueries[_tabController.index] = query;
    _searchDebounce?.cancel();
    if (query.trim().isEmpty) {
      _applySearchToTab(_tabController.index, query);
    } else {
      _searchDebounce = Timer(const Duration(milliseconds: 300), () {
        _applySearchToTab(_tabController.index, query);
      });
    }
  }

  void _submitSearch(String query) {
    _tabSearchQueries[_tabController.index] = query;
    _searchDebounce?.cancel();
    _applySearchToTab(_tabController.index, query);
  }

  void _applySearchToTab(int index, String query) {
    switch (index) {
      case 0:
        _eventListController.applySearch(businessId: businessId, query: query);
      case 1:
        _routeListController.applySearch(businessId: businessId, query: query);
      case 2:
        _raffleListController.applySearch(businessId: businessId, query: query);
    }
  }

  void _loadTab(int index) {
    final search = _tabSearchQueries[index].trim();
    switch (index) {
      case 0:
        _eventListController.loadIfNeeded(businessId, search: search);
      case 1:
        _routeListController.loadIfNeeded(businessId, search: search);
      case 2:
        _raffleListController.loadIfNeeded(businessId, search: search);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _outerScroll.removeListener(_onOuterScroll);
    _outerScroll.dispose();
    _appBarSearchFocusNode.dispose();
    _searchFocusNode.dispose();
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: CustomAppbar(
        title: 'Explore Activities',
        titleWidget: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SizeTransition(
              sizeFactor: animation,
              axis: Axis.horizontal,
              alignment: AlignmentDirectional.centerEnd,
              child: child,
            ),
          ),
          child: _appBarSearchOpen
              ? _AppBarSearchField(
                  key: const ValueKey('search'),
                  controller: _searchController,
                  focusNode: _appBarSearchFocusNode,
                  hintText: _searchHint,
                  onChanged: _onSearchChanged,
                  onSubmitted: _submitSearch,
                  onClear: _clearSearch,
                )
              : Text(
                  'Explore Activities',
                  key: const ValueKey('title'),
                  style: AppTextStyle.textLg(
                    color: colorScheme.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
        ),
        actions: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, animation) => ScaleTransition(
              scale: animation,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: _appBarSearchOpen
                ? TextButton(
                    key: const ValueKey('cancel'),
                    onPressed: _closeAppBarSearch,
                    child: const Text('Cancel'),
                  )
                : _searchScrolledAway
                ? IconButton(
                    key: const ValueKey('icon'),
                    tooltip: _searchHint,
                    icon: Icon(
                      Icons.search_rounded,
                      color: colorScheme.onSurface,
                    ),
                    onPressed: _openAppBarSearch,
                  )
                : const SizedBox(key: ValueKey('none'), width: 8),
          ),
        ],
      ),
      body: NestedScrollView(
        controller: _outerScroll,
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverToBoxAdapter(
            child: SizedBox(
              height: _searchBlockHeight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: CustomTextField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  onFieldSubmitted: (v) => _submitSearch(v),
                  showClearButton: true,
                  onClear: _clearSearch,
                  borderColor: colorScheme.outline,
                  hintText: _searchHint,
                  hintTextColor: colorScheme.onSurfaceVariant,
                  textColor: colorScheme.onSurface,
                  suffixIcon: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => _submitSearch(_searchController.text),
                    child: Icon(Icons.search, color: colorScheme.primary),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: ExploreActivityHeader(
              businessId: businessId,
              businessName: businessName,
              searchFocus: _searchFocus,
            ),
          ),
          SliverOverlapAbsorber(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            sliver: SliverPersistentHeader(
              pinned: true,
              delegate: StickyTabBarDelegate(
                AdaptiveTabBar(
                  controller: _tabController,
                  labels: const ['Events', 'Routes', 'Raffles'],
                  style: AdaptiveTabBarStyle.underline,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                color: colorScheme.surface,
              ),
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            ExploreActivityEventsTab(
              businessId: businessId,
              searchFocus: _searchFocus,
            ),
            ExploreActivityRoutesTab(
              businessId: businessId,
              searchFocus: _searchFocus,
            ),
            ExploreActivityRafflesTab(
              businessId: businessId,
              searchFocus: _searchFocus,
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact pill search field that lives in the app bar.
class _AppBarSearchField extends StatelessWidget {
  const _AppBarSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return SizedBox(
      height: 40,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: TextInputAction.search,
        style: AppTextStyle.textSm(color: colorScheme.onSurface),
        cursorColor: colorScheme.primary,
        decoration: InputDecoration(
          isDense: true,
          hintText: hintText,
          hintStyle: AppTextStyle.textSm(color: colorScheme.onSurfaceVariant),
          filled: true,
          fillColor: colorScheme.surfaceContainerHigh,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 20,
            color: colorScheme.primary,
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear',
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    onPressed: onClear,
                  ),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide(
              color: colorScheme.outline.withValues(alpha: .5),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide(
              color: colorScheme.outline.withValues(alpha: .5),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
          ),
        ),
      ),
    );
  }
}
