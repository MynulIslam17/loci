import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/app_colors.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/chat/data/models/chat_message_model.dart';
import 'package:loci/features/chat/data/models/chat_user_model.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';
import 'package:loci/features/chat/presentation/controllers/chat_controller.dart';
import 'package:loci/features/chat/presentation/controllers/chat_list_controller.dart';
import 'package:loci/features/chat/presentation/widgets/chat_avatar.dart';
import 'package:loci/features/chat/presentation/widgets/chat_message_shimmer.dart';
import 'package:loci/shared/widgets/adaptive_refresh.dart';

/// Colors shared by the bubbles, the typing indicator and the composer.
class _ChatColors {
  const _ChatColors._({
    required this.mine,
    required this.theirs,
    required this.onTheirs,
    required this.muted,
  });

  factory _ChatColors.of(BuildContext context) {
    final scheme = context.colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _ChatColors._(
      mine: const [AppColors.primaryG600, AppColors.primaryG700],
      theirs: dark ? scheme.surfaceContainerHigh : const Color(0xFFEFF1F3),
      onTheirs: scheme.onSurface,
      muted: scheme.onSurfaceVariant,
    );
  }

  /// My bubbles: a deep teal gradient, so white text stays readable.
  final List<Color> mine;
  final Color theirs;
  final Color onTheirs;
  final Color muted;

  /// Read ticks on my (teal) bubble.
  static const Color readTick = Color(0xFF9EEBFF);
}

class MessageScreen extends StatefulWidget {
  const MessageScreen({super.key});

  @override
  State<MessageScreen> createState() => _MessageScreenState();
}

class _MessageScreenState extends State<MessageScreen> {
  late final ChatController controller;
  final TextEditingController _input = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scroll = ScrollController();
  int _lastCount = 0;
  StreamSubscription? _msgSub;

  /// Shows the "jump to latest" button once the user scrolls up.
  final ValueNotifier<bool> _awayFromBottom = ValueNotifier(false);

  /// Messages that arrived while the user was scrolled up.
  final ValueNotifier<int> _unseen = ValueNotifier(0);

  late final ChatUserModel _other;

  /// Registered app-wide; provides live presence for the header status.
  ChatListController? get _listCtrl => Get.isRegistered<ChatListController>()
      ? Get.find<ChatListController>()
      : null;

  @override
  void initState() {
    super.initState();
    final args = (Get.arguments as Map?) ?? {};
    _other = ChatUserModel(
      id: (args['otherId'] ?? '').toString(),
      name: (args['otherName'] ?? '').toString(),
      avatar: args['otherAvatar']?.toString(),
      lastSeen: args['otherLastSeen']?.toString(),
    );

    controller = Get.put(
      ChatController(
        Get.find<ChatService>(),
        conversationId: args['conversationId']?.toString(),
        recipientId: args['recipientId']?.toString(),
        other: _other,
      ),
    );

    _lastCount = controller.messages.length;
    _msgSub = controller.messages.listen(_onMessagesChanged);
    _scroll.addListener(_onScroll);
  }

  /// In the reversed list, offset 0 is the newest message and
  /// maxScrollExtent is the oldest.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      controller.loadOlderMessages();
    }
    _awayFromBottom.value = position.pixels > 400;
    if (position.pixels < 60) _unseen.value = 0;
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    _awayFromBottom.dispose();
    _unseen.dispose();
    Get.delete<ChatController>();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;

    final editing = controller.editingMessage.value;
    if (editing != null) {
      if (text != (editing.content ?? '').trim()) {
        controller.editMessage(editing, text);
      }
      _cancelEdit();
      return;
    }

    controller.sendMessage(text);
    _input.clear();
    controller.onInputChanged('');
    _scrollToBottom();
  }

  void _sendQuick(String text) {
    HapticFeedback.selectionClick();
    controller.sendMessage(text);
  }

  /// Loads the message into the input box, Messenger-style.
  void _startEdit(ChatMessageModel msg) {
    controller.replyingTo.value = null;
    controller.editingMessage.value = msg;
    _input.text = msg.content ?? '';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
    _inputFocus.requestFocus();
  }

  void _cancelEdit() {
    controller.editingMessage.value = null;
    _input.clear();
    controller.onInputChanged('');
  }

  void _startReply(ChatMessageModel msg) {
    if (controller.editingMessage.value != null) _cancelEdit();
    controller.replyingTo.value = msg;
    _inputFocus.requestFocus();
  }

  void _copy(ChatMessageModel msg) {
    Clipboard.setData(ClipboardData(text: msg.content ?? ''));
    SnackbarService.success('Message copied', title: 'Copied');
  }

  void _scrollToBottom() {
    _unseen.value = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// Follows new messages when the user is at the bottom (or just sent one);
  /// otherwise counts them on the jump button.
  void _onMessagesChanged(List<ChatMessageModel> list) {
    final count = list.length;
    if (count == _lastCount) return;
    final initialLoad = _lastCount == 0;
    final grew = count > _lastCount;
    _lastCount = count;
    if (initialLoad || !grew) return;
    final mine = controller.isMine(list.last);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      if (mine || _scroll.position.pixels < 300) {
        _scrollToBottom();
      } else {
        _unseen.value++;
      }
    });
  }

  /// Facebook-style: "Active 20m ago" / "Active 3h ago" / "Active yesterday".
  /// Prefers the live lastSeen from `chat:user_offline` over the fetched one.
  String? _lastSeenText() {
    final iso = _listCtrl?.lastSeenFor(_other) ?? _other.lastSeen;
    if (iso == null) return null;
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return null;

    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Active just now';
    if (diff.inMinutes < 60) return 'Active ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Active ${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Active yesterday';
    return 'Active ${DateFormat('MMM d').format(dt)}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      // The body shrinks above the keyboard, so the composer and the newest
      // message stay in view while typing.
      resizeToAvoidBottomInset: true,
      appBar: _buildAppBar(colorScheme),
      body: Column(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusScope.of(context).unfocus(),
              child: Stack(
                children: [
                  Positioned.fill(child: _buildThread()),
                  Positioned(right: 16, bottom: 12, child: _buildJumpButton()),
                ],
              ),
            ),
          ),
          _Composer(
            controller: controller,
            input: _input,
            focusNode: _inputFocus,
            otherName: _other.name,
            onSend: _send,
            onCancelEdit: _cancelEdit,
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(ColorScheme colorScheme) {
    return AppBar(
      backgroundColor: colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
      leading: IconButton(
        tooltip: 'Back',
        icon: Icon(
          Icons.arrow_back_ios_new_rounded,
          color: colorScheme.onSurface,
          size: 20,
        ),
        onPressed: () => Get.back(),
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Divider(
          height: 1,
          thickness: 1,
          color: colorScheme.outline.withValues(alpha: 0.4),
        ),
      ),
      title: Row(
        children: [
          if (_listCtrl case final list?)
            Obx(
              () => ChatAvatar(
                name: _other.name,
                avatarUrl: _other.avatar,
                size: 40,
                showOnlineDot: list.isUserActive(_other),
              ),
            )
          else
            ChatAvatar(name: _other.name, avatarUrl: _other.avatar, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Obx(() {
              final typing = controller.otherIsTyping.value;
              final online = _listCtrl?.isUserActive(_other) ?? false;
              final status = typing
                  ? 'typing…'
                  : online
                  ? 'Active now'
                  : _lastSeenText();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _other.name.isEmpty ? 'Chat' : _other.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.textMd(
                      color: colorScheme.onSurface,
                      weight: FontWeight.w700,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: status == null
                        ? const SizedBox.shrink()
                        : Text(
                            status,
                            key: ValueKey(status),
                            maxLines: 1,
                            style: AppTextStyle.textXs(
                              color: typing || online
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                              weight: typing || online
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                  ),
                ],
              );
            }),
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
  }

  Widget _buildJumpButton() {
    return ValueListenableBuilder<bool>(
      valueListenable: _awayFromBottom,
      builder: (context, away, _) {
        final colorScheme = context.colorScheme;
        return AnimatedScale(
          scale: away ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutBack,
          child: ValueListenableBuilder<int>(
            valueListenable: _unseen,
            builder: (context, unseen, _) => Badge(
              isLabelVisible: unseen > 0,
              backgroundColor: colorScheme.primary,
              label: Text(unseen > 99 ? '99+' : '$unseen'),
              child: Material(
                color: colorScheme.surface,
                shape: const CircleBorder(),
                elevation: 3,
                shadowColor: Colors.black26,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _scrollToBottom,
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: colorScheme.onSurface,
                      size: 26,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildThread() {
    return Obx(() {
      final ctrl = controller;
      if (ctrl.isLoading.value && ctrl.messages.isEmpty) {
        return const ChatMessageShimmer();
      }
      if (ctrl.messages.isEmpty) {
        return AdaptiveRefresh(
          onRefresh: ctrl.loadMessages,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: _EmptyThread(other: _other, onQuickSend: _sendQuick),
              ),
            ),
          ),
        );
      }

      final entries = _buildEntries(ctrl.messages);
      final showTopLoader = ctrl.isLoadingMore.value;
      // Reverse list: index 0 is the bottom, where the typing bubble sits.
      final showTyping = ctrl.otherIsTyping.value;
      final typingOffset = showTyping ? 1 : 0;

      return ListView.builder(
        controller: _scroll,
        reverse: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        itemCount: entries.length + typingOffset + (showTopLoader ? 1 : 0),
        itemBuilder: (context, index) {
          if (showTyping && index == 0) {
            return _TypingBubble(
              otherName: _other.name,
              otherAvatar: _other.avatar,
            );
          }
          final entryIndex = index - typingOffset;
          if (entryIndex >= entries.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          return switch (entries[entries.length - 1 - entryIndex]) {
            _DayEntry(:final day) => _DaySeparator(day: day),
            final _MessageEntry e => _buildMessage(ctrl, e),
          };
        },
      );
    });
  }

  Widget _buildMessage(ChatController ctrl, _MessageEntry e) {
    final msg = e.message;
    final isMe = ctrl.isMine(msg);
    final actionable =
        !msg.isDeleted && msg.status != 'sending' && msg.status != 'failed';
    final reply = msg.replyTo;
    String? replyAuthor;
    if (reply != null) {
      final original = ctrl.messages.firstWhereOrNull((m) => m.id == reply.id);
      if (original != null) {
        replyAuthor = ctrl.isMine(original)
            ? 'You'
            : (_other.name.isEmpty ? 'Them' : _other.name);
      }
    }

    return _SwipeToReply(
      key: ValueKey('swipe-${msg.id}'),
      enabled: actionable,
      onReply: () => _startReply(msg),
      child: _MessageBubble(
        message: msg,
        isMe: isMe,
        isFirstInGroup: e.isFirst,
        isLastInGroup: e.isLast,
        otherAvatar: _other.avatar,
        otherName: _other.name,
        myReaction: msg.myReaction(ctrl.myId),
        replyText: reply == null ? null : ctrl.replyPreviewText(reply),
        replyAuthor: replyAuthor,
        onLongPress: () => _showMessageActions(msg),
        onRetry: () => ctrl.retryMessage(msg),
        onDoubleTap: actionable ? () => ctrl.toggleReaction(msg, '❤️') : null,
        // Tap a chip: same emoji removes my reaction, a different one
        // switches to it.
        onToggleReaction: actionable
            ? (emoji) => ctrl.toggleReaction(msg, emoji)
            : null,
      ),
    );
  }

  /// Day separators plus messages, oldest first. Consecutive messages from
  /// the same person within a few minutes form a group: tighter spacing, one
  /// avatar, and rounder outer corners.
  List<_Entry> _buildEntries(List<ChatMessageModel> messages) {
    const groupGap = Duration(minutes: 5);
    final entries = <_Entry>[];
    DateTime? prevTime;
    DateTime? prevDay;
    for (var i = 0; i < messages.length; i++) {
      final msg = messages[i];
      final time = _localTime(msg) ?? prevTime ?? DateTime.now();
      final day = DateTime(time.year, time.month, time.day);
      if (prevDay == null || day != prevDay) entries.add(_DayEntry(day));

      bool joins(ChatMessageModel a, ChatMessageModel b) {
        final ta = _localTime(a);
        final tb = _localTime(b);
        if (controller.isMine(a) != controller.isMine(b)) return false;
        if (ta == null || tb == null) return true;
        if (ta.day != tb.day || ta.month != tb.month || ta.year != tb.year) {
          return false;
        }
        return tb.difference(ta).abs() < groupGap;
      }

      final isFirst = i == 0 || day != prevDay || !joins(messages[i - 1], msg);
      final isLast = i == messages.length - 1 || !joins(msg, messages[i + 1]);
      entries.add(_MessageEntry(msg, isFirst: isFirst, isLast: isLast));
      prevTime = time;
      prevDay = day;
    }
    return entries;
  }

  static DateTime? _localTime(ChatMessageModel m) =>
      m.createdAt == null ? null : DateTime.tryParse(m.createdAt!)?.toLocal();

  static const List<String> _quickEmojis = ['❤️', '👍', '😂', '😮', '😢', '🙏'];

  void _showMessageActions(ChatMessageModel msg) {
    FocusManager.instance.primaryFocus?.unfocus();
    final isMe = controller.isMine(msg);
    final deleted = msg.isDeleted;
    final sending = msg.status == 'sending';
    final failed = msg.status == 'failed';
    if (sending) return;
    HapticFeedback.mediumImpact();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        final colorScheme = sheetContext.colorScheme;
        final myReaction = msg.myReaction(controller.myId);
        final hasText = (msg.content ?? '').isNotEmpty;

        Widget action(
          IconData icon,
          String label, {
          String? subtitle,
          Color? color,
          required VoidCallback onTap,
        }) {
          final c = color ?? colorScheme.onSurface;
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: Icon(icon, color: c),
            title: Text(
              label,
              style: AppTextStyle.textSm(color: c, weight: FontWeight.w600),
            ),
            subtitle: subtitle == null
                ? null
                : Text(
                    subtitle,
                    style: AppTextStyle.textXs(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
            onTap: () {
              Navigator.pop(sheetContext);
              onTap();
            },
          );
        }

        return Container(
          margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(24),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.outline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                if (!deleted && !failed)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(40),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: _quickEmojis.map((emoji) {
                        final selected = myReaction == emoji;
                        return InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            HapticFeedback.selectionClick();
                            controller.toggleReaction(msg, emoji);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: selected
                                  ? colorScheme.primary.withValues(alpha: 0.18)
                                  : Colors.transparent,
                            ),
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 28),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                const SizedBox(height: 8),
                if (isMe && failed)
                  action(
                    Icons.refresh_rounded,
                    'Try sending again',
                    color: colorScheme.primary,
                    onTap: () => controller.retryMessage(msg),
                  ),
                if (!deleted && !failed)
                  action(
                    Icons.reply_rounded,
                    'Reply',
                    onTap: () => _startReply(msg),
                  ),
                if (!deleted && hasText)
                  action(Icons.copy_rounded, 'Copy', onTap: () => _copy(msg)),
                if (isMe && !deleted && !failed && msg.canEdit)
                  action(
                    Icons.edit_outlined,
                    'Edit',
                    onTap: () => _startEdit(msg),
                  ),
                // Gated by the server's canUnsend flag + time window; the
                // server re-checks and the controller rolls back on rejection.
                if (isMe && !deleted && msg.canUnsend)
                  action(
                    Icons.undo_rounded,
                    'Unsend',
                    subtitle: 'Removes the message for everyone',
                    color: colorScheme.error,
                    onTap: () => controller.unsendMessage(msg),
                  ),
                action(
                  Icons.delete_outline_rounded,
                  'Delete for me',
                  onTap: () => controller.deleteForMe(msg),
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ── Thread entries ──────────────────────────────────────────────────────────

sealed class _Entry {
  const _Entry();
}

class _DayEntry extends _Entry {
  const _DayEntry(this.day);
  final DateTime day;
}

class _MessageEntry extends _Entry {
  const _MessageEntry(
    this.message, {
    required this.isFirst,
    required this.isLast,
  });
  final ChatMessageModel message;
  final bool isFirst;
  final bool isLast;
}

class _DaySeparator extends StatelessWidget {
  const _DaySeparator({required this.day});

  final DateTime day;

  String _label() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = today.difference(day).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    if (days < 7) return DateFormat('EEEE').format(day);
    if (day.year == now.year) return DateFormat('EEE, d MMM').format(day);
    return DateFormat('d MMM yyyy').format(day);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            _label(),
            style: AppTextStyle.textXs(
              color: colorScheme.onSurfaceVariant,
              weight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyThread extends StatelessWidget {
  const _EmptyThread({required this.other, required this.onQuickSend});

  final ChatUserModel other;
  final ValueChanged<String> onQuickSend;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final first = other.name.trim().split(RegExp(r'\s+')).first;
    final greetings = [
      '👋 Hi${first.isEmpty ? '' : ' $first'}!',
      'Hey, how are you?',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ChatAvatar(name: other.name, avatarUrl: other.avatar, size: 84),
          const SizedBox(height: 14),
          Text(
            other.name.isEmpty ? 'New conversation' : other.name,
            textAlign: TextAlign.center,
            style: AppTextStyle.textLg(
              color: colorScheme.onSurface,
              weight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'You\'re connected on Loci. Say hello to start the conversation.',
            textAlign: TextAlign.center,
            style: AppTextStyle.textSm(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final text in greetings)
                ActionChip(
                  label: Text(text),
                  labelStyle: AppTextStyle.textSm(
                    color: colorScheme.primary,
                    weight: FontWeight.w600,
                  ),
                  backgroundColor: colorScheme.primary.withValues(alpha: 0.08),
                  side: BorderSide(
                    color: colorScheme.primary.withValues(alpha: 0.3),
                  ),
                  shape: const StadiumBorder(),
                  onPressed: () => onQuickSend(text),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Composer ────────────────────────────────────────────────────────────────

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.input,
    required this.focusNode,
    required this.otherName,
    required this.onSend,
    required this.onCancelEdit,
  });

  final ChatController controller;
  final TextEditingController input;
  final FocusNode focusNode;
  final String otherName;
  final VoidCallback onSend;
  final VoidCallback onCancelEdit;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Material(
      color: colorScheme.surface,
      child: SafeArea(
        top: false,
        // With the keyboard open the bottom inset is 0; keep a small gap.
        minimum: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                alignment: Alignment.bottomCenter,
                child: _banner(colorScheme),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 46),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: colorScheme.outline.withValues(alpha: 0.5),
                        ),
                      ),
                      child: TextField(
                        controller: input,
                        focusNode: focusNode,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        onChanged: (value) {
                          // Editing an old message isn't "typing" to them.
                          if (controller.editingMessage.value == null) {
                            controller.onInputChanged(value);
                          }
                        },
                        style: AppTextStyle.textSm(
                          color: colorScheme.onSurface,
                        ).copyWith(height: 1.35),
                        cursorColor: colorScheme.primary,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Message',
                          hintStyle: AppTextStyle.textSm(
                            color: colorScheme.onSurfaceVariant,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.fromLTRB(
                            18,
                            13,
                            18,
                            13,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _sendButton(colorScheme),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Replying to …" or "Edit message" strip above the field.
  Widget _banner(ColorScheme colorScheme) {
    return Obx(() {
      final editing = controller.editingMessage.value;
      final replying = controller.replyingTo.value;
      if (editing == null && replying == null) {
        return const SizedBox(width: double.infinity);
      }
      final isEdit = editing != null;
      final target = editing ?? replying!;
      final title = isEdit
          ? 'Edit message'
          : controller.isMine(target)
          ? 'Replying to yourself'
          : 'Replying to ${otherName.isEmpty ? 'them' : otherName}';
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: colorScheme.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border(
            left: BorderSide(color: colorScheme.primary, width: 3),
          ),
        ),
        child: Row(
          children: [
            Icon(
              isEdit ? Icons.edit_outlined : Icons.reply_rounded,
              size: 18,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.textXs(
                      color: colorScheme.primary,
                      weight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    target.content ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.textXs(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: isEdit ? 'Cancel edit' : 'Cancel reply',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              onPressed: isEdit
                  ? onCancelEdit
                  : () => controller.replyingTo.value = null,
            ),
          ],
        ),
      );
    });
  }

  /// Send (or confirm-edit) button. Disabled while empty, and in edit mode
  /// also while the text is unchanged from the original.
  Widget _sendButton(ColorScheme colorScheme) {
    return Obx(() {
      final editing = controller.editingMessage.value;
      return ValueListenableBuilder<TextEditingValue>(
        valueListenable: input,
        builder: (context, value, _) {
          final text = value.text.trim();
          final enabled =
              text.isNotEmpty &&
              (editing == null || text != (editing.content ?? '').trim());
          return Semantics(
            button: true,
            enabled: enabled,
            label: editing != null ? 'Save edit' : 'Send message',
            child: GestureDetector(
              onTap: enabled ? onSend : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: enabled
                      ? const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            AppColors.primaryG500,
                            AppColors.primaryG700,
                          ],
                        )
                      : null,
                  color: enabled
                      ? null
                      : colorScheme.onSurface.withValues(alpha: 0.08),
                ),
                child: AnimatedScale(
                  scale: enabled ? 1 : 0.9,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    editing != null ? Icons.check_rounded : Icons.send_rounded,
                    color: enabled
                        ? Colors.white
                        : colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                    size: 21,
                  ),
                ),
              ),
            ),
          );
        },
      );
    });
  }
}

// ── Bubbles ─────────────────────────────────────────────────────────────────

/// Drag a message to the right to reply, like WhatsApp and Messenger.
class _SwipeToReply extends StatefulWidget {
  const _SwipeToReply({
    super.key,
    required this.enabled,
    required this.onReply,
    required this.child,
  });

  final bool enabled;
  final VoidCallback onReply;
  final Widget child;

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply>
    with SingleTickerProviderStateMixin {
  static const double _trigger = 56;
  static const double _max = 80;

  late final AnimationController _back = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..addListener(() => setState(() => _dx = _back.value));
  double _dx = 0;
  bool _armed = false;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails d) {
    _back.stop();
    setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, _max));
    final armed = _dx >= _trigger;
    if (armed && !_armed) HapticFeedback.lightImpact();
    _armed = armed;
  }

  void _end([DragEndDetails? _]) {
    if (_armed) widget.onReply();
    _armed = false;
    _back.value = _dx;
    _back.animateTo(0, curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final progress = (_dx / _trigger).clamp(0.0, 1.0);
    return GestureDetector(
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: _end,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned(
            left: 4,
            child: Opacity(
              opacity: progress,
              child: Transform.scale(
                scale: 0.6 + 0.4 * progress,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: context.colorScheme.surfaceContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.reply_rounded,
                    size: 18,
                    color: context.colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
          Transform.translate(offset: Offset(_dx, 0), child: widget.child),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessageModel message;
  final bool isMe;
  final bool isFirstInGroup;
  final bool isLastInGroup;
  final String? otherAvatar;
  final String otherName;
  final String? myReaction;
  final String? replyText;
  final String? replyAuthor;
  final VoidCallback onLongPress;
  final VoidCallback? onRetry;
  final VoidCallback? onDoubleTap;
  final ValueChanged<String>? onToggleReaction;

  const _MessageBubble({
    required this.message,
    required this.isMe,
    required this.isFirstInGroup,
    required this.isLastInGroup,
    required this.otherAvatar,
    required this.otherName,
    required this.myReaction,
    required this.replyText,
    required this.replyAuthor,
    required this.onLongPress,
    this.onRetry,
    required this.onDoubleTap,
    required this.onToggleReaction,
  });

  static const double _avatarSize = 28;
  static const Radius _round = Radius.circular(20);
  static const Radius _tight = Radius.circular(6);

  @override
  Widget build(BuildContext context) {
    final colors = _ChatColors.of(context);
    final colorScheme = context.colorScheme;
    final deleted = message.isDeleted;
    final failed = message.status == 'failed';
    final hasReactions = !deleted && message.reactions.isNotEmpty;
    final maxWidth = MediaQuery.sizeOf(context).width * 0.76;

    // Outer corners stay round; the corners facing the rest of the group on
    // the sender's side are tighter, so a group reads as one block.
    final radius = isMe
        ? BorderRadius.only(
            topLeft: _round,
            bottomLeft: _round,
            topRight: isFirstInGroup ? _round : _tight,
            bottomRight: isLastInGroup ? _round : _tight,
          )
        : BorderRadius.only(
            topRight: _round,
            bottomRight: _round,
            topLeft: isFirstInGroup ? _round : _tight,
            bottomLeft: isLastInGroup ? _round : _tight,
          );

    final onBubble = isMe ? Colors.white : colors.onTheirs;
    final metaColor = isMe
        ? Colors.white.withValues(alpha: 0.75)
        : colors.muted;

    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 7),
      decoration: BoxDecoration(
        gradient: isMe && !deleted
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: failed
                    ? colors.mine.map((c) => c.withValues(alpha: 0.6)).toList()
                    : colors.mine,
              )
            : null,
        color: deleted
            ? Colors.transparent
            : isMe
            ? null
            : colors.theirs,
        border: deleted ? Border.all(color: colorScheme.outline) : null,
        borderRadius: radius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!deleted && message.replyTo != null) ...[
            _ReplyQuote(author: replyAuthor, text: replyText, onMine: isMe),
            const SizedBox(height: 6),
          ],
          if (deleted)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.block_rounded, size: 15, color: colors.muted),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    isMe
                        ? 'You unsent a message'
                        : '${otherName.isEmpty ? 'They' : otherName} unsent a message',
                    style: AppTextStyle.textSm(
                      color: colors.muted,
                    ).copyWith(fontStyle: FontStyle.italic),
                  ),
                ),
              ],
            )
          else
            _TextWithMeta(
              text: message.content ?? '',
              textColor: onBubble,
              meta: _Meta(message: message, isMe: isMe, color: metaColor),
              metaLabel: _Meta.label(message),
              showTicks: isMe,
            ),
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: isLastInGroup ? 10 : 2),
      child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[
            if (isLastInGroup)
              Padding(
                padding: EdgeInsets.only(bottom: hasReactions ? 12 : 0),
                child: ChatAvatar(
                  name: otherName,
                  avatarUrl: otherAvatar,
                  size: _avatarSize,
                ),
              )
            else
              const SizedBox(width: _avatarSize),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isMe
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Padding(
                      // Room for the reaction chip overlapping the corner.
                      padding: EdgeInsets.only(bottom: hasReactions ? 14 : 0),
                      child: GestureDetector(
                        onTap: failed
                            ? onRetry
                            : () =>
                                  FocusManager.instance.primaryFocus?.unfocus(),
                        onLongPress: onLongPress,
                        onDoubleTap: onDoubleTap,
                        child: bubble,
                      ),
                    ),
                    if (hasReactions)
                      Positioned(
                        bottom: 0,
                        right: isMe ? 8 : null,
                        left: isMe ? null : 8,
                        child: _ReactionChips(
                          message: message,
                          myReaction: myReaction,
                          onToggle: onToggleReaction,
                        ),
                      ),
                  ],
                ),
                if (failed && isMe)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, right: 4),
                    child: GestureDetector(
                      onTap: onRetry,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 14,
                            color: colorScheme.error,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Not sent · Tap to retry',
                            style: AppTextStyle.textXs(
                              color: colorScheme.error,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Message text with the time (and ticks) tucked into the last line when it
/// fits, or on a line of their own when it doesn't — like WhatsApp.
class _TextWithMeta extends StatelessWidget {
  const _TextWithMeta({
    required this.text,
    required this.textColor,
    required this.meta,
    required this.metaLabel,
    required this.showTicks,
  });

  final String text;
  final Color textColor;
  final Widget meta;
  final String metaLabel;
  final bool showTicks;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final metaStyle = AppTextStyle.textXs(color: textColor);
    final painter = TextPainter(
      text: TextSpan(text: metaLabel, style: metaStyle.copyWith(fontSize: 11)),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout();
    final metaWidth = painter.width + (showTicks ? 20 : 0) + 10;
    painter.dispose();

    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: text),
                // Invisible room for the time on the last line.
                WidgetSpan(child: SizedBox(width: metaWidth, height: 12)),
              ],
            ),
            style: AppTextStyle.textMd(
              color: textColor,
            ).copyWith(height: 1.3, fontSize: 15.5),
          ),
        ),
        Positioned(right: 0, bottom: 0, child: meta),
      ],
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.message, required this.isMe, required this.color});

  final ChatMessageModel message;
  final bool isMe;
  final Color color;

  static String label(ChatMessageModel m) {
    final time = _time(m.createdAt);
    return m.isEdited && !m.isDeleted ? 'edited  $time' : time;
  }

  static String _time(String? iso) {
    if (iso == null) return '';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    return DateFormat('h:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final style = AppTextStyle.textXs(color: color).copyWith(fontSize: 11);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (message.isEdited && !message.isDeleted) ...[
          Text('edited', style: style.copyWith(fontStyle: FontStyle.italic)),
          const SizedBox(width: 4),
        ],
        Text(_time(message.createdAt), style: style),
        if (isMe) ...[const SizedBox(width: 3), _tick()],
      ],
    );
  }

  /// Clock while sending, ! failed, ✓ sent, ✓✓ delivered, bright ✓✓ read.
  Widget _tick() {
    return switch (message.status) {
      'failed' => Icon(Icons.error_outline_rounded, size: 15, color: color),
      'sending' => Icon(Icons.access_time_rounded, size: 13, color: color),
      'read' => const Icon(
        Icons.done_all_rounded,
        size: 16,
        color: _ChatColors.readTick,
      ),
      'delivered' => Icon(Icons.done_all_rounded, size: 16, color: color),
      _ => Icon(Icons.done_rounded, size: 16, color: color),
    };
  }
}

class _ReplyQuote extends StatelessWidget {
  const _ReplyQuote({
    required this.author,
    required this.text,
    required this.onMine,
  });

  final String? author;
  final String? text;
  final bool onMine;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final accent = onMine ? Colors.white : colorScheme.primary;
    final available = (text ?? '').isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: (onMine ? Colors.white : colorScheme.primary).withValues(
          alpha: onMine ? 0.16 : 0.1,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: accent, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (author != null)
            Text(
              author!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.textXs(
                color: accent,
                weight: FontWeight.w700,
              ),
            ),
          Text(
            // No text on a live quote: I removed the original from my history.
            available ? text! : 'Original message unavailable',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.textXs(
              color: onMine
                  ? Colors.white.withValues(alpha: 0.85)
                  : colorScheme.onSurfaceVariant,
            ).copyWith(fontStyle: available ? null : FontStyle.italic),
          ),
        ],
      ),
    );
  }
}

class _ReactionChips extends StatelessWidget {
  final ChatMessageModel message;
  final String? myReaction;

  /// Tapping a chip toggles my reaction: same emoji removes it, a different
  /// one switches to it (one reaction per user, server-enforced).
  final ValueChanged<String>? onToggle;

  const _ReactionChips({
    required this.message,
    required this.myReaction,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final counts = <String, int>{};
    for (final r in message.reactions) {
      counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
    }
    final mine = myReaction != null && counts.containsKey(myReaction);
    final total = message.reactions.length;

    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: mine
              ? colorScheme.primary
              : colorScheme.outline.withValues(alpha: 0.6),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Text.rich(
        TextSpan(
          children: [
            // No color on the emoji span: forcing a color makes ❤️ fall back
            // to the monochrome (black) text glyph.
            TextSpan(
              text: counts.keys.take(3).join(),
              style: const TextStyle(fontSize: 13),
            ),
            if (total > 1)
              TextSpan(
                text: ' $total',
                style: AppTextStyle.textXs(
                  color: colorScheme.onSurfaceVariant,
                  weight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
    if (onToggle == null) return chip;
    // Tapping removes my reaction, or adds the first one shown.
    return GestureDetector(
      onTap: () => onToggle!(mine ? myReaction! : counts.keys.first),
      child: chip,
    );
  }
}

/// Messenger-style typing bubble: the other person's avatar next to a bubble
/// with three pulsing dots. Shown as the bottom row while `chat:typing`
/// reports `isTyping: true`; the server retracts it if their socket drops.
class _TypingBubble extends StatefulWidget {
  const _TypingBubble({required this.otherName, required this.otherAvatar});

  final String otherName;
  final String? otherAvatar;

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _ChatColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ChatAvatar(
            name: widget.otherName,
            avatarUrl: widget.otherAvatar,
            size: _MessageBubble._avatarSize,
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: colors.theirs,
              borderRadius: BorderRadius.circular(20),
            ),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(3, (i) {
                    // Stagger each dot a fifth of a cycle apart.
                    final phase = (_controller.value - i * 0.2) % 1.0;
                    final wave = math.sin(phase * math.pi * 2);
                    final lift = wave > 0 ? wave : 0.0;
                    return Padding(
                      padding: EdgeInsets.only(
                        left: i == 0 ? 0 : 4,
                        bottom: lift * 4,
                      ),
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.muted.withValues(
                            alpha: 0.4 + lift * 0.6,
                          ),
                        ),
                      ),
                    );
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
