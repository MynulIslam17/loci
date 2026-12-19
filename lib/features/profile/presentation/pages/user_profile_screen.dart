import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';
import 'package:loci/features/chat/presentation/widgets/attachments/chat_media_viewer.dart';
import 'package:loci/features/chat/presentation/widgets/chat_avatar.dart';
import 'package:loci/features/chat/presentation/widgets/chat_report_sheet.dart';
import 'package:loci/features/profile/data/models/public_profile_model.dart';
import 'package:loci/features/profile/presentation/controllers/user_profile_controller.dart';
import 'package:loci/shared/widgets/app_skeleton.dart';
import 'package:loci/shared/widgets/confirm_dialog.dart';

/// Another member's profile: photo, name, company, about, and what you can do
/// with them (message, block, report). Opened through UserProfileNavigation.
class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  late final UserProfileController c;
  late final String _tag;

  @override
  void initState() {
    super.initState();
    final args = (Get.arguments as Map?) ?? const {};
    final userId = (args['userId'] ?? '').toString();
    // Unique per page: the same person can be open twice in the stack.
    _tag = '$userId-${identityHashCode(this)}';
    c = Get.put(
      UserProfileController(
        userId: userId,
        name: (args['name'] ?? '').toString(),
        avatar: (args['avatar'] ?? '').toString(),
        openedFromChat: args['fromChat'] == true,
      ),
      tag: _tag,
    );
  }

  @override
  void dispose() {
    Get.delete<UserProfileController>(tag: _tag);
    super.dispose();
  }

  Future<void> _toggleBlock() async {
    final blocks = c.blocks;
    if (blocks.isBlocked(c.userId)) {
      await blocks.unblock(c.userId);
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: 'Block ${c.firstName}?',
      message:
          "They won't be able to message you, and you won't be able to "
          'message them. They are not told that you blocked them.',
      confirmText: 'Block',
      icon: Icons.block_rounded,
      isDestructive: true,
    );
    if (ok) await blocks.block(c.asChatUser);
  }

  Future<void> _report() async {
    final blocks = c.blocks;
    final alsoBlock = await showChatReportSheet(
      context,
      title: 'Report ${c.firstName}',
      subtitle:
          "Your report is confidential. We'll review this account, and "
          "${c.firstName} won't know who reported them.",
      offerBlockName: blocks.isBlocked(c.userId) ? null : c.firstName,
      onSubmit: (reason, details) => Get.find<ChatService>().reportUser(
        c.userId,
        reason: reason,
        description: details,
      ),
    );
    if (alsoBlock == true) await blocks.block(c.asChatUser);
  }

  void _viewPhoto(PublicProfileModel p) {
    if (p.avatar.isEmpty) return;
    ChatMediaViewer.open(
      context,
      items: [ChatAttachment(url: p.avatar, type: 'image')],
      initialIndex: 0,
      title: p.name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: colors.onSurface),
          onPressed: Get.back,
        ),
        actions: [
          Obx(() {
            if (c.notFound.value) return const SizedBox.shrink();
            final blocked = c.blocks.isBlocked(c.userId);
            return PopupMenuButton<String>(
              tooltip: 'More options',
              icon: Icon(Icons.more_vert_rounded, color: colors.onSurface),
              position: PopupMenuPosition.under,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              onSelected: (v) => switch (v) {
                'block' => _toggleBlock(),
                'report' => _report(),
                _ => null,
              },
              itemBuilder: (_) => [
                _menuItem(
                  context,
                  'block',
                  blocked ? Icons.lock_open_rounded : Icons.block_rounded,
                  blocked ? 'Unblock ${c.firstName}' : 'Block ${c.firstName}',
                ),
                _menuItem(
                  context,
                  'report',
                  Icons.flag_outlined,
                  'Report ${c.firstName}',
                  destructive: true,
                ),
              ],
            );
          }),
        ],
      ),
      body: Obx(() {
        if (c.notFound.value) return const _GoneState();
        final p = c.profile.value;
        return RefreshIndicator(
          onRefresh: c.load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            children: [
              _Header(profile: p, onPhotoTap: () => _viewPhoto(p)),
              const SizedBox(height: 22),
              _Actions(controller: c, onUnblock: _toggleBlock),
              const SizedBox(height: 22),
              _Details(controller: c),
            ],
          ),
        );
      }),
    );
  }

  PopupMenuItem<String> _menuItem(
    BuildContext context,
    String value,
    IconData icon,
    String label, {
    bool destructive = false,
  }) {
    final colors = context.colorScheme;
    final color = destructive ? colors.error : colors.onSurface;
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Text(label, style: AppTextStyle.textSm(color: color)),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.profile, required this.onPhotoTap});

  final PublicProfileModel profile;
  final VoidCallback onPhotoTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final name = profile.name.isEmpty ? 'Loci member' : profile.name;
    return Column(
      children: [
        GestureDetector(
          onTap: onPhotoTap,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: colors.primary.withValues(alpha: 0.25),
                width: 2,
              ),
            ),
            child: ChatAvatar(
              name: name,
              avatarUrl: profile.avatar.isEmpty ? null : profile.avatar,
              size: 104,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          name,
          textAlign: TextAlign.center,
          style: AppTextStyle.displayXs(
            color: colors.onSurface,
            weight: FontWeight.w800,
          ),
        ),
        if (profile.company.isNotEmpty) ...[
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.work_outline_rounded,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  profile.company,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.textMd(color: colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Message / Unblock / how to connect — whichever applies right now.
class _Actions extends StatelessWidget {
  const _Actions({required this.controller, required this.onUnblock});

  final UserProfileController controller;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Obx(() {
      final c = controller;
      if (!c.profile.value.isActive && c.hasDetails) {
        return _Notice(
          icon: Icons.person_off_outlined,
          text: "This account isn't active right now.",
        );
      }
      final blocked = c.blocks.isBlocked(c.userId);
      if (blocked) {
        final busy = c.blocks.busy.contains(c.userId);
        return Column(
          children: [
            _Notice(
              icon: Icons.block_rounded,
              text:
                  "You blocked ${c.firstName}. You can't message each "
                  'other until you unblock.',
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                onPressed: busy ? null : onUnblock,
                style: OutlinedButton.styleFrom(
                  shape: const StadiumBorder(),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                child: Text('Unblock ${c.firstName}'),
              ),
            ),
          ],
        );
      }
      if (!c.isConnected) {
        return _Notice(
          icon: Icons.qr_code_2_rounded,
          text:
              'Scan each other\'s Loci QR code to connect. Once connected, '
              'you can message ${c.firstName}.',
        );
      }
      final opening = c.openingChat.value;
      return Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_rounded, size: 15, color: colors.primary),
                const SizedBox(width: 4),
                Text(
                  'Connected',
                  style: AppTextStyle.textXs(
                    color: colors.primary,
                    weight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton.icon(
              onPressed: opening ? null : c.message,
              style: FilledButton.styleFrom(shape: const StadiumBorder()),
              icon: opening
                  ? const SkeletonBox(width: 18, height: 18, radius: 9)
                  : const Icon(Icons.chat_bubble_rounded, size: 19),
              label: Text(
                'Message',
                style: AppTextStyle.textMd(
                  color: colors.onPrimary,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      );
    });
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.controller});

  final UserProfileController controller;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Obx(() {
      final c = controller;
      final p = c.profile.value;
      if (!c.hasDetails) {
        if (c.errorMessage.value != null) {
          return _Notice(
            icon: Icons.wifi_off_rounded,
            text: "Couldn't load the rest of this profile. Pull to retry.",
          );
        }
        return const _DetailsSkeleton();
      }
      final rows = <Widget>[
        if (p.about.isNotEmpty) ...[
          Text(
            'ABOUT',
            style: AppTextStyle.textXs(
              color: colors.onSurfaceVariant,
              weight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(p.about, style: AppTextStyle.textMd(color: colors.onSurface)),
        ],
        if (p.memberSince != null) ...[
          if (p.about.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(
              height: 1,
              thickness: 0.8,
              color: colors.onSurface.withValues(alpha: 0.07),
            ),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              Icon(
                Icons.calendar_month_outlined,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Text(
                'Member since ${DateFormat('MMMM yyyy').format(p.memberSince!)}',
                style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ];
      if (rows.isEmpty) return const SizedBox.shrink();
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.onSurface.withValues(alpha: 0.035),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: rows,
        ),
      );
    });
  }
}

class _DetailsSkeleton extends StatelessWidget {
  const _DetailsSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkeletonBox(width: 60, height: 10),
        SizedBox(height: 12),
        SkeletonBox(width: double.infinity, height: 12),
        SizedBox(height: 8),
        SkeletonBox(width: 220, height: 12),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.onSurface.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colors.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _GoneState extends StatelessWidget {
  const _GoneState();

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.person_off_outlined,
              size: 48,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'Account not available',
              style: AppTextStyle.textLg(
                color: colors.onSurface,
                weight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'This account was deleted or is no longer on Loci.',
              textAlign: TextAlign.center,
              style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
