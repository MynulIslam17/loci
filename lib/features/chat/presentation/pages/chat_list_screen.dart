import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/chat/data/models/conversation_model.dart';
import 'package:loci/features/chat/presentation/controllers/chat_list_controller.dart';
import 'package:loci/features/chat/presentation/widgets/chat_avatar.dart';
import 'package:loci/features/chat/presentation/widgets/chat_list_shimmer.dart';
import 'package:loci/features/chat/presentation/widgets/new_chat_sheet.dart';
import 'package:loci/routes/app_routes.dart';
import 'package:loci/shared/widgets/adaptive_refresh.dart';
import 'package:loci/shared/widgets/confirm_dialog.dart';
import 'package:loci/shared/widgets/custom_appbar.dart';
import 'package:loci/shared/widgets/custom_text_field.dart';
import 'package:loci/shared/widgets/empty_state.dart';
import 'package:loci/shared/widgets/error_state.dart';
import 'package:loci/shared/widgets/scroll_away_search_app_bar.dart';

/// The user's conversations. The search field scrolls with the list; once it
/// is gone, search moves into the app bar (same as Communities).
class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  static const double _searchBlockHeight = 68;
  static const String _searchHint = 'Search chats';

  final ChatListController controller = Get.find<ChatListController>();
  final AuthController _auth = Get.find<AuthController>();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _scroll = ScrollController();
  final _query = ''.obs;
  late final ScrollAwaySearch _appBarSearch;

  String get _myId => _auth.userModel?.id ?? '';

  @override
  void initState() {
    super.initState();
    _appBarSearch = ScrollAwaySearch(
      scrollController: _scroll,
      pageFocusNode: _searchFocusNode,
      threshold: _searchBlockHeight - 8,
    );
    controller.fetchConversations();
  }

  @override
  void dispose() {
    _appBarSearch.dispose();
    _scroll.dispose();
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) =>
      _query.value = value.trim().toLowerCase();

  void _clearSearch() {
    _searchController.clear();
    _query.value = '';
  }

  void _openNewChat() {
    _appBarSearch.unfocusAll();
    NewChatSheet.show(context);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: CustomAppbar(
        title: 'Chats',
        titleWidget: SearchAppBarTitle(
          search: _appBarSearch,
          title: 'Chats',
          controller: _searchController,
          hintText: _searchHint,
          onChanged: _onSearchChanged,
          onSubmitted: _onSearchChanged,
          onClear: _clearSearch,
        ),
        actions: [
          SearchAppBarAction(search: _appBarSearch, tooltip: _searchHint),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'new-chat',
        backgroundColor: colorScheme.primary,
        foregroundColor: Colors.white,
        onPressed: _openNewChat,
        icon: const Icon(Icons.edit_square, size: 20),
        label: Text(
          'New chat',
          style: AppTextStyle.textSm(
            color: Colors.white,
            weight: FontWeight.w700,
          ),
        ),
      ),
      body: AdaptiveRefresh(
        onRefresh: () => controller.fetchConversations(isRefresh: true),
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            // Only paginate the full list; a filtered view has no next page.
            if (_query.value.isEmpty &&
                notification.metrics.pixels >=
                    notification.metrics.maxScrollExtent - 300) {
              controller.loadMore();
            }
            return false;
          },
          child: Obx(() {
            final ctrl = controller;
            final query = _query.value;
            final items = _filter(ctrl.conversations.toList(), query);
            return CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverToBoxAdapter(child: _buildSearchField(colorScheme)),
                ..._buildContent(ctrl, items, query),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _buildSearchField(ColorScheme colorScheme) {
    return SizedBox(
      height: _searchBlockHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: CustomTextField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          hintText: _searchHint,
          borderColor: colorScheme.outline,
          fontSize: 14,
          textColor: colorScheme.onSurface,
          hintTextColor: colorScheme.onSurfaceVariant,
          onChanged: _onSearchChanged,
          showClearButton: true,
          onClear: _clearSearch,
          textInputAction: TextInputAction.search,
          prefixIcon: Icon(Icons.search_rounded, color: colorScheme.primary),
        ),
      ),
    );
  }

  List<Widget> _buildContent(
    ChatListController ctrl,
    List<ConversationModel> items,
    String query,
  ) {
    if (ctrl.showInitialShimmer && ctrl.conversations.isEmpty) {
      return const [SliverToBoxAdapter(child: ChatListShimmer())];
    }
    if (ctrl.errorMessage.value != null && ctrl.conversations.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorStateWidget(
            message: ctrl.errorMessage.value!,
            onRetry: ctrl.fetchConversations,
          ),
        ),
      ];
    }
    if (items.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 80),
            child: EmptyState(
              icon: query.isEmpty
                  ? Icons.forum_outlined
                  : Icons.search_off_rounded,
              title: query.isEmpty
                  ? 'No conversations yet'
                  : 'No chats match "$query"',
              subtitle: query.isEmpty
                  ? 'Message one of your connections to get started.'
                  : 'Try a different name.',
              action: query.isEmpty
                  ? FilledButton.icon(
                      onPressed: _openNewChat,
                      icon: const Icon(Icons.edit_square, size: 18),
                      label: const Text('Start a chat'),
                    )
                  : null,
            ),
          ),
        ),
      ];
    }

    return [
      SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, index) => _ConversationTile(
          conversation: items[index],
          myId: _myId,
          controller: ctrl,
          onOpen: _appBarSearch.unfocusAll,
          onDelete: _confirmDelete,
        ),
      ),
      if (ctrl.isLoadingMore)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        ),
      // Room for the "New chat" button, so it never covers the last chat.
      SliverToBoxAdapter(
        child: SizedBox(height: 96 + MediaQuery.paddingOf(context).bottom),
      ),
    ];
  }

  List<ConversationModel> _filter(List<ConversationModel> list, String query) {
    if (query.isEmpty) return list;
    return list.where((c) {
      final name = c.other(_myId)?.name.toLowerCase() ?? '';
      return name.contains(query);
    }).toList();
  }

  Future<bool> _confirmDelete(ConversationModel conv) async {
    final name = conv.other(_myId)?.name;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete conversation?',
      message:
          'This hides the chat with ${name ?? 'this user'} for you. '
          'A new message will start the conversation again.',
      confirmText: 'Delete',
      isDestructive: true,
    );
    if (confirmed) controller.deleteConversation(conv.id);
    // The controller removes the row itself; Dismissible must not.
    return false;
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    required this.myId,
    required this.controller,
    required this.onOpen,
    required this.onDelete,
  });

  final ConversationModel conversation;
  final String myId;
  final ChatListController controller;
  final VoidCallback onOpen;
  final Future<bool> Function(ConversationModel) onDelete;

  static const Color _pendingColor = Color(0xFFD97706);
  static const Color _readBlue = Color(0xFF34B7F1);

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final conv = conversation;
    final other = conv.other(myId);
    final unread = conv.unreadCount;
    final isTyping = controller.isTyping(conv.id);
    final isPending = conv.lastMessage?.status == 'sending';
    final online = controller.isUserActive(other);
    final hasUnread = unread > 0;

    final tile = InkWell(
      onTap: () {
        onOpen();
        controller.clearUnread(conv.id);
        Get.toNamed(
          AppRoutes.message,
          arguments: {
            'conversationId': conv.id,
            'otherId': other?.id,
            'otherName': other?.name,
            'otherAvatar': other?.avatar,
            'otherLastSeen': other?.lastSeen,
          },
        );
      },
      onLongPress: () => onDelete(conv),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            ChatAvatar(
              name: other?.name ?? '',
              avatarUrl: other?.avatar,
              size: 54,
              showOnlineDot: online,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          other?.name ?? 'Unknown',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.textMd(
                            color: colorScheme.onSurface,
                            weight: hasUnread
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isPending
                            ? 'Sending…'
                            : _timeLabel(conv.lastActivityAt),
                        style: AppTextStyle.textXs(
                          color: isPending
                              ? _pendingColor
                              : hasUnread
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          weight: hasUnread || isPending
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (!isTyping && _lastMessageIsMine(conv)) ...[
                        _statusTick(conv.lastMessage!.status, colorScheme),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          isTyping ? 'typing…' : _previewText(conv),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: isTyping
                              ? AppTextStyle.textSm(
                                  color: colorScheme.primary,
                                  weight: FontWeight.w600,
                                ).copyWith(fontStyle: FontStyle.italic)
                              : AppTextStyle.textSm(
                                  color: hasUnread
                                      ? colorScheme.onSurface
                                      : colorScheme.onSurfaceVariant,
                                  weight: hasUnread
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                        ),
                      ),
                      if (hasUnread) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                          constraints: const BoxConstraints(
                            minWidth: 22,
                            minHeight: 22,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            unread > 99 ? '99+' : '$unread',
                            style: AppTextStyle.textXs(
                              color: Colors.white,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    // Swipe left to delete, with the same confirmation as a long press.
    return Dismissible(
      key: ValueKey('conv-${conv.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => onDelete(conv),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        color: colorScheme.error,
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline_rounded, color: Colors.white),
            SizedBox(height: 2),
            Text('Delete', style: TextStyle(color: Colors.white, fontSize: 12)),
          ],
        ),
      ),
      child: tile,
    );
  }

  bool _lastMessageIsMine(ConversationModel conv) {
    final lm = conv.lastMessage;
    if (lm == null || lm.isDeleted) return false;
    if (lm.status == 'sending') return true;
    if (myId.isNotEmpty && lm.sender.id == myId) return true;
    return lm.sender.id == 'me';
  }

  /// 🕒 sending, ✓ sent, ✓✓ delivered, blue ✓✓ read.
  Widget _statusTick(String status, ColorScheme colorScheme) {
    return switch (status) {
      'sending' => const Icon(
        Icons.access_time_rounded,
        size: 14,
        color: _pendingColor,
      ),
      'read' => const Icon(Icons.done_all, size: 16, color: _readBlue),
      'delivered' => Icon(
        Icons.done_all,
        size: 16,
        color: colorScheme.onSurfaceVariant,
      ),
      _ => Icon(Icons.done, size: 16, color: colorScheme.onSurfaceVariant),
    };
  }

  String _previewText(ConversationModel conv) {
    final lm = conv.lastMessage;
    if (lm == null) return 'Say hello 👋';
    if (lm.isDeleted) {
      return lm.sender.id == myId
          ? 'You unsent a message'
          : '${conv.other(myId)?.name ?? 'They'} unsent a message';
    }
    // Attachment-only messages have no text: describe the attachment.
    if ((lm.content ?? '').isEmpty && lm.attachments.isNotEmpty) {
      return switch (lm.attachments.first.type) {
        'image' => '📷 Photo',
        'video' => '🎥 Video',
        'audio' => '🎤 Voice message',
        _ => '📎 File',
      };
    }
    return lm.content ?? '';
  }

  String _timeLabel(String? iso) {
    if (iso == null) return '';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(dt.year, dt.month, dt.day);
    final days = today.difference(day).inDays;
    if (days == 0) return DateFormat('h:mm a').format(dt);
    if (days == 1) return 'Yesterday';
    if (days < 7) return DateFormat('EEE').format(dt);
    if (dt.year == now.year) return DateFormat('MMM d').format(dt);
    return DateFormat('d/M/yy').format(dt);
  }
}
