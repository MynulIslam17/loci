import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/chat/presentation/controllers/chat_list_controller.dart';
import 'package:loci/features/chat/presentation/controllers/new_chat_controller.dart';
import 'package:loci/features/chat/presentation/widgets/chat_avatar.dart';
import 'package:loci/features/chat/presentation/widgets/chat_search_field.dart';
import 'package:loci/features/network/data/models/connection_item.dart';
import 'package:loci/routes/app_routes.dart';
import 'package:loci/shared/widgets/app_skeleton.dart';
import 'package:loci/shared/widgets/empty_state.dart';
import 'package:loci/shared/widgets/error_state.dart';

/// "New chat" picker: lists the user's connections (the only people they can
/// message) and opens the direct conversation on tap.
class NewChatSheet extends StatefulWidget {
  const NewChatSheet({super.key});

  /// Opens the picker above the chat list.
  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const NewChatSheet(),
    );
  }

  @override
  State<NewChatSheet> createState() => _NewChatSheetState();
}

class _NewChatSheetState extends State<NewChatSheet> {
  late final NewChatController controller;
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Long-lived (registered in AppBindings): keeps connections cached across
    // opens, so reopening shows them instantly instead of refetching.
    controller = Get.find<NewChatController>();
    controller.searchQuery.value = '';
    controller.ensureLoaded();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openChat(ConnectionModel connection) async {
    final conversation = await controller.startChat(connection);
    if (conversation == null || !mounted) return;

    if (Get.isRegistered<ChatListController>()) {
      Get.find<ChatListController>().clearUnread(conversation.id);
    }

    Navigator.pop(context);
    Get.toNamed(
      AppRoutes.message,
      arguments: {
        'conversationId': conversation.id,
        'otherId': connection.userId.isNotEmpty
            ? connection.userId
            : connection.id,
        'otherName': connection.name,
        'otherAvatar': connection.avatar.isEmpty ? null : connection.avatar,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final media = MediaQuery.of(context);
    // Sits on top of the keyboard, so the search results stay visible while
    // typing; never taller than the space left above it.
    final keyboard = media.viewInsets.bottom;
    final maxHeight = (media.size.height * 0.85)
        .clamp(0.0, media.size.height - keyboard - media.padding.top - 24)
        .toDouble();
    final bottomInset = keyboard > 0 ? 8.0 : media.padding.bottom + 8;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Material(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              // Cancel | New message — the iOS compose-sheet header.
              SizedBox(
                height: 52,
                width: double.infinity,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Text(
                      'New message',
                      style: AppTextStyle.textMd(
                        color: colorScheme.onSurface,
                        weight: FontWeight.w700,
                      ),
                    ),
                    Positioned(
                      left: 4,
                      child: TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(
                          'Cancel',
                          style: AppTextStyle.textSm(
                            color: colorScheme.primary,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ChatSearchField(
                  controller: _search,
                  hintText: 'Search connections',
                  onChanged: controller.onSearchChanged,
                ),
              ),
              Obx(() {
                final count = controller.filteredConnections.length;
                if (controller.isLoading.value || count == 0) {
                  return const SizedBox(height: 8);
                }
                return Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      controller.searchQuery.value.isEmpty
                          ? 'YOUR CONNECTIONS · $count'
                          : '$count ${count == 1 ? 'RESULT' : 'RESULTS'}',
                      style: AppTextStyle.textXs(
                        color: colorScheme.onSurfaceVariant,
                        weight: FontWeight.w700,
                      ).copyWith(letterSpacing: 0.6),
                    ),
                  ),
                );
              }),
              Flexible(
                child: Obx(() {
                  if (controller.isLoading.value) {
                    return ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                      itemCount: 6,
                      itemBuilder: (_, _) => const _NewChatUserShimmer(),
                    );
                  }
                  if (controller.errorMessage.value != null &&
                      controller.connections.isEmpty) {
                    return ErrorStateWidget(
                      message: controller.errorMessage.value!,
                      onRetry: controller.fetchConnections,
                    );
                  }

                  final items = controller.filteredConnections;
                  if (items.isEmpty) {
                    return EmptyState(
                      icon: Icons.people_outline,
                      title: controller.searchQuery.value.isEmpty
                          ? 'No connections yet'
                          : 'No connections match your search',
                      subtitle: controller.searchQuery.value.isEmpty
                          ? 'Connect with people to start chatting'
                          : null,
                    );
                  }

                  return ListView.builder(
                    shrinkWrap: true,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(0, 0, 0, bottomInset),
                    itemCount: items.length,
                    itemBuilder: (context, index) => _buildTile(
                      items[index],
                      showDivider: index < items.length - 1,
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTile(ConnectionModel connection, {required bool showDivider}) {
    final colorScheme = context.colorScheme;
    final userId = connection.userId.isNotEmpty
        ? connection.userId
        : connection.id;

    return Obx(() {
      final starting = controller.startingUserId.value == userId;
      return InkWell(
        onTap: starting ? null : () => _openChat(connection),
        child: Padding(
          padding: const EdgeInsets.only(left: 20),
          child: Row(
            children: [
              ChatAvatar(
                name: connection.name,
                avatarUrl: connection.avatar.isEmpty ? null : connection.avatar,
                size: 44,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(0, 12, 20, 12),
                  decoration: BoxDecoration(
                    border: showDivider
                        ? Border(
                            bottom: BorderSide(
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.07,
                              ),
                              width: 0.8,
                            ),
                          )
                        : null,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              connection.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.textMd(
                                color: colorScheme.onSurface,
                                weight: FontWeight.w700,
                              ),
                            ),
                            if (connection.organization.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                connection.organization,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.textSm(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      starting
                          ? const SkeletonBox(width: 20, height: 20, radius: 10)
                          : Icon(
                              Icons.chevron_right_rounded,
                              color: colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.6,
                              ),
                            ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _NewChatUserShimmer extends StatelessWidget {
  const _NewChatUserShimmer();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          SkeletonBox(width: 44, height: 44, radius: 22),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 130, height: 14, radius: 4),
                SizedBox(height: 6),
                SkeletonBox(width: 85, height: 10, radius: 4),
              ],
            ),
          ),
          SizedBox(width: 8),
          SkeletonBox(width: 20, height: 20, radius: 6),
        ],
      ),
    );
  }
}
