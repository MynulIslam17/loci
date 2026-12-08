import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'dart:async';
import 'package:loci/features/community/presentation/controllers/all_community_controller.dart';
import 'package:loci/features/community/presentation/pages/place_profile_screen.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/data/models/announcement_model.dart';
import 'package:loci/features/browse_business/data/models/browse_business_model.dart';
import 'package:loci/features/community/data/community_api_exception.dart';
import 'package:loci/core/enums/announcement_type.dart';
import 'package:loci/core/enums/community_role.dart';
import 'package:loci/core/enums/question_type.dart';
import 'package:loci/core/enums/rsvp_status.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/community/presentation/controllers/announcement_controller.dart';
import 'package:loci/features/community/presentation/controllers/announcement_like_controller.dart';
import 'package:loci/features/community/presentation/controllers/my_community_controller.dart';
import 'package:loci/features/community/presentation/controllers/poll_question_controller.dart';
import 'package:loci/features/community/presentation/controllers/post_poll_option_controller.dart';
import 'package:loci/features/community/presentation/controllers/vote_controller.dart';
import 'package:loci/features/community/presentation/utils/community_comment_sheet.dart';
import 'package:loci/features/community/presentation/utils/report_content_flow.dart';
import 'package:loci/features/event/presentation/controllers/rsvp_controller.dart';
import 'package:loci/shared/models/post_card_view_model.dart';
import 'package:loci/shared/widgets/feed/poll_bottom_sheet.dart';

/// Orchestrates [CommunityScreen] actions.
///
/// Flow: screen widgets → this controller → feature controllers
/// → [CommunityService] → [CommunityRepository] → API.
class CommunityScreenController extends GetxController {
  static const tabTypes = AnnouncementType.values;
  static const int tabCount = 4;

  CommunityRole? role;
  String? communityId;
  String? communityName;

  /// Last tab index we reacted to, so the [TabController] listener (which fires
  /// every animation frame — continuously during a swipe) only does work when
  /// the selected tab actually changes.
  int _lastHandledTabIndex = 0;

  AnnouncementController get _announcements => Get.find();
  MyCommunityController get _community => Get.find();
  AnnouncementLikeController get _likes => Get.find();
  PollQuestionController get _questions => Get.find();
  PostPollOptionController get _pollOptions => Get.find();
  VoteController get _votes => Get.find();
  AuthController get _auth => Get.find();
  CommunityService get _service => Get.find();

  String? get _me => _auth.userModel?.id;
  bool get _isOwner => role == CommunityRole.owner;

  String get title {
    final name = communityName?.trim();
    return name != null && name.isNotEmpty ? name : 'Community';
  }

  /// Sets who/what this screen shows. Plain fields only — safe during build.
  void configure({
    CommunityRole? role,
    String? communityId,
    String? communityName,
  }) {
    this.role = role;
    this.communityId = communityId;
    this.communityName = communityName;
  }

  void bind({CommunityRole? role, String? communityId, String? communityName}) {
    configure(
      role: role,
      communityId: communityId,
      communityName: communityName,
    );
    load();
  }

  /// Resets and loads the shared controllers for [communityId]. Changes
  /// observed state, so call it outside the build phase.
  void load() {
    final id = communityId;
    if (id == null || id.isEmpty) return;

    _community.prepareForLoad(id);
    _announcements.init(id);
    _loadAuthorContext(id);
  }

  /// Clears all searchable tabs (fields + API cache).
  void resetAllSearchFields(List<TextEditingController> fields) {
    assert(fields.length >= tabCount);
    for (var i = 0; i < tabCount; i++) {
      final type = tabTypes[i];
      if (type == AnnouncementType.question) continue;
      if (fields[i].text.isNotEmpty) {
        fields[i].clear();
      }
      _announcements.clearSearch(type);
    }
  }

  void handleTabChange(TabController tabs, List<TextEditingController> fields) {
    // Wait for a tap-driven animation to settle, and ignore the intermediate
    // frames of a swipe: only act once the selected tab has really changed.
    if (tabs.indexIsChanging) return;
    if (tabs.index == _lastHandledTabIndex) return;
    _lastHandledTabIndex = tabs.index;
    resetAllSearchFields(fields);
    _announcements.changeType(tabTypes[tabs.index]);
  }

  void onSearchChanged(TabController tabs, String value) {
    final type = tabTypes[tabs.index];
    if (type == AnnouncementType.question) return;
    _announcements.onSearchChanged(type, value);
  }

  void clearSearch(TabController tabs, TextEditingController searchField) {
    final type = tabTypes[tabs.index];
    if (type == AnnouncementType.question) return;
    searchField.clear();
    _announcements.clearSearch(type);
  }

  void openComments(BuildContext context, String announcementId) {
    CommunityCommentSheet.show(context, announcementId: announcementId);
  }

  void toggleLike(String postId) => _likes.toggleLike(postId);

  Future<bool> postQuestion(
    String question,
    String category,
    QuestionType type,
  ) async {
    final id = communityId;
    if (id == null || id.isEmpty) return false;

    if (role == CommunityRole.owner && _community.community.value == null) {
      await _community.fetchCommunity(id);
    }

    final success = await _questions.createPollQuestion(
      communityId: id,
      pollQuestion: question,
      pollCategory: category,
      qType: type.toJson,
      businessId: _ownerBusinessId,
    );

    if (success) {
      await _announcements.refreshAnnouncements(AnnouncementType.question);
    } else {
      SnackbarService.error(
        _questions.errorMessage.value ?? 'Something went wrong',
      );
    }
    // false keeps the composer text so the user can try again.
    return success;
  }

  /// Adds [business] as a poll option, linked by its Loci id or, for a
  /// Google place not on Loci, its place id.
  Future<void> submitMentionOption(
    String announcementId,
    BrowseBusinessModel business,
  ) async {
    final updated = await _pollOptions.addPollOption(
      announcementId: announcementId,
      question: business.name,
      imageUrl: business.logo.isNotEmpty ? business.logo : null,
      businessId: business.isRegistered && business.id.isNotEmpty
          ? business.id
          : null,
      placeId: business.isRegistered ? null : business.placeId,
    );

    if (updated != null) {
      // Merge into the post on screen; refetch only if that isn't possible.
      if (!_announcements.applyPollOptionUpdate(announcementId, updated)) {
        await _announcements.refreshAnnouncements(AnnouncementType.question);
      }
      return;
    }

    final message = _pollOptions.errorMessage.value ?? 'Failed to add option';
    final duplicate =
        _pollOptions.errorCode.value ==
            CommunityErrorCode.duplicatePollOption ||
        message.toLowerCase().contains('already');
    if (!duplicate) {
      SnackbarService.error(message);
    } else {
      SnackbarService.info('${business.name} is already in this poll.');
      await _announcements.refreshAnnouncements(AnnouncementType.question);
    }
  }

  /// Opens the same poll bottom sheet as home, using the latest announcement
  /// from the map (not a stale list snapshot).
  void openPollSheet(BuildContext context, String announcementId) {
    final announcement = _announcements.announcementMap[announcementId];
    if (announcement == null) return;

    PollBottomSheet.show(
      context,
      PostCardViewModel.from(
        announcement,
        communityOwnerUserId: _announcements.communityOwnerUserId.value,
      ),
      currentUserId: _auth.userModel?.id,
      onVote: (optionId) => submitVote(announcementId, optionId),
      onOpenBusiness: (option) => openOptionBusiness(context, option),
      canDeleteOption: (option) => canDeletePollOption(announcement, option),
      onDeleteOption: (option) => deletePollOption(announcementId, option.id),
    );
  }

  // ── Delete / leave / cancel ─────────────────────────────────────────────

  /// Author, or the community owner (moderation). The server re-checks.
  bool canDeletePost(AnnouncementModel post) {
    final me = _me;
    return _isOwner || (me != null && post.createdBy?.id == me);
  }

  /// Post author / owner: any option. The adder: only while nobody else has
  /// voted on it (otherwise 409 `OPTION_HAS_VOTES`).
  bool canDeletePollOption(AnnouncementModel post, PostPollOption option) {
    final me = _me;
    if (canDeletePost(post)) return true;
    if (me == null || option.addedBy != me) return false;
    return option.voters.every((v) => v.userId == me);
  }

  /// Anyone signed in may report someone else's post.
  bool canReportPost(AnnouncementModel post) {
    final me = _me;
    final author = post.createdBy?.id;
    return me != null && me.isNotEmpty && author != null && author != me;
  }

  Future<void> reportPost(String announcementId) async {
    final context = Get.context;
    if (context == null) return;
    await reportCommunityContent(
      context,
      what: 'post',
      send: (choice) => _service.reportAnnouncement(
        announcementId,
        reason: choice.reason.value,
        description: choice.details,
      ),
    );
  }

  Future<bool> deletePost(String announcementId) async {
    try {
      await _service.deleteAnnouncement(announcementId);
      _announcements.removeAnnouncement(announcementId);
      SnackbarService.success('Post deleted');
      return true;
    } catch (e) {
      SnackbarService.error(_reason(e, 'Could not delete the post'));
      return false;
    }
  }

  /// True once removed (the poll sheet then drops it and stays open).
  Future<bool> deletePollOption(String announcementId, String optionId) async {
    try {
      await _service.deletePollOption(announcementId, optionId);
      _announcements.removePollOption(announcementId, optionId);
      SnackbarService.success('Option removed');
      return true;
    } catch (e) {
      final code = CommunityApiException.codeOf(e);
      SnackbarService.error(
        code == CommunityErrorCode.optionHasVotes
            ? 'Others have voted for this option, so it can no longer be '
                  'removed.'
            : _reason(e, 'Could not remove the option'),
      );
      if (code == CommunityErrorCode.optionHasVotes) {
        await _announcements.refreshAnnouncements(AnnouncementType.question);
      }
      return false;
    }
  }

  /// Opens the business a poll option names: its Loci profile, or the
  /// Google place page with "Claim this business".
  void openOptionBusiness(BuildContext context, PostPollOption option) =>
      PollOptionNavigation.open(option);

  static String _reason(Object e, String fallback) {
    final text = e.toString().replaceFirst('Exception: ', '').trim();
    return text.isEmpty ? fallback : text;
  }

  Future<void> submitVote(String announcementId, String optionId) async {
    final success = await _votes.submitVote(
      announcementId: announcementId,
      optionId: optionId,
    );

    if (success) {
      final user = _auth.userModel;
      _announcements.updatePollVote(
        announcementId,
        optionId,
        userId: user?.id ?? '',
        userName: user?.name ?? '',
        userAvatar: user?.avatar ?? '',
      );
    } else {
      SnackbarService.error(_votes.errorMessage.value ?? 'Vote failed');
    }
  }

  /// Member leaves this community (the owner can't: 400
  /// `OWNER_CANNOT_LEAVE`). Returns true once left.
  Future<bool> leaveCommunity() async {
    final id = communityId;
    if (id == null || id.isEmpty) return false;
    try {
      await _service.leaveCommunity(id);
    } catch (e) {
      // Not a member any more (left elsewhere): same end state.
      if (CommunityApiException.codeOf(e) != CommunityErrorCode.notAMember) {
        SnackbarService.error(
          CommunityApiException.codeOf(e) == CommunityErrorCode.ownerCannotLeave
              ? "Owners can't leave their own community."
              : _reason(e, 'Could not leave the community'),
        );
        return false;
      }
    }
    if (Get.isRegistered<AllCommunityController>()) {
      unawaited(Get.find<AllCommunityController>().refreshCommunities());
    }
    SnackbarService.success(
      'You left ${title == 'Community' ? 'the community' : title}',
    );
    return true;
  }

  /// Undo "Going". The backend refuses for an event that already started.
  Future<void> cancelRsvp(String eventId) async {
    try {
      await _service.cancelRsvp(eventId);
      _announcements.updateEventRsvpStatus(eventId, RsvpStatus.notResponded);
      SnackbarService.success('RSVP cancelled');
    } catch (e) {
      SnackbarService.error(_reason(e, 'Could not cancel the RSVP'));
    }
  }

  Future<void> submitRsvp(String eventId, RSVPController rsvp) async {
    final success = await rsvp.sendRSVP(
      eventId: eventId,
      status: RsvpStatus.going.toJson,
    );

    if (success) {
      _announcements.updateEventRsvpStatus(eventId, RsvpStatus.going);
      SnackbarService.success(rsvp.successMessage ?? 'RSVP sent');
    } else {
      SnackbarService.error(rsvp.errorMessage ?? 'RSVP failed');
    }
  }

  String? get _ownerBusinessId {
    if (role != CommunityRole.owner) return null;
    final id = _community.community.value?.business.id;
    return id != null && id.isNotEmpty ? id : null;
  }

  Future<void> _loadAuthorContext(String communityId) async {
    await _community.fetchCommunity(communityId);
    var ownerId = _community.community.value?.ownerUserId;
    if ((ownerId == null || ownerId.isEmpty) && role == CommunityRole.owner) {
      ownerId = _auth.userModel?.id;
    }
    _announcements.setCommunityOwnerUserId(ownerId);
  }
}
