import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:loci/core/constants/app_url.dart';
import 'package:loci/core/enums/acitivty_ref_type.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/features/community/data/community_api_exception.dart';

/// Community data layer: remote HTTP via [NetworkCaller].
class CommunityRepository {
  final NetworkCaller _network;

  CommunityRepository(this._network);

  /// [search] filters both the joined and the available list by name.
  Future<Map<String, dynamic>> getCommunities({
    required int page,
    required int limit,
    String? search,
  }) async {
    final String query = search?.trim() ?? '';
    final res = await _network.getRequest(
      url: AppUrl.community,
      queryParams: {
        'page': page,
        'limit': limit,
        if (query.isNotEmpty) 'search': query,
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load communities');
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> joinCommunity({required String qrCode}) async {
    final res = await _network.postRequest(
      url: AppUrl.joinCommunity,
      body: {'qrCode': qrCode},
    );
    if (!res.isSuccess) {
      throw CommunityApiException.from(res, 'Failed to join community');
    }
    return res.body ?? <String, dynamic>{};
  }

  Future<Map<String, dynamic>> getCommunityQr(String communityId) async {
    final res = await _network.getRequest(url: AppUrl.communityQr(communityId));
    if (!res.isSuccess || res.body == null) {
      throw Exception(
        res.body?['message'] ??
            res.errorMessage ??
            'Failed to load community QR',
      );
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> getSingleCommunity(String communityId) async {
    final res = await _network.getRequest(
      url: AppUrl.singleCommunity(communityId),
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(
        res.body?['message'] ?? res.errorMessage ?? 'Failed to load community',
      );
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> getAnnouncements({
    required String communityId,
    required String type,
    required int page,
    required int limit,
    String? search,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.announcementList,
      queryParams: {
        'communityId': communityId,
        'type': type,
        'page': page,
        'limit': limit,
        if (search != null && search.isNotEmpty) 'search': search,
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(
        res.body?['message'] ??
            res.errorMessage ??
            'Failed to load announcements',
      );
    }
    return res.body!;
  }

  Future<void> toggleAnnouncementLike(String announcementId) async {
    final res = await _network.postRequest(
      url: AppUrl.announcementLike(announcementId),
      body: {},
    );
    if (!res.isSuccess) {
      throw Exception(
        res.body?['message'] ?? res.errorMessage ?? 'Something went wrong',
      );
    }
  }

  Future<Map<String, dynamic>> createAnnouncement({
    required Map<String, String> fields,
    File? image,
  }) async {
    if (image != null) {
      final res = await _network.multipartRequest(
        url: AppUrl.crateAnnouncement,
        method: 'POST',
        fields: fields,
        files: {'image': image},
      );
      if (!res.isSuccess) {
        throw Exception(res.errorMessage ?? 'Failed to create announcement');
      }
      return res.body ?? <String, dynamic>{};
    }

    final res = await _network.postRequest(
      url: AppUrl.crateAnnouncement,
      body: fields,
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to create announcement');
    }
    return res.body ?? <String, dynamic>{};
  }

  Future<Map<String, dynamic>> searchActivities({
    required String communityId,
    required String type,
    String? search,
    required int page,
    required int limit,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.searchActivity,
      queryParams: {
        'communityId': communityId,
        'type': type,
        if (search != null && search.isNotEmpty) 'search': search,
        'page': page,
        'limit': limit,
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(
        res.body?['message'] ?? res.errorMessage ?? 'Failed to load activities',
      );
    }
    return res.body!;
  }

  /// The business's own events / routes / raffles — the same list endpoints
  /// Explore Activities uses (`GET /events|/routes|/raffles?businessId=`).
  Future<Map<String, dynamic>> getBusinessActivities({
    required String businessId,
    required ActivityRefType type,
    String? search,
    required int page,
    required int limit,
  }) async {
    final url = switch (type) {
      ActivityRefType.event => AppUrl.eventList,
      ActivityRefType.route => AppUrl.routeList,
      ActivityRefType.raffle => AppUrl.raffles,
      ActivityRefType.unknown => throw Exception('Unknown activity type'),
    };
    final res = await _network.getRequest(
      url: url,
      queryParams: {
        'page': page,
        'limit': limit,
        'businessId': businessId,
        // Drafts can't be shared (400 ACTIVITY_NOT_SHAREABLE), so hide them.
        'status': 'published',
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(
        res.body?['message'] ?? res.errorMessage ?? 'Failed to load activities',
      );
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> createPollQuestion({
    required String communityId,
    required String pollQuestion,
    required String pollCategory,
    required String qType,
    String? businessId,
  }) async {
    final body = <String, dynamic>{
      'type': 'question',
      'communityId': communityId,
      'pollQuestion': pollQuestion,
      'pollCategory': pollCategory,
      'qtype': qType,
      if (businessId != null && businessId.isNotEmpty) 'businessId': businessId,
    };
    final res = await _network.postRequest(
      url: AppUrl.crateAnnouncement,
      body: body,
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to create poll question');
    }
    return res.body ?? <String, dynamic>{};
  }

  Future<Map<String, dynamic>> addPollOption({
    required String announcementId,
    required String text,
    String? imageUrl,
    String? businessId,
    String? placeId,
  }) async {
    final res = await _network.postRequest(
      url: AppUrl.addPollOption(announcementId),
      body: {
        'text': text,
        if (imageUrl != null && imageUrl.isNotEmpty) 'image': imageUrl,
        // One or the other; both is a 422.
        if (businessId != null && businessId.isNotEmpty)
          'businessId': businessId
        else if (placeId != null && placeId.isNotEmpty)
          'placeId': placeId,
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw CommunityApiException.from(res, 'Failed to add poll option');
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> getCommunityMembers({
    required String communityId,
    required int page,
    required int limit,
    String? searchTerm,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.communityMember(communityId),
      queryParams: {
        'page': page,
        'limit': limit,
        if (searchTerm != null && searchTerm.isNotEmpty)
          'searchTerm': searchTerm,
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(
        res.body?['message'] ?? res.errorMessage ?? 'Failed to load members',
      );
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> addCommunityMember({
    required String communityId,
    required String email,
    String? note,
  }) async {
    final res = await _network.postRequest(
      url: AppUrl.communityMember(communityId),
      body: {
        'email': email.trim(),
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    if (!res.isSuccess) {
      final code = res.body?['code'];
      // Plan rejections are answered by the paywall sheet; its standard
      // message keeps the follow-up snackbar from showing as well.
      final bool planRejection =
          code == 'SUBSCRIPTION_REQUIRED' ||
          code == 'INSUFFICIENT_SPOTLIGHT_CREDITS';
      if (planRejection) {
        throw CommunityApiException(
          res.errorMessage ?? 'Failed to add member',
          code: code is String ? code : null,
          statusCode: res.statusCode,
        );
      }
      throw CommunityApiException.from(res, 'Failed to add member');
    }
    return res.body ?? {};
  }

  Future<String> exportCommunityMembers({required String communityId}) async {
    return _network.getTextBody(
      url: AppUrl.exportCommunityMembers(communityId),
    );
  }

  Future<void> removeMember({
    required String communityId,
    required String memberId,
  }) async {
    final res = await _network.deleteRequest(
      url: AppUrl.removeCommunityMember(communityId, memberId),
    );
    if (!res.isSuccess) {
      throw Exception(
        res.body?['message'] ?? res.errorMessage ?? 'Failed to remove member',
      );
    }
  }

  Future<void> _delete(String url, String fallback) async {
    final res = await _network.deleteRequest(url: url);
    if (!res.isSuccess) throw CommunityApiException.from(res, fallback);
  }

  Future<void> _report(
    String url,
    String reason,
    String? description,
    String fallback,
  ) async {
    final res = await _network.postRequest(
      url: url,
      body: {
        'reason': reason,
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
      },
    );
    if (!res.isSuccess) throw CommunityApiException.from(res, fallback);
  }

  /// 409 `ALREADY_REPORTED` the second time; 400 `CANNOT_REPORT_OWN` for
  /// your own post.
  Future<void> reportAnnouncement(
    String announcementId, {
    required String reason,
    String? description,
  }) => _report(
    AppUrl.reportAnnouncement(announcementId),
    reason,
    description,
    'Could not send the report',
  );

  Future<void> reportComment(
    String announcementId,
    String commentId, {
    required String reason,
    String? description,
  }) => _report(
    AppUrl.reportAnnouncementComment(announcementId, commentId),
    reason,
    description,
    'Could not send the report',
  );

  /// Author, community owner or admin.
  Future<void> deleteAnnouncement(String announcementId) =>
      _delete(AppUrl.announcement(announcementId), 'Could not delete the post');

  Future<void> deleteComment(String announcementId, String commentId) =>
      _delete(
        AppUrl.announcementCommentItem(announcementId, commentId),
        'Could not delete the comment',
      );

  /// 409 `OPTION_HAS_VOTES` when the adder deletes an option others voted on.
  Future<void> deletePollOption(String announcementId, String optionId) =>
      _delete(
        AppUrl.pollOption(announcementId, optionId),
        'Could not delete the option',
      );

  /// 400 `OWNER_CANNOT_LEAVE`, 404 `NOT_A_MEMBER`.
  Future<void> leaveCommunity(String communityId) => _delete(
    AppUrl.leaveCommunity(communityId),
    'Could not leave the community',
  );

  /// Back to `not_responded`; 400 for a past event.
  Future<void> cancelRsvp(String eventId) =>
      _delete(AppUrl.rsvpEvent(eventId), 'Could not cancel the RSVP');

  Future<Map<String, dynamic>> getCommunityPreview(String communityId) async {
    final res = await _network.getRequest(
      url: AppUrl.communityPreview(communityId),
    );
    if (!res.isSuccess || res.body == null) {
      throw CommunityApiException.from(res, 'Could not load the community');
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> submitVote({
    required String announcementId,
    required String optionId,
  }) async {
    final res = await _network.postRequest(
      url: AppUrl.voteOnAnnouncementPoll(announcementId),
      body: {
        'optionIds': [optionId],
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(
        res.body?['message'] ?? res.errorMessage ?? 'Failed to submit vote',
      );
    }
    return res.body!;
  }

  /// Loci businesses and Google places for a poll mention.
  ///
  /// Searches everywhere (businesses only, one row per business), best name
  /// match first. [lat]/[lng] only rank nearby places higher: a place the
  /// user visited in another city is still found by name.
  Future<Map<String, dynamic>> mentionSearch(
    String query, {
    int limit = 20,
    double? lat,
    double? lng,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.mentionSearch,
      queryParams: mentionSearchParams(query, limit: limit, lat: lat, lng: lng),
    );
    if (!res.isSuccess || res.body is! Map<String, dynamic>) {
      throw CommunityApiException.from(
        res,
        'Could not search businesses. Please try again.',
      );
    }
    return res.body as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> searchBusinesses(
    String query, {
    int page = 1,
    int limit = 10,
  }) async {
    final queryParams = <String, dynamic>{
      'page': page,
      'limit': limit,
      if (query.trim().isNotEmpty) 'search': query.trim(),
    };
    final res = await _network.getRequest(
      url: AppUrl.browseBusinesses,
      queryParams: queryParams,
    );
    if (!res.isSuccess || res.body is! Map<String, dynamic>) {
      throw Exception(
        res.errorMessage ?? 'Could not search businesses. Please try again.',
      );
    }
    return res.body as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getAnnouncementComments({
    required String postId,
    required int page,
    required int limit,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.announcementsComments(postId),
      queryParams: {'page': page, 'limit': limit},
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(
        res.body?['message'] ?? res.errorMessage ?? 'Failed to load comments',
      );
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> postAnnouncementComment({
    required String postId,
    required String content,
  }) async {
    final res = await _network.postRequest(
      url: AppUrl.announcementsComments(postId),
      body: {'content': content},
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(
        res.body?['message'] ?? res.errorMessage ?? 'Failed to post comment',
      );
    }
    return res.body!;
  }
}

/// Query for `GET /businesses/mention-search`: coordinates go as separate
/// `lat`/`lng` numbers (both or neither).
@visibleForTesting
Map<String, dynamic> mentionSearchParams(
  String query, {
  int limit = 20,
  double? lat,
  double? lng,
}) => {
  'search': query.trim(),
  'limit': limit,
  if (lat != null && lng != null && lat.isFinite && lng.isFinite) ...{
    'lat': lat.toStringAsFixed(5),
    'lng': lng.toStringAsFixed(5),
  },
};
