import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/features/community/data/models/announcement_model.dart';
import 'package:loci/core/enums/announcement_type.dart';
import 'package:loci/core/utils/time_parser.dart';
import 'package:loci/features/community/data/models/announcement_author_display.dart';
import 'package:loci/features/community/presentation/controllers/announcement_controller.dart';
import 'package:loci/features/community/presentation/widgets/notice_card.dart';

class NoticesTab extends StatefulWidget {
  const NoticesTab({
    super.key,
    required this.onCommentTap,
    required this.onLikeTap,
    this.canDelete,
    this.onDelete,
    this.canReport,
    this.onReport,
  });

  final void Function(String postId) onCommentTap;
  final void Function(String postId) onLikeTap;

  /// Whether the viewer may delete a post (author or community owner).
  final bool Function(AnnouncementModel post)? canDelete;
  final void Function(String postId)? onDelete;

  /// Shows "Report post" for posts the user may report (not their own).
  final bool Function(AnnouncementModel post)? canReport;
  final void Function(String postId)? onReport;

  @override
  State<NoticesTab> createState() => _NoticesTabState();
}

class _NoticesTabState extends State<NoticesTab>
    with AutomaticKeepAliveClientMixin {
  static const _tabType = AnnouncementType.notice;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Obx(() {
      final ctrl = Get.find<AnnouncementController>();
      ctrl.revisionFor(_tabType).value;
      ctrl.announcementMap.length;
      ctrl.communityOwnerUserId.value;
      final announcements = ctrl.announcementsFor(_tabType);

      return ListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: announcements.length,
        itemBuilder: (context, index) {
          final notice = announcements[index];
          final author = AnnouncementAuthorDisplay.from(
            notice,
            communityOwnerUserId: ctrl.communityOwnerUserId.value,
          );
          return CommunityNoticeCard(
            profileImage: author.avatarUrl,
            displayName: author.displayName,
            isModerator: author.isModerator,
            dateTime: formatDateTime(notice.createdAt),
            noticeText: notice.details,
            likes: (notice.likeCount ?? 0).toString(),
            comments: (notice.commentCount ?? 0).toString(),
            isLiked: notice.isLiked,
            onCommentTap: () => widget.onCommentTap(notice.id),
            onLikeTap: () => widget.onLikeTap(notice.id),
            onDelete: (widget.canDelete?.call(notice) ?? false)
                ? () => widget.onDelete?.call(notice.id)
                : null,
            onReport: (widget.canReport?.call(notice) ?? false)
                ? () => widget.onReport?.call(notice.id)
                : null,
          );
        },
      );
    });
  }
}
