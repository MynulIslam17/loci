import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/utils/dialog_helper.dart';
import 'package:loci/core/enums/community_role.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/community/presentation/controllers/community_screen_controller.dart';
import 'package:loci/features/community/presentation/widgets/community_screen_body.dart';
import 'package:loci/shared/widgets/custom_appbar.dart';

/// Community hub (feed, offers, notices, activity).
///
/// Data flow: UI → [CommunityScreenController] → feature controllers
/// → [CommunityService] → [CommunityRepository] → API.
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({
    super.key,
    this.role,
    this.communityId,
    this.communityName,
  });

  final CommunityRole? role;
  final String? communityId;
  final String? communityName;

  static const _controllerTag = 'community_screen';

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen>
    with SingleTickerProviderStateMixin {
  late final CommunityScreenController _screen;
  late final TabController _tabController;
  late final List<TextEditingController> _searchControllers;

  @override
  void initState() {
    super.initState();
    _screen = Get.put(
      CommunityScreenController(),
      tag: CommunityScreen._controllerTag,
    );
    _screen.configure(
      role: widget.role,
      communityId: widget.communityId,
      communityName: widget.communityName,
    );

    _tabController = TabController(
      length: CommunityScreenController.tabCount,
      vsync: this,
    );
    _searchControllers = List.generate(
      CommunityScreenController.tabCount,
      (_) => TextEditingController(),
    );
    _tabController.addListener(_onTabChanged);

    // Loading resets shared controllers (community, feed, search) that other
    // mounted screens observe. Doing that while this page is being built
    // marked those Obx widgets dirty mid-build ("setState() or
    // markNeedsBuild() called during build"), e.g. when opening a community
    // during a back-swipe. The first frame is drawn off-screen at the start
    // of the route transition, so starting right after it shows no stale data.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _screen.load();
      _screen.resetAllSearchFields(_searchControllers);
    });
  }

  void _onTabChanged() {
    _screen.handleTabChange(_tabController, _searchControllers);
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    FocusManager.instance.primaryFocus?.unfocus();
    Get.delete<CommunityScreenController>(tag: CommunityScreen._controllerTag);
    _tabController.dispose();
    for (final controller in _searchControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _confirmLeave() {
    showDeleteDialog(
      context: context,
      title: 'Leave community',
      message:
          "You'll stop seeing ${_screen.title}'s posts. You can join again "
          'with its QR code.',
      confirmLabel: 'Leave',
      onDelete: () async {
        if (await _screen.leaveCommunity() && mounted) Get.back();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: context.colorScheme.surface,
      appBar: CustomAppbar(
        title: _screen.title,
        actions: [
          if (widget.role == CommunityRole.member)
            PopupMenuButton<String>(
              tooltip: 'Community options',
              icon: const Icon(Icons.more_vert),
              onSelected: (_) => _confirmLeave(),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'leave',
                  child: Row(
                    children: [
                      Icon(Icons.logout_rounded, color: Colors.red, size: 20),
                      SizedBox(width: 8),
                      Text('Leave community'),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: CommunityScreenBody(
        screen: _screen,
        tabController: _tabController,
        searchControllers: _searchControllers,
      ),
    );
  }
}
