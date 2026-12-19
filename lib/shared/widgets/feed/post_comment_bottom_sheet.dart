import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/features/community/data/models/comment_model.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/community/presentation/controllers/announcements_comment_controller.dart';
import 'package:loci/features/community/presentation/utils/report_content_flow.dart';
import 'package:loci/features/home/presentation/controllers/home_comment_controller.dart';
import 'package:loci/shared/widgets/feed/post_comment_section.dart';

/// Shared modal comment UI for home and community.
abstract final class PostCommentBottomSheet {
  static Future<void> showForAnnouncement(
    BuildContext context, {
    required String postId,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => _AnnouncementCommentSheet(postId: postId),
    ).whenComplete(() => FocusManager.instance.primaryFocus?.unfocus());
  }

  static Future<void> showForHomeQuestion(
    BuildContext context, {
    required String questionId,
    required HomeCommentController commentController,
    required String currentUserImage,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => _HomeCommentSheet(
        questionId: questionId,
        commentController: commentController,
        currentUserImage: currentUserImage,
      ),
    ).whenComplete(() => FocusManager.instance.primaryFocus?.unfocus());
  }
}

class _AnnouncementCommentSheet extends StatefulWidget {
  const _AnnouncementCommentSheet({required this.postId});

  final String postId;

  @override
  State<_AnnouncementCommentSheet> createState() =>
      _AnnouncementCommentSheetState();
}

class _AnnouncementCommentSheetState extends State<_AnnouncementCommentSheet> {
  late final TextEditingController _input;

  CommentController get _comments => Get.find<CommentController>();

  @override
  void initState() {
    super.initState();
    _input = TextEditingController();
    // Loading resets observed state: start after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _comments.fetchComments(postId: widget.postId);
    });
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// False keeps the typed text in the field so the user can retry.
  Future<bool> _send(String text) async {
    final posted = await _comments.postComment(
      content: text,
      postId: widget.postId,
    );
    if (!posted) {
      SnackbarService.error(
        _comments.postErrorMessage.value ??
            "Couldn't post your comment. Please try again.",
      );
    }
    return posted;
  }

  Future<void> _delete(CommentModel comment) async {
    final error = await _comments.deleteComment(
      postId: widget.postId,
      commentId: comment.id,
    );
    if (error != null) SnackbarService.error(error);
  }

  Future<void> _report(CommentModel comment) => reportCommunityContent(
    context,
    what: 'comment',
    send: (choice) => _comments.reportComment(
      postId: widget.postId,
      commentId: comment.id,
      reason: choice.reason.value,
      description: choice.details,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final auth = Get.find<AuthController>();
    return Obx(
      () => PostCommentSection(
        comments: _comments.comments.toList(),
        controller: _input,
        scrollController: _comments.scrollController,
        paginationLoading: _comments.isPaginationLoading.value,
        currentUserImage: auth.userModel?.avatar ?? '',
        isLoading: _comments.isLoading.value,
        isSending: _comments.isPosting.value,
        loadErrorMessage: _comments.errorMessage.value,
        onRetry: () => _comments.fetchComments(postId: widget.postId),
        onSendTap: _send,
        canDelete: _comments.canDelete,
        onDelete: _delete,
        canReport: _comments.canReport,
        onReport: _report,
      ),
    );
  }
}

class _HomeCommentSheet extends StatefulWidget {
  const _HomeCommentSheet({
    required this.questionId,
    required this.commentController,
    required this.currentUserImage,
  });

  final String questionId;
  final HomeCommentController commentController;
  final String currentUserImage;

  @override
  State<_HomeCommentSheet> createState() => _HomeCommentSheetState();
}

class _HomeCommentSheetState extends State<_HomeCommentSheet> {
  late final TextEditingController _input;

  @override
  void initState() {
    super.initState();
    _input = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.commentController.fetchComments(questionId: widget.questionId);
      }
    });
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.commentController;
    return Obx(
      () => PostCommentSection(
        comments: ctrl.comments.toList(),
        controller: _input,
        scrollController: ctrl.scrollController,
        paginationLoading: ctrl.isPaginating.value,
        currentUserImage: widget.currentUserImage,
        isLoading: ctrl.isLoading.value,
        isSending: ctrl.isPosting.value,
        // Without these a failed load looked like "No comments yet".
        loadErrorMessage: ctrl.errorMessage.value,
        onRetry: () => ctrl.fetchComments(questionId: widget.questionId),
        onSendTap: (text) =>
            ctrl.postComment(content: text, questionId: widget.questionId),
      ),
    );
  }
}
