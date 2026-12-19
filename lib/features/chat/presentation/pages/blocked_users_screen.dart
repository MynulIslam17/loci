import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/chat/presentation/controllers/blocked_users_controller.dart';
import 'package:loci/features/chat/presentation/widgets/chat_avatar.dart';
import 'package:loci/shared/widgets/adaptive_refresh.dart';
import 'package:loci/shared/widgets/confirm_dialog.dart';
import 'package:loci/shared/widgets/custom_appbar.dart';

/// People I have blocked, with Unblock (`GET/DELETE /blocks`).
class BlockedUsersScreen extends StatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  State<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends State<BlockedUsersScreen> {
  final BlockedUsersController _ctrl = BlockedUsersController.to;

  @override
  void initState() {
    super.initState();
    _ctrl.ensureLoaded(force: true);
  }

  Future<void> _unblock(String id, String name) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Unblock ${name.isEmpty ? 'this user' : name}?',
      message: 'You will be able to message each other again.',
      confirmText: 'Unblock',
      icon: Icons.lock_open_rounded,
    );
    if (ok) await _ctrl.unblock(id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: const CustomAppbar(title: 'Blocked users'),
      body: Obx(() {
        if (_ctrl.isLoading.value && _ctrl.blocked.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        final error = _ctrl.errorMessage.value;
        final users = _ctrl.blocked;
        return AdaptiveRefresh(
          onRefresh: () => _ctrl.ensureLoaded(force: true),
          child: users.isEmpty
              ? LayoutBuilder(
                  builder: (context, c) => SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      height: c.maxHeight,
                      child: _EmptyBlocked(error: error),
                    ),
                  ),
                )
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: users.length + 1,
                  separatorBuilder: (_, i) => i == 0
                      ? const SizedBox.shrink()
                      : Divider(
                          height: 1,
                          indent: 76,
                          color: scheme.outline.withValues(alpha: 0.3),
                        ),
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                        child: Text(
                          "Blocked people can't message you. They aren't told "
                          'that you blocked them.',
                          style: AppTextStyle.textXs(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      );
                    }
                    final u = users[i - 1];
                    return Obx(() {
                      final busy = _ctrl.busy.contains(u.id);
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                        leading: ChatAvatar(
                          name: u.name,
                          avatarUrl: u.avatar,
                          size: 46,
                        ),
                        title: Text(
                          u.name.isEmpty ? 'Loci user' : u.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.textSm(
                            color: scheme.onSurface,
                            weight: FontWeight.w600,
                          ),
                        ),
                        trailing: OutlinedButton(
                          onPressed: busy ? null : () => _unblock(u.id, u.name),
                          style: OutlinedButton.styleFrom(
                            shape: const StadiumBorder(),
                            side: BorderSide(color: scheme.outline),
                          ),
                          child: busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  'Unblock',
                                  style: AppTextStyle.textXs(
                                    color: scheme.onSurface,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      );
                    });
                  },
                ),
        );
      }),
    );
  }
}

class _EmptyBlocked extends StatelessWidget {
  const _EmptyBlocked({this.error});
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            error == null
                ? Icons.verified_user_outlined
                : Icons.cloud_off_rounded,
            size: 56,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            error == null ? 'No blocked users' : "Couldn't load blocked users",
            style: AppTextStyle.textMd(
              color: scheme.onSurface,
              weight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            error ??
                'When you block someone from a chat, they show up here and '
                    'you can unblock them any time.',
            textAlign: TextAlign.center,
            style: AppTextStyle.textSm(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
