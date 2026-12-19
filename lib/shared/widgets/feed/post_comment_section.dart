import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:loci/core/utils/dialog_helper.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/shared/widgets/custom_image_container.dart';
import 'package:loci/shared/widgets/custom_text_field.dart';
import 'package:loci/shared/widgets/error_state.dart';
import 'package:loci/core/utils/time_parser.dart';
import 'package:loci/features/community/data/models/comment_model.dart';
import 'package:loci/features/profile/presentation/user_profile_navigation.dart';
import 'package:loci/features/main_nav/presentation/widgets/ios_glass_bottom_nav_bar.dart';

class PostCommentSection extends StatelessWidget {
  final List<CommentModel> comments;
  final TextEditingController controller;
  final String currentUserImage;
  final bool isLoading;
  final bool paginationLoading;
  final bool isSending;

  /// Sends a comment. Returning `false` (or throwing) means it wasn't posted:
  /// the text stays in the field so the user can retry. Any other result,
  /// including `void`, clears the field.
  final FutureOr<Object?> Function(String)? onSendTap;
  final ScrollController scrollController;

  /// Set when the comments couldn't load; shown with [onRetry] instead of
  /// the misleading "No comments yet".
  final String? loadErrorMessage;
  final VoidCallback? onRetry;

  /// Shows "Delete" under comments the viewer may delete.
  final bool Function(CommentModel comment)? canDelete;
  final void Function(CommentModel comment)? onDelete;

  /// Shows "Report comment" for comments the viewer may report.
  final bool Function(CommentModel comment)? canReport;
  final void Function(CommentModel comment)? onReport;

  const PostCommentSection({
    super.key,
    required this.comments,
    required this.controller,
    required this.currentUserImage,
    this.isLoading = false,
    this.isSending = false,
    this.onSendTap,
    required this.scrollController,
    required this.paginationLoading,
    this.loadErrorMessage,
    this.onRetry,
    this.canDelete,
    this.onDelete,
    this.canReport,
    this.onReport,
  });

  Future<void> _send() async {
    final text = controller.text.trim();
    if (text.isEmpty) return;
    Object? result;
    try {
      result = await onSendTap?.call(text);
    } catch (_) {
      return; // keep the text
    }
    if (result == false) return;
    // Only clear if the user hasn't started typing something else meanwhile.
    if (controller.text.trim() == text) controller.clear();
  }

  /// Opens the commenter's profile (nothing for a deleted account).
  void _openAuthor(CommentAuthor author) {
    if (author.name == CommentAuthor.unknownName && author.avatar.isEmpty) {
      return;
    }
    UserProfileNavigation.open(
      userId: author.id,
      name: author.name,
      avatar: author.avatar,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomInset = keyboardInset.isFinite && keyboardInset > 0
        ? keyboardInset.clamp(0.0, MediaQuery.sizeOf(context).height * 0.5)
        : IosGlassBottomNavBar.overlayBottomInset(context);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.75,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          children: [
            /// Drag handle
            Container(
              width: 40,
              height: 5,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: colorScheme.outline,
                borderRadius: BorderRadius.circular(10),
              ),
            ),

            /// Title
            Text(
              "Comments",
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),

            const SizedBox(height: 12),

            /// Comment list
            Expanded(
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : comments.isEmpty && loadErrorMessage != null
                  ? Center(
                      child: SingleChildScrollView(
                        child: ErrorStateWidget(
                          message: loadErrorMessage!,
                          onRetry: onRetry,
                        ),
                      ),
                    )
                  : comments.isEmpty
                  ? Center(
                      child: Text(
                        "No comments yet",
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      controller: scrollController,
                      itemCount: comments.length + (paginationLoading ? 1 : 0),
                      itemBuilder: (_, index) {
                        ///  pagination loader at bottom
                        if (index == comments.length) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Center(
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          );
                        }

                        final comment = comments[index];

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GestureDetector(
                                onTap: () => _openAuthor(comment.author),
                                child: CustomCachedImage(
                                  width: 30,
                                  height: 30,
                                  isCircle: true,
                                  imageUrl: comment.author.avatar,
                                ),
                              ),

                              const SizedBox(width: 10),

                              Expanded(
                                child: _CommentPressable(
                                  comment: comment,
                                  canDelete:
                                      onDelete != null &&
                                      (canDelete?.call(comment) ?? false),
                                  onDelete: () => onDelete?.call(comment),
                                  canReport:
                                      onReport != null &&
                                      (canReport?.call(comment) ?? false),
                                  onReport: () => onReport?.call(comment),
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color:
                                          colorScheme.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        GestureDetector(
                                          onTap: () =>
                                              _openAuthor(comment.author),
                                          child: Text(
                                            comment.author.name,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: colorScheme.onSurface,
                                            ),
                                          ),
                                        ),

                                        const SizedBox(height: 4),

                                        Text(
                                          comment.content,
                                          style: TextStyle(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ),

                                        const SizedBox(height: 6),

                                        Text(
                                          formatRelativeTime(comment.createdAt),
                                          style: AppTextStyle.textXs(
                                            color: colorScheme.outline,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),

            const SizedBox(height: 8),

            /// Input area
            Row(
              children: [
                CustomCachedImage(
                  width: 30,
                  height: 30,
                  isCircle: true,
                  imageUrl: currentUserImage,
                ),

                const SizedBox(width: 10),

                Expanded(
                  child: CustomTextField(
                    controller: controller,
                    hintText: "Write a comment...",
                    borderColor: colorScheme.outline,
                    fontSize: 14,
                    textColor: colorScheme.onSurface,
                    hintTextColor: colorScheme.onSurfaceVariant,
                  ),
                ),

                const SizedBox(width: 4),

                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (context, value, _) {
                    final canSend = !isSending && value.text.trim().isNotEmpty;
                    return Semantics(
                      button: true,
                      enabled: canSend,
                      label: 'Send comment',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: canSend ? _send : null,
                        // 44pt tap area around the 36pt circle.
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: canSend || isSending
                                  ? colorScheme.primary
                                  : colorScheme.primary.withValues(alpha: 0.4),
                            ),
                            child: isSending
                                ? const Padding(
                                    padding: EdgeInsets.all(9),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.send_rounded,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Press and hold a comment (like most chat/social apps): a light haptic
/// tick, then an action sheet with Copy and — for its author or the
/// community owner — Delete, which still asks to confirm.
class _CommentPressable extends StatelessWidget {
  const _CommentPressable({
    required this.comment,
    required this.canDelete,
    required this.onDelete,
    required this.canReport,
    required this.onReport,
    required this.child,
  });

  final CommentModel comment;
  final bool canDelete;
  final VoidCallback onDelete;
  final bool canReport;
  final VoidCallback onReport;
  final Widget child;

  Future<void> _showActions(BuildContext context) async {
    HapticFeedback.mediumImpact();
    final colors = context.colorScheme;
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: colors.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy text'),
              onTap: () => Navigator.pop(sheet, 'copy'),
            ),
            if (canReport)
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: const Text('Report comment'),
                onTap: () => Navigator.pop(sheet, 'report'),
              ),
            if (canDelete)
              ListTile(
                leading: Icon(Icons.delete_outline, color: colors.error),
                title: Text(
                  'Delete comment',
                  style: TextStyle(color: colors.error),
                ),
                onTap: () => Navigator.pop(sheet, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: comment.content));
        SnackbarService.success('Comment copied');
      case 'report':
        onReport();
      case 'delete':
        await showDeleteDialog(
          context: context,
          title: 'Delete comment?',
          message: "This comment will be removed for everyone.",
          onDelete: onDelete,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      hint: canDelete
          ? 'Long press for options, including delete'
          : (canReport ? 'Long press for options, including report' : null),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => _showActions(context),
        child: child,
      ),
    );
  }
}
