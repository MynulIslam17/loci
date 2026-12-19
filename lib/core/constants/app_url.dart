import 'package:loci/core/config/app_environment.dart';

abstract class AppUrl {
  /// Backend root, chosen at build time (see AppEnvironment): debug and
  /// profile builds use the local server, release builds use production.
  static const String baseUrl = AppEnvironment.apiBaseUrl;

  // Socket.IO
  static const String socketUrl = AppEnvironment.socketUrl;

  /// ========================auth===================================

  static const String signUp = "$baseUrl/auth/register";
  static const String login = "$baseUrl/auth/login";
  static const String googleLogin = "$baseUrl/auth/google";
  static const String appleLogin = "$baseUrl/auth/apple";
  static const String refreshToken = "$baseUrl/auth/refresh";
  static const String logout = "$baseUrl/auth/logout";
  static const String forgetPassword = "$baseUrl/auth/forgot-password";
  static const String verifySignupOtp = "$baseUrl/auth/verify-email";
  static const String verifyForgotOtp = "$baseUrl/auth/verify-reset-otp";
  static const String resendOtp = "$baseUrl/auth/resend-verification";
  static const String resetPassword = "$baseUrl/auth/reset-password";
  static const String pushToken = "$baseUrl/users/me/push-token"; // PATCH

  ///=============================================== event ===============================================

  static const String eventList = "$baseUrl/events";
  static String rsvpEvent(String eventId) => "$baseUrl/events/$eventId/rsvp";
  static String eventRsvpList(String eventId) =>
      "$baseUrl/events/$eventId/rsvp";
  static String eventRsvpExport(String eventId) =>
      "$baseUrl/events/$eventId/rsvp/export";
  static String eventCheckins(String eventId) =>
      "$baseUrl/events/$eventId/checkins";
  static String eventCheckinsExport(String eventId) =>
      "$baseUrl/events/$eventId/checkins/export";
  static String eventDetails(String id) => "$baseUrl/events/$id";
  static const String eventManualCheckIn = "$baseUrl/events/check-in";
  static const String createEvent = "$baseUrl/events";

  ///===========================  routes ===================================================
  static const String routeList = "$baseUrl/routes";
  static String routeDetails(String routeId) => "$baseUrl/routes/$routeId";
  static String routeCheckins(String routeId) =>
      "$baseUrl/routes/$routeId/checkins";
  static String routeCheckinsExport(String routeId) =>
      "$baseUrl/routes/$routeId/checkins/export";
  static String routeManualCheckIn = "$baseUrl/routes/check-in";
  static const String createRoute = "$baseUrl/routes";

  ///-------------raffle--------------------------------
  static const String raffles = "$baseUrl/raffles";
  static String rafflesDetails(String raffleId) => "$baseUrl/raffles/$raffleId";
  static String participateRaffle(String raffleId) =>
      "$baseUrl/raffles/$raffleId/participate";
  static String raffleParticipants(String raffleId) =>
      "$baseUrl/raffles/$raffleId/participants";
  static String raffleParticipantsExport(String raffleId) =>
      "$baseUrl/raffles/$raffleId/participants/export";
  static const String searchTask = "$baseUrl/raffles/search";

  ///-----check_in----------------
  static const String checkIn = "$baseUrl/checkins/scan";

  ///-----places (backend-proxied autocomplete + details)----------------
  static const String placesAutocomplete = "$baseUrl/places/autocomplete";
  static String placeDetails(String placeId) =>
      "$baseUrl/places/$placeId/details";

  ///-------business
  static const String myBusiness = "$baseUrl/businesses/me";
  static const String createBusiness = "$baseUrl/businesses";
  static const String claimBusiness = "$baseUrl/businesses/claim";
  static String businessProfile(String businessId) =>
      "$baseUrl/businesses/$businessId";
  static String updateBusinessProfile(String businessId) =>
      "$baseUrl/businesses/$businessId";
  static const String browseBusinesses = "$baseUrl/businesses";
  static const String addBusinessToSaveList =
      "$baseUrl/users/me/saved-businesses";
  static String removeSavedBusiness(String businessId) =>
      "$baseUrl/users/me/saved-businesses/$businessId";

  ///-------ads
  static const String submitAd = "$baseUrl/admin/ads/submit";
  static const String adsList = "$baseUrl/ads";
  static const String myAds = "$baseUrl/ads/my";

  ///--------------- profile

  static const String getMyProfile = "$baseUrl/auth/me";
  static const String updateMyProfile = "$baseUrl/users/me";

  /// Remote feature flags (public). Missing on older servers: the app then
  /// keeps its safe defaults.
  static const String appConfig = "$baseUrl/config";

  /// Another member's profile. Only the public fields are read from it.
  static String userProfile(String userId) => "$baseUrl/users/$userId";
  static const String changePassword = "$baseUrl/users/me/password"; // PATCH
  /// POST `{reason?, feedback?}`: emails a 6-digit code to confirm deletion.
  static const String requestAccountDeletion = "$baseUrl/users/me/delete";

  /// POST `{code}`: schedules deletion in 30 days and signs out everywhere.
  static const String confirmAccountDeletion =
      "$baseUrl/users/me/delete/confirm";

  /// GET (no sign-in needed): `privacy-policy`, `terms` or `about` text.
  static String legal(String type) => "$baseUrl/legal/$type";

  ///-----------my qr code
  static const String myQrCode = "$baseUrl/connections/my-qr";
  static const String connectViaQr = "$baseUrl/connections/scan";
  static String deleteConnection(String otherUserId) =>
      "$baseUrl/connections/$otherUserId";

  //--------------network------------------------
  static const String networkDashboard = "$baseUrl/users/me/dashboard";
  //--referrals
  static const String sendReferral = "$baseUrl/referrals";
  static const String sentReferral = "$baseUrl/referrals/sent";
  static const String receiveReferral = "$baseUrl/referrals/received";
  static String acceptReferral(String referralId) =>
      "$baseUrl/referrals/$referralId/respond";

  //--meeting
  static const String scheduleMeeting = "$baseUrl/meetings";
  static const String incomingMeetings = "$baseUrl/meetings/incoming";
  static const String sentMeetings = "$baseUrl/meetings/my";
  static String respondMeeting(String meetingId) =>
      "$baseUrl/meetings/$meetingId/respond";

  //----recent activity

  static const String recentActivity = "$baseUrl/users/me/recent-activity";

  //------subscription
  /// GET the signed-in account's subscription (no businessId).
  static const String mySubscriptionAccount = "$baseUrl/subscriptions/me";
  static const String mySubscription =
      "$baseUrl/subscriptions/my"; // GET current; requires ?businessId=
  static const String subscriptionAccountToken =
      "$baseUrl/subscriptions/account-token";
  static const String verifySubscription = "$baseUrl/subscriptions/verify";

  //------chat / messaging
  static const String conversations =
      "$baseUrl/conversations"; // GET my list, POST create
  static String conversationById(String id) =>
      "$baseUrl/conversations/$id"; // GET, DELETE
  static String conversationRead(String id) =>
      "$baseUrl/conversations/$id/read"; // POST
  static String conversationMessages(String conversationId) =>
      "$baseUrl/conversations/$conversationId/messages"; // GET, POST
  static String conversationMessagesRead(String conversationId) =>
      "$baseUrl/conversations/$conversationId/messages/read"; // POST
  static const String messagesDelivered =
      "$baseUrl/messages/delivered"; // POST — delivery receipt on app launch/push
  static String editMessage(String id) =>
      "$baseUrl/messages/$id"; // PATCH, DELETE (for everyone)
  static String deleteMessageForMe(String id) =>
      "$baseUrl/messages/$id/me"; // DELETE
  static String messageReactions(String id) =>
      "$baseUrl/messages/$id/reactions"; // POST, DELETE
  static const String blocks = "$baseUrl/blocks"; // GET my blocked users
  static String blockUser(String userId) =>
      "$baseUrl/blocks/$userId"; // POST block, DELETE unblock
  static const String reports =
      "$baseUrl/reports"; // POST {reportedUser?|reportedMessage?, reason, description?}

  //----reviews
  static String otherBusinessReviews(String businessId) =>
      "$baseUrl/reviews/business/$businessId";
  static String myBusinessReviews(String businessId) =>
      "$baseUrl/businesses/$businessId/reviews";
  static String addReviews(String businessId) => "$baseUrl/reviews/$businessId";

  //---community

  static const String community = "$baseUrl/communities/me";
  static String singleCommunity(String communityId) =>
      "$baseUrl/communities/$communityId";
  static String communityQr(String communityId) =>
      "$baseUrl/communities/$communityId/qr";
  static const String joinCommunity = "$baseUrl/communities/join";
  static const String announcementList = "$baseUrl/community-announcements";

  static String announcementsComments(String announcementId) =>
      "$baseUrl/community-announcements/$announcementId/comments";
  static String voteOnAnnouncementPoll(String announcementId) =>
      "$baseUrl/community-announcements/$announcementId/vote";
  static String announcementComment(String announcementId) =>
      "$baseUrl/community-announcements/$announcementId/comments";
  static String announcementLike(String announcementId) =>
      "$baseUrl/community-announcements/$announcementId/like";
  static String communityMember(String communityId) =>
      "$baseUrl/community-members/$communityId";
  static String removeCommunityMember(String communityId, String memberId) =>
      "$baseUrl/community-members/$communityId/$memberId";
  static String exportCommunityMembers(String communityId) =>
      "$baseUrl/community-members/$communityId/export";
  static String announcement(String announcementId) =>
      "$baseUrl/community-announcements/$announcementId";

  /// POST — report a community post (`{reason, description?}`).
  static String reportAnnouncement(String announcementId) =>
      "$baseUrl/community-announcements/$announcementId/report";

  /// POST — report a comment on a community post.
  static String reportAnnouncementComment(
    String announcementId,
    String commentId,
  ) =>
      "$baseUrl/community-announcements/$announcementId/comments/$commentId/report";

  static String announcementCommentItem(
    String announcementId,
    String commentId,
  ) => "$baseUrl/community-announcements/$announcementId/comments/$commentId";
  static String pollOption(String announcementId, String optionId) =>
      "$baseUrl/community-announcements/$announcementId/poll-options/$optionId";
  static String leaveCommunity(String communityId) =>
      "$baseUrl/communities/$communityId/members/me";
  static String communityPreview(String communityId) =>
      "$baseUrl/communities/$communityId/preview";
  static const String crateAnnouncement = "$baseUrl/community-announcements";
  // communityId, type, search, page, limit are supplied via queryParams.
  static const String searchActivity =
      "$baseUrl/community-announcements/all-activity";
  static String searchBusinesses(
    String search, {
    int page = 1,
    int limit = 10,
  }) => "$baseUrl/businesses?search=$search&page=$page&limit=$limit";
  static String addPollOption(String announcementId) =>
      "$baseUrl/community-announcements/$announcementId/poll-options";
  static String findGoogleBusiness = "$baseUrl/businesses/discover";
  // Loci businesses first, then Google places; `search` is required.
  static const String mentionSearch = "$baseUrl/businesses/mention-search";

  ///--------home

  static const String postQuestionHome = "$baseUrl/questions";
  static const String questionList = "$baseUrl/questions";
  static String addHomePollQuestionAdd(String questionId) =>
      "$baseUrl/questions/$questionId/poll-options";
  static String homeVoteOnPollOption(String questionId) =>
      "$baseUrl/questions/$questionId/vote";
  static String homeFeedPostLike(String questionId) =>
      "$baseUrl/questions/$questionId/upvote";
  static String questionDetails(String questionId) =>
      "$baseUrl/questions/$questionId";
  static String questionAnswers(String questionId) =>
      "$baseUrl/questions/$questionId/answer";
  // Paginated answers/comments list: GET /questions/{id}/answers?page=&limit=
  static String questionAnswersList(String questionId) =>
      "$baseUrl/questions/$questionId/answers";

  ///-----------------notification

  static const String notifications = "$baseUrl/notifications";
  static String notificationAction(String notificationId) =>
      "$baseUrl/notifications/$notificationId/action";
}
