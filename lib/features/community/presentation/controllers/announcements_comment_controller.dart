import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/shared/models/pagination_model.dart';
import 'package:loci/features/community/data/models/comment_model.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/announcement_controller.dart';

class CommentController extends GetxController {
  CommentController(this._service);

  final CommunityService _service;
  final ScrollController scrollController = ScrollController();

  final isLoading = false.obs;
  final isPosting = false.obs;
  final isPaginationLoading = false.obs;

  /// Why the comment list couldn't load (shown with a Retry).
  final errorMessage = RxnString();

  /// Why the last comment couldn't be posted.
  final postErrorMessage = RxnString();

  final comments = <CommentModel>[].obs;
  final meta = Rxn<PaginationMeta>();

  /// Same size for every page: mixing sizes makes the server's page offsets
  /// skip comments (page 1 of 7, then page 2 of 10, starts at the 11th).
  static const int _pageSize = 10;

  int _currentPage = 1;
  String? _currentPostId;

  bool get hasMore => meta.value?.hasNextPage ?? false;

  @override
  void onInit() {
    super.onInit();

    scrollController.addListener(() {
      if (scrollController.position.pixels >=
              scrollController.position.maxScrollExtent - 100 &&
          !isPaginationLoading.value &&
          hasMore &&
          _currentPostId != null) {
        fetchMoreComments(postId: _currentPostId!);
      }
    });
  }

  @override
  void onClose() {
    scrollController.dispose();
    super.onClose();
  }

  Future<void> fetchComments({required String postId}) async {
    try {
      isLoading.value = true;
      errorMessage.value = null;
      _currentPostId = postId;
      _currentPage = 1;
      comments.clear();

      final result = await _service.getAnnouncementComments(
        postId: postId,
        page: _currentPage,
        limit: _pageSize,
      );
      // Another post's comments were opened meanwhile.
      if (postId != _currentPostId) return;
      comments.assignAll(result.comments);
      meta.value = result.meta;
    } catch (e) {
      if (postId != _currentPostId) return;
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (postId == _currentPostId) isLoading.value = false;
    }
  }

  Future<void> fetchMoreComments({required String postId}) async {
    if (!hasMore || isPaginationLoading.value) return;

    try {
      isPaginationLoading.value = true;
      _currentPage++;

      final result = await _service.getAnnouncementComments(
        postId: postId,
        page: _currentPage,
        limit: _pageSize,
      );
      if (postId != _currentPostId) return;
      // A comment posted meanwhile shifts the pages; skip ones already shown.
      final Set<String> shown = comments.map((c) => c.id).toSet();
      comments.addAll(result.comments.where((c) => shown.add(c.id)));
      meta.value = result.meta;
    } catch (e) {
      if (postId != _currentPostId) return;
      _currentPage--;
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
    } finally {
      isPaginationLoading.value = false;
    }
  }

  /// Returns whether the comment was posted; on failure [errorMessage]
  /// says why and the caller keeps the text.
  Future<bool> postComment({
    required String content,
    required String postId,
  }) async {
    try {
      isPosting.value = true;
      postErrorMessage.value = null;

      final posted = await _service.postAnnouncementComment(
        postId: postId,
        content: content,
      );
      final newComment = _withFallbacks(posted, content);
      if (Get.isRegistered<AnnouncementController>()) {
        Get.find<AnnouncementController>().incrementCommentCount(postId);
      }
      if (postId == _currentPostId) comments.insert(0, newComment);
      return true;
    } catch (e) {
      postErrorMessage.value = _readable(e);
      return false;
    } finally {
      isPosting.value = false;
    }
  }

  /// Comment author or community owner. A comment that was only added
  /// locally (no server id yet) can't be deleted.
  bool canDelete(CommentModel comment) {
    if (comment.id.isEmpty || comment.id.startsWith('local-')) return false;
    final me = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().userModel?.id
        : null;
    if (me == null || me.isEmpty) return false;
    if (comment.author.id == me) return true;
    return Get.isRegistered<AnnouncementController>() &&
        Get.find<AnnouncementController>().communityOwnerUserId.value == me;
  }

  /// Someone else's saved comment (not one still sending).
  bool canReport(CommentModel comment) {
    if (comment.id.isEmpty || comment.id.startsWith('local-')) return false;
    final me = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().userModel?.id
        : null;
    if (me == null || me.isEmpty) return false;
    return comment.author.id.isNotEmpty && comment.author.id != me;
  }

  /// Throws [CommunityApiException] (e.g. `ALREADY_REPORTED`) on failure.
  Future<void> reportComment({
    required String postId,
    required String commentId,
    required String reason,
    String? description,
  }) => _service.reportComment(
    postId,
    commentId,
    reason: reason,
    description: description,
  );

  /// Returns null on success, else the reason it failed.
  Future<String?> deleteComment({
    required String postId,
    required String commentId,
  }) async {
    try {
      await _service.deleteComment(postId, commentId);
    } catch (e) {
      return _readable(e);
    }
    if (postId == _currentPostId) {
      comments.removeWhere((c) => c.id == commentId);
    }
    if (Get.isRegistered<AnnouncementController>()) {
      Get.find<AnnouncementController>().decrementCommentCount(postId);
    }
    return null;
  }

  /// The server's echo of a new comment may lack the author; fill it from the
  /// signed-in user so the row never shows blank.
  CommentModel _withFallbacks(CommentModel? posted, String content) {
    final me = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().userModel
        : null;
    final author = posted?.author;
    final authorMissing =
        author == null ||
        author.id.isEmpty ||
        author.name == CommentAuthor.unknownName;
    return CommentModel(
      id: (posted?.id.isNotEmpty ?? false)
          ? posted!.id
          : 'local-${DateTime.now().microsecondsSinceEpoch}',
      content: (posted?.content.isNotEmpty ?? false)
          ? posted!.content
          : content,
      createdAt: (posted?.createdAt.isNotEmpty ?? false)
          ? posted!.createdAt
          : DateTime.now().toUtc().toIso8601String(),
      author: authorMissing && me != null
          ? CommentAuthor(
              id: me.id,
              name: me.name.trim().isNotEmpty
                  ? me.name.trim()
                  : CommentAuthor.unknownName,
              avatar: me.avatar ?? '',
            )
          : (author ?? CommentAuthor.fromJson(null)),
    );
  }

  static String _readable(Object e) =>
      e.toString().replaceFirst('Exception: ', '');
}
