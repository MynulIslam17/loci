import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/features/community/presentation/widgets/community_preview_sheet.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/community/data/models/community_model.dart';
import 'package:loci/features/community/presentation/controllers/all_community_controller.dart';
import 'package:loci/features/community/presentation/controllers/join_community_controller.dart';
import 'package:loci/features/community/presentation/widgets/community_card.dart';
import 'package:loci/features/community/presentation/widgets/community_shimmer.dart';
import 'package:loci/shared/widgets/adaptive_tab_bar.dart';
import 'package:loci/shared/widgets/custom_appbar.dart';
import 'package:loci/shared/widgets/custom_text_field.dart';
import 'package:loci/shared/widgets/empty_state.dart';
import 'package:loci/shared/widgets/error_state.dart';
import 'package:loci/shared/widgets/nested_tab_scroll.dart';
import 'package:loci/shared/widgets/scroll_away_search_app_bar.dart';
import 'package:loci/shared/widgets/sticky_tab_bar.dart';

/// Communities hub with two tabs, each with its own search:
/// "My communities" (owned/joined) and "Discover" (communities to join).
///
/// The search field scrolls with the page; once it is gone, search moves
/// into the app bar (same pattern as Explore Activities).
///
/// Flow: UI → [AllCommunityController] / [JoinCommunityController]
/// → [CommunityService] → repository → API.
class AllCommunityScreen extends StatefulWidget {
  const AllCommunityScreen({super.key});

  @override
  State<AllCommunityScreen> createState() => _AllCommunityScreenState();
}

class _AllCommunityScreenState extends State<AllCommunityScreen>
    with SingleTickerProviderStateMixin {
  static const int _myTab = 0;
  static const double _searchBlockHeight = 64;

  final _listController = Get.find<AllCommunityController>();
  final _joinController = Get.find<JoinCommunityController>();

  late final TabController _tabController;
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _outerScroll = ScrollController();
  late final ScrollAwaySearch _appBarSearch;
  Timer? _searchDebounce;

  /// Each tab keeps its own query: [My communities, Discover].
  final List<String> _queries = ['', ''];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_onTabChanged);
    _appBarSearch = ScrollAwaySearch(
      scrollController: _outerScroll,
      pageFocusNode: _searchFocusNode,
      threshold: _searchBlockHeight - 8,
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _appBarSearch.dispose();
    _outerScroll.dispose();
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// Selected tab, observed by the search hint (no setState needed).
  final _tabIndex = 0.obs;

  bool get _onMyTab => _tabIndex.value == _myTab;

  String get _searchHint =>
      _onMyTab ? 'Search my communities' : 'Search communities to join';

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    // Show the active tab's own query in the shared field.
    _searchDebounce?.cancel();
    final String query = _queries[_tabController.index];
    if (_searchController.text != query) {
      _searchController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    _tabIndex.value = _tabController.index;
  }

  void _onSearchChanged(String query) {
    final int tab = _tabController.index;
    _queries[tab] = query;
    _searchDebounce?.cancel();
    if (query.trim().isEmpty) {
      _runSearch(tab, query);
    } else {
      _searchDebounce = Timer(
        const Duration(milliseconds: 300),
        () => _runSearch(tab, query),
      );
    }
  }

  void _submitSearch(String query) {
    _searchDebounce?.cancel();
    _queries[_tabController.index] = query;
    _runSearch(_tabController.index, query);
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    _queries[_tabController.index] = '';
    _runSearch(_tabController.index, '');
  }

  void _runSearch(int tab, String query) {
    if (tab == _myTab) {
      _listController.searchJoined(query);
    } else {
      _listController.searchAvailable(query);
    }
  }

  void _openCommunity(CommunityModel community) {
    _appBarSearch.unfocusAll();
    _listController.openCommunity(community);
  }

  /// Discover card tap: see the community before joining.
  void _openPreview(CommunityModel community) {
    _appBarSearch.unfocusAll();
    CommunityPreviewSheet.show(
      context,
      communityId: community.id,
      name: community.name,
      description: community.description,
      image: community.image,
      onJoin: () => _onJoinCommunity(community),
    );
  }

  Future<bool> _onJoinCommunity(CommunityModel community) async {
    final ok = await _joinController.joinCommunity(joinId: community.qrCode);
    if (!mounted) return ok;
    if (ok) {
      SnackbarService.success(
        _joinController.successMessage.value ?? 'Successfully joined community',
      );
    } else {
      SnackbarService.error(
        _joinController.errorMessage.value ?? 'Could not join community',
      );
    }
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: CustomAppbar(
        title: 'Communities',
        titleWidget: Obx(
          () => SearchAppBarTitle(
            search: _appBarSearch,
            title: 'Communities',
            controller: _searchController,
            hintText: _searchHint,
            onChanged: _onSearchChanged,
            onSubmitted: _submitSearch,
            onClear: _clearSearch,
          ),
        ),
        actions: [
          Obx(
            () =>
                SearchAppBarAction(search: _appBarSearch, tooltip: _searchHint),
          ),
        ],
      ),
      body: Obx(() {
        if (_listController.hasFatalLoadError) {
          return ErrorStateWidget(
            message:
                _listController.errorMessage ?? 'Could not load communities',
            onRetry: _listController.refreshCommunities,
          );
        }
        return _buildBody(colorScheme);
      }),
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    final tabBar = AdaptiveTabBar(
      controller: _tabController,
      labels: const ['My communities', 'Discover'],
      style: AdaptiveTabBarStyle.underline,
      padding: const EdgeInsets.symmetric(horizontal: 16),
    );
    return NestedScrollView(
      controller: _outerScroll,
      headerSliverBuilder: (context, _) => [
        SliverToBoxAdapter(
          child: SizedBox(
            height: _searchBlockHeight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Obx(
                () => CustomTextField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  onFieldSubmitted: _submitSearch,
                  showClearButton: true,
                  onClear: _clearSearch,
                  autocorrect: false,
                  borderColor: colorScheme.outline,
                  hintText: _searchHint,
                  hintTextColor: colorScheme.onSurfaceVariant,
                  textColor: colorScheme.onSurface,
                  suffixIcon: Icon(Icons.search, color: colorScheme.primary),
                ),
              ),
            ),
          ),
        ),
        SliverOverlapAbsorber(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
          sliver: stickyTabBarSliver(
            tabBar: tabBar,
            backgroundColor: colorScheme.surface,
            height: tabBar.preferredSize.height + 14,
          ),
        ),
      ],
      body: TabBarView(
        controller: _tabController,
        children: [
          _CommunityTab(
            key: const PageStorageKey('my-communities'),
            builder: _buildMyTab,
            onRefresh: _listController.refreshCommunities,
          ),
          _CommunityTab(
            key: const PageStorageKey('discover-communities'),
            builder: _buildDiscoverTab,
            onRefresh: _listController.refreshCommunities,
            onLoadMore: _listController.loadMoreCommunities,
            isPaginating: () => _listController.loadingMore.value,
          ),
        ],
      ),
    );
  }

  // ── My communities ──────────────────────────────────────────────────────

  List<Widget> _buildMyTab() {
    final c = _listController;
    final String query = c.joinedQuery.value.trim();
    final bool loading = c.joinedLoading.value;

    if (!c.joinedLoaded.value && loading) {
      return [_skeletons()];
    }
    if (c.joinedError.value != null && c.joined.isEmpty) {
      return [
        _fill(
          ErrorStateWidget(
            message: c.joinedError.value!,
            onRetry: () => c.searchJoined(c.joinedQuery.value),
          ),
        ),
      ];
    }
    if (c.joined.isEmpty) {
      return [
        if (loading) _progress(),
        _fill(
          query.isNotEmpty
              ? _NoMatches(query: query, onClear: _clearSearch)
              : EmptyState(
                  icon: Icons.groups_outlined,
                  title: 'No communities yet',
                  subtitle:
                      'Communities you own or join show up here. Find one to '
                      'join in Discover.',
                  action: FilledButton.tonal(
                    onPressed: () => _tabController.animateTo(1),
                    child: const Text('Discover communities'),
                  ),
                ),
        ),
      ];
    }
    return [
      if (loading) _progress(),
      _cards(
        c.joined,
        (community) => CommunityCard(
          communityOnTap: () => _openCommunity(community),
          title: community.name,
          communityLogo: community.image,
          category: community.category.label,
          members: community.members,
          description: community.description,
          role: community.role,
        ),
      ),
    ];
  }

  // ── Discover ────────────────────────────────────────────────────────────

  List<Widget> _buildDiscoverTab() {
    final c = _listController;
    final String query = c.availableQuery.value.trim();
    final bool loading = c.availableLoading.value;

    if (!c.availableLoaded.value && loading) {
      return [_skeletons()];
    }
    if (c.availableError.value != null && c.available.isEmpty) {
      return [
        _fill(
          ErrorStateWidget(
            message: c.availableError.value!,
            onRetry: () => c.searchAvailable(c.availableQuery.value),
          ),
        ),
      ];
    }
    if (c.available.isEmpty) {
      return [
        if (loading) _progress(),
        _fill(
          query.isNotEmpty
              ? _NoMatches(query: query, onClear: _clearSearch)
              : const EmptyState(
                  icon: Icons.travel_explore_outlined,
                  title: 'No communities to join right now',
                  subtitle: 'Check back later for new communities.',
                ),
        ),
      ];
    }
    return [
      if (loading) _progress(),
      _cards(
        c.available,
        (community) => Obx(() {
          _joinController.joiningId.value;
          return CommunityCard(
            communityOnTap: () => _openPreview(community),
            onJoinTap: () => _onJoinCommunity(community),
            isJoining: _joinController.isJoining(community.qrCode),
            title: community.name,
            communityLogo: community.image,
            category: community.category.label,
            members: community.members,
            description: community.description,
            role: null,
          );
        }),
      ),
      SliverToBoxAdapter(child: _DiscoverFooter(controller: c)),
    ];
  }

  // ── Building blocks ─────────────────────────────────────────────────────

  Widget _cards(
    List<CommunityModel> items,
    Widget Function(CommunityModel community) card,
  ) {
    return SliverList.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, index) => card(items[index]),
    );
  }

  Widget _skeletons() =>
      SliverToBoxAdapter(child: CommunitySkeleton.list(count: 3));

  Widget _progress() => const SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: LinearProgressIndicator(minHeight: 2),
    ),
  );

  Widget _fill(Widget child) =>
      SliverFillRemaining(hasScrollBody: false, child: child);
}

/// One tab's scrolling list; rebuilds when the controller's state changes.
class _CommunityTab extends StatefulWidget {
  const _CommunityTab({
    super.key,
    required this.builder,
    required this.onRefresh,
    this.onLoadMore,
    this.isPaginating,
  });

  final List<Widget> Function() builder;
  final Future<void> Function() onRefresh;
  final Future<void> Function()? onLoadMore;
  final bool Function()? isPaginating;

  @override
  State<_CommunityTab> createState() => _CommunityTabState();
}

class _CommunityTabState extends State<_CommunityTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Obx(() {
      final slivers = widget.builder();
      return NestedTabScroll(
        isLoading: false,
        isRefreshing: false,
        isPaginationLoading: widget.isPaginating?.call() ?? false,
        onRefresh: widget.onRefresh,
        onLoadMore: () => widget.onLoadMore?.call(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        sliver: SliverMainAxisGroup(slivers: slivers),
      );
    });
  }
}

class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.query, required this.onClear});

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.search_off_outlined,
      title: 'No communities match “$query”',
      subtitle: 'Check the spelling or try a shorter name.',
      action: TextButton(onPressed: onClear, child: const Text('Clear search')),
    );
  }
}

/// Bottom of the Discover list: loading the next page, a retry after a
/// failed page, or a quiet end-of-list note.
class _DiscoverFooter extends StatelessWidget {
  const _DiscoverFooter({required this.controller});

  final AllCommunityController controller;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Obx(() {
      if (controller.loadingMore.value) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Center(child: CircularProgressIndicator.adaptive()),
        );
      }
      if (controller.loadMoreFailed.value) {
        return Center(
          child: TextButton.icon(
            onPressed: controller.loadMoreCommunities,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text("Couldn't load more · Retry"),
          ),
        );
      }
      if (!controller.hasNextPage.value && controller.available.length > 3) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Text(
              "You've seen all communities",
              style: AppTextStyle.textSm(color: colorScheme.onSurfaceVariant),
            ),
          ),
        );
      }
      return const SizedBox(height: 8);
    });
  }
}
