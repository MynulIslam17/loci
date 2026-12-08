import 'dart:io';

import 'package:loci/core/enums/acitivty_ref_type.dart';
import 'package:loci/features/browse_business/data/models/browse_business_model.dart';
import 'package:loci/features/browse_business/data/models/browse_business_response_model.dart';
import 'package:loci/features/community/data/models/community_preview.dart';
import 'package:loci/features/community/data/models/activity_model.dart';
import 'package:loci/features/community/data/models/activity_search_response.dart';
import 'package:loci/features/community/data/models/announcement_model.dart';
import 'package:loci/features/community/data/models/announcement_response.dart';
import 'package:loci/features/community/data/models/comment_model.dart';
import 'package:loci/features/community/data/models/community_member_response_model.dart';
import 'package:loci/features/community/data/models/community_response_model.dart';
import 'package:loci/features/community/data/models/single_community_response.dart';
import 'package:loci/features/community/data/repositories/community_repository.dart';
import 'package:loci/shared/models/pagination_model.dart';

/// Domain orchestration for community. Controllers call this — never NetworkCaller.
class CommunityService {
  final CommunityRepository _repository;

  CommunityService(this._repository);

  Future<CommunityResponseModel> getCommunities({
    required int page,
    required int limit,
    String? search,
  }) async {
    final body = await _repository.getCommunities(
      page: page,
      limit: limit,
      search: search,
    );
    return CommunityResponseModel.fromJson(body);
  }

  Future<String> joinCommunity({required String qrCode}) async {
    final body = await _repository.joinCommunity(qrCode: qrCode);
    return body['message']?.toString() ?? 'Successfully joined community';
  }

  /// Fetches the freshly-signed QR token for a community (used to display a
  /// scannable "join" QR). Throws if the server returns no token.
  Future<String> getCommunityQr(String communityId) async {
    final body = await _repository.getCommunityQr(communityId);
    final data = body['data'];
    final qr = (data is Map<String, dynamic>)
        ? data['qrCode']?.toString()
        : null;
    if (qr == null || qr.isEmpty) {
      throw Exception('Community QR not available');
    }
    return qr;
  }

  Future<CommunityModel> getSingleCommunity(String communityId) async {
    final body = await _repository.getSingleCommunity(communityId);
    return SingleCommunityResponse.fromJson(body).data;
  }

  Future<AnnouncementResponse> getAnnouncements({
    required String communityId,
    required String type,
    required int page,
    required int limit,
    String? search,
  }) async {
    final body = await _repository.getAnnouncements(
      communityId: communityId,
      type: type,
      page: page,
      limit: limit,
      search: search,
    );
    return AnnouncementResponse.fromJson(body);
  }

  Future<void> toggleAnnouncementLike(String announcementId) {
    return _repository.toggleAnnouncementLike(announcementId);
  }

  Future<void> createAnnouncement({
    required Map<String, String> fields,
    File? image,
  }) async {
    await _repository.createAnnouncement(fields: fields, image: image);
  }

  Future<ActivitySearchResponse> searchActivities({
    required String communityId,
    required String type,
    String? search,
    required int page,
    required int limit,
  }) async {
    final body = await _repository.searchActivities(
      communityId: communityId,
      type: type,
      search: search,
      page: page,
      limit: limit,
    );
    return ActivitySearchResponse.fromJson(body);
  }

  Future<void> createPollQuestion({
    required String communityId,
    required String pollQuestion,
    required String pollCategory,
    required String qType,
    String? businessId,
  }) {
    return _repository.createPollQuestion(
      communityId: communityId,
      pollQuestion: pollQuestion,
      pollCategory: pollCategory,
      qType: qType,
      businessId: businessId,
    );
  }

  /// Adds an option to a poll. Returns only option data (never a whole post),
  /// so the caller can merge it into the post it already shows without losing
  /// the author, text, like state or the other options.
  /// Activities this business can share in its community.
  Future<ActivitySearchResponse> getBusinessActivities({
    required String businessId,
    required ActivityRefType type,
    String? search,
    required int page,
    required int limit,
  }) async {
    final body = await _repository.getBusinessActivities(
      businessId: businessId,
      type: type,
      search: search,
      page: page,
      limit: limit,
    );
    final raw = body['data'];
    final meta = body['meta'];
    return ActivitySearchResponse(
      success: body['success'] == true,
      message: body['message']?.toString() ?? '',
      data: [
        if (raw is List)
          for (final item in raw)
            if (item is Map<String, dynamic> && _belongsTo(item, businessId))
              ActivityModel.fromOwnActivity(item, type),
      ],
      meta: PaginationMeta.fromJson(
        meta is Map<String, dynamic> ? meta : const {},
      ),
    );
  }

  /// The server filters by `businessId`; this guard also drops any item that
  /// names a different owner. All three types now return `business`; the
  /// older `organizerBusiness` (events/routes) and `sponsor` (raffles) are
  /// still read as fallbacks. Items without an owner field are kept.
  static bool _belongsTo(Map<String, dynamic> item, String businessId) {
    for (final key in const [
      'business',
      'organizerBusiness',
      'sponsor',
      'businessId',
    ]) {
      final owner = item[key];
      final id = owner is Map ? owner['_id'] ?? owner['id'] : owner;
      if (id is String && id.isNotEmpty) return id == businessId;
    }
    return true;
  }

  Future<PollOptionUpdate?> addPollOption({
    required String announcementId,
    required String text,
    String? imageUrl,
    String? businessId,
    String? placeId,
  }) async {
    final body = await _repository.addPollOption(
      announcementId: announcementId,
      text: text,
      imageUrl: imageUrl,
      businessId: businessId,
      placeId: placeId,
    );
    return PollOptionUpdate.fromResponseData(body['data']);
  }

  Future<CommunityMemberResponseModel> getCommunityMembers({
    required String communityId,
    required int page,
    required int limit,
    String? searchTerm,
  }) async {
    final body = await _repository.getCommunityMembers(
      communityId: communityId,
      page: page,
      limit: limit,
      searchTerm: searchTerm,
    );
    return CommunityMemberResponseModel.fromJson(body);
  }

  /// Returns the backend's success message (e.g. "Community invitation sent").
  Future<String> addCommunityMember({
    required String communityId,
    required String email,
    String? note,
  }) async {
    final body = await _repository.addCommunityMember(
      communityId: communityId,
      email: email,
      note: note,
    );
    final data = body['data'];
    // No Loci account yet: the backend emailed an invitation instead.
    if (data is Map && data['delivery'] == 'email') {
      return "Invitation emailed — they'll see it after signing up with "
          'this email.';
    }
    return body['message'] as String? ?? 'Invitation sent';
  }

  Future<String> exportCommunityMembers({required String communityId}) async {
    return _repository.exportCommunityMembers(communityId: communityId);
  }

  Future<void> removeMember({
    required String communityId,
    required String memberId,
  }) {
    return _repository.removeMember(
      communityId: communityId,
      memberId: memberId,
    );
  }

  Future<String> submitVote({
    required String announcementId,
    required String optionId,
  }) async {
    final body = await _repository.submitVote(
      announcementId: announcementId,
      optionId: optionId,
    );
    return body['message']?.toString() ?? 'Vote submitted successfully';
  }

  /// Poll mention search: Loci businesses first, then Google places.
  Future<List<BrowseBusinessModel>> mentionSearch(
    String query, {
    int limit = 20,
    double? lat,
    double? lng,
  }) async {
    final body = await _repository.mentionSearch(
      query,
      limit: limit,
      lat: lat,
      lng: lng,
    );
    final data = body['data'];
    final list = data is List
        ? data
        : (data is Map ? (data['results'] ?? data['data']) : null);
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map<String, dynamic>)
          BrowseBusinessModel.fromMentionSearch(item),
    ].where((b) => b.name.isNotEmpty && !looksLikeAddress(b)).toList();
  }

  static final _plusCode = RegExp(
    r'^[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{0,3}\b',
    caseSensitive: false,
  );

  /// Google sometimes returns a road, block or bare address instead of a
  /// business (e.g. name "C, Block, 7 N - S Rd", address "C, Block, 7 N - S
  /// Rd, Dhaka"). Only Google results are checked; Loci businesses always
  /// stay. The real fix is backend-side type filtering.
  static bool looksLikeAddress(BrowseBusinessModel b) {
    if (b.isRegistered) return false;
    String norm(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final name = norm(b.name);
    if (name.isEmpty || !RegExp(r'[a-z]').hasMatch(name)) return true;
    if (_plusCode.hasMatch(b.name.trim())) return true;
    final address = norm(b.location);
    // The "name" is just the start of its own address.
    return address.isNotEmpty && name.length >= 4 && address.startsWith(name);
  }

  Future<BrowseBusinessResponseModel> searchBusinesses(
    String query, {
    int page = 1,
    int limit = 10,
  }) async {
    final body = await _repository.searchBusinesses(
      query,
      page: page,
      limit: limit,
    );
    return BrowseBusinessResponseModel.fromJson(body);
  }

  Future<void> deleteAnnouncement(String announcementId) =>
      _repository.deleteAnnouncement(announcementId);

  Future<void> deleteComment(String announcementId, String commentId) =>
      _repository.deleteComment(announcementId, commentId);

  Future<void> reportAnnouncement(
    String announcementId, {
    required String reason,
    String? description,
  }) => _repository.reportAnnouncement(
    announcementId,
    reason: reason,
    description: description,
  );

  Future<void> reportComment(
    String announcementId,
    String commentId, {
    required String reason,
    String? description,
  }) => _repository.reportComment(
    announcementId,
    commentId,
    reason: reason,
    description: description,
  );

  Future<void> deletePollOption(String announcementId, String optionId) =>
      _repository.deletePollOption(announcementId, optionId);

  Future<void> leaveCommunity(String communityId) =>
      _repository.leaveCommunity(communityId);

  Future<void> cancelRsvp(String eventId) => _repository.cancelRsvp(eventId);

  Future<CommunityPreview> getCommunityPreview(String communityId) async {
    final body = await _repository.getCommunityPreview(communityId);
    final data = body['data'];
    return CommunityPreview.fromJson(
      data is Map<String, dynamic> ? data : const {},
    );
  }

  Future<CommentResponse> getAnnouncementComments({
    required String postId,
    required int page,
    required int limit,
  }) async {
    final body = await _repository.getAnnouncementComments(
      postId: postId,
      page: page,
      limit: limit,
    );
    return CommentResponse.fromJson(body);
  }

  /// Posts a comment. The request throwing is the only failure; a saved
  /// comment whose response body can't be read returns null, so the caller
  /// still treats it as posted instead of inviting a duplicate.
  Future<CommentModel?> postAnnouncementComment({
    required String postId,
    required String content,
  }) async {
    final body = await _repository.postAnnouncementComment(
      postId: postId,
      content: content,
    );
    return CommentModel.tryParse(body['data']);
  }
}

/// What `POST /community-announcements/:id/poll-options` told us.
///
/// The endpoint has been seen to answer either with the updated announcement
/// (all options) or with just the new option.
class PollOptionUpdate {
  const PollOptionUpdate._({this.allOptions, this.addedOption});

  /// Every option of the poll, when the response carried the whole post.
  final List<PollOption>? allOptions;

  /// The single option that was created, when that is all the response had.
  final PollOption? addedOption;

  static PollOptionUpdate? fromResponseData(Object? data) {
    if (data is! Map<String, dynamic>) return null;

    // Shape 1: the updated announcement.
    if (data['pollOptions'] is List || data['options'] is List) {
      final options = AnnouncementModel.fromJson(data).pollOptions ?? const [];
      if (options.isEmpty) return null;
      return PollOptionUpdate._(allOptions: options);
    }

    // Shape 2: the single new option.
    if (data['text'] != null ||
        data['question'] != null ||
        data['optionId'] != null ||
        data['_id'] != null) {
      return PollOptionUpdate._(addedOption: PollOption.fromJson(data));
    }
    return null;
  }
}
