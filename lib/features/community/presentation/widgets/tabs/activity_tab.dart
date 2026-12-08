import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/utils/dialog_helper.dart';
import 'package:loci/core/enums/announcement_type.dart';
import 'package:loci/core/enums/acitivty_ref_type.dart';
import 'package:loci/core/utils/time_parser.dart';
import 'package:loci/features/community/data/models/announcement_author_display.dart';
import 'package:loci/features/community/data/models/announcement_model.dart';
import 'package:loci/features/community/presentation/controllers/announcement_controller.dart';
import 'package:loci/features/event/presentation/controllers/rsvp_controller.dart';
import 'package:loci/features/community/presentation/widgets/activity_card.dart';
import 'package:loci/features/event/presentation/widgets/event_card.dart';
import 'package:loci/features/routes/presentation/widgets/route_card.dart';
import 'package:loci/features/raffles/presentation/widgets/raffle_card.dart';
import 'package:loci/routes/app_routes.dart';

class ActivityTab extends StatefulWidget {
  const ActivityTab({
    super.key,
    required this.onCommentTap,
    required this.onLikeTap,
    this.canDelete,
    this.onDelete,
    this.canReport,
    this.onReport,
    required this.onRsvp,
    this.onCancelRsvp,
  });

  final void Function(String postId) onCommentTap;
  final void Function(String postId) onLikeTap;
  final void Function(String eventId, RSVPController rsvpController) onRsvp;

  /// Tapping "Going" offers to cancel the RSVP.
  final Future<void> Function(String eventId)? onCancelRsvp;

  /// Whether the viewer may delete a post (author or community owner).
  final bool Function(AnnouncementModel post)? canDelete;
  final void Function(String postId)? onDelete;

  /// Shows "Report post" for posts the user may report (not their own).
  final bool Function(AnnouncementModel post)? canReport;
  final void Function(String postId)? onReport;

  @override
  State<ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<ActivityTab>
    with AutomaticKeepAliveClientMixin {
  static const _tabType = AnnouncementType.activity;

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
          final activity = announcements[index];
          final author = AnnouncementAuthorDisplay.from(
            activity,
            communityOwnerUserId: ctrl.communityOwnerUserId.value,
          );
          return CommunityActivityCard(
            profileImage: author.avatarUrl,
            displayName: author.displayName,
            isModerator: author.isModerator,
            description: activity.details,
            likes: (activity.likeCount ?? 0).toString(),
            comments: (activity.commentCount ?? 0).toString(),
            isLiked: activity.isLiked,
            activityContent: _buildActivityContent(activity),
            onLikeTap: () => widget.onLikeTap(activity.id),
            onDelete: (widget.canDelete?.call(activity) ?? false)
                ? () => widget.onDelete?.call(activity.id)
                : null,
            onReport: (widget.canReport?.call(activity) ?? false)
                ? () => widget.onReport?.call(activity.id)
                : null,
            onCommentTap: () => widget.onCommentTap(activity.id),
            dateTime: formatDateTime(activity.createdAt),
          );
        },
      );
    });
  }

  Widget? _buildActivityContent(AnnouncementModel activity) {
    switch (activity.activityRefType) {
      case ActivityRefType.event:
        final event = activity.event;
        if (event == null) return null;
        // RSVPController lives outside assigned dirs and is not yet Rx;
        // announcement Obx rebuilds button text after local RSVP status update.
        final rsvpController = Get.find<RSVPController>();
        return EventCard(
          imageUrl: event.coverImage,
          title: event.title,
          description: event.description,
          date: event.dateLabel,
          rawDate: event.date,
          location: event.location,
          attendance: "${event.goingCount}/${event.maxAttendees}",
          organizer: event.organizerName,
          onTapCard: () => Get.toNamed(
            AppRoutes.eventDetails,
            arguments: {'eventId': event.id, "eventTitle": event.title},
          ),
          onRSVP: () => widget.onRsvp(event.id, rsvpController),
          onCancelRsvp: widget.onCancelRsvp == null
              ? null
              : () => showDeleteDialog(
                  context: context,
                  title: 'Cancel RSVP',
                  message: "You won't be on the guest list for ${event.title}.",
                  confirmLabel: 'Cancel RSVP',
                  cancelLabel: 'Keep',
                  onDelete: () => widget.onCancelRsvp!(event.id),
                ),
          isLoading:
              rsvpController.isLoading &&
              rsvpController.loadingEventId == event.id,
          rsvpButtonText: event.myRsvpStatus.label,
        );

      case ActivityRefType.route:
        final route = activity.route;
        if (route == null) return null;
        return RouteCard(
          title: route.title,
          description: route.details,
          location: route.location,
          openingTime: route.openingTime,
          availabilityType: route.availabilityType,
          imageUrl: route.banner,
          onTap: () => Get.toNamed(
            AppRoutes.routeDetails,
            arguments: {
              "routeId": route.routeId,
              "routeName": route.title,
              "showAppBar": true,
            },
          ),
        );

      case ActivityRefType.raffle:
        final raffle = activity.raffle;
        if (raffle == null) return null;
        return RaffleCard(
          raffle: raffle,
          onTap: () async => Get.toNamed(
            AppRoutes.rafflesDetails,
            arguments: {"raffleId": raffle.id, "showAppBar": true},
          ),
        );

      default:
        return null;
    }
  }
}
