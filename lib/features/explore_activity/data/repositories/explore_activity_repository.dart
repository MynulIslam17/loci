import 'dart:io';

import 'package:loci/core/constants/app_url.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/network/network_response.dart';

/// Explore Activity data layer: remote HTTP via [NetworkCaller].
class ExploreActivityRepository {
  final NetworkCaller _network;

  ExploreActivityRepository(this._network);

  Future<Map<String, dynamic>> getEvents({
    required int page,
    required int limit,
    required String businessId,
    String? search,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.eventList,
      queryParams: {
        'page': page,
        'limit': limit,
        'businessId': businessId,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load events');
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> getRoutes({
    required int page,
    required int limit,
    required String businessId,
    String? search,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.routeList,
      queryParams: {
        'page': page,
        'limit': limit,
        'businessId': businessId,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load routes');
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> getRaffles({
    required int page,
    required int limit,
    required String businessId,
    String? search,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.raffles,
      queryParams: {
        'page': page,
        'limit': limit,
        'businessId': businessId,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load raffles');
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> getEventDetails(
    String eventId, {
    String? businessId,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.eventDetails(eventId),
      queryParams: {
        if (businessId != null && businessId.isNotEmpty)
          'businessId': businessId,
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load event details');
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> getRouteDetails(
    String routeId, {
    String? businessId,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.routeDetails(routeId),
      queryParams: {
        if (businessId != null && businessId.isNotEmpty)
          'businessId': businessId,
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to fetch route details');
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> getRaffleDetails(String raffleId) async {
    final res = await _network.getRequest(url: AppUrl.rafflesDetails(raffleId));
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to fetch raffle details');
    }
    return res.body!;
  }

  Future<Map<String, dynamic>> searchTasks({
    required String query,
    required int page,
    required int limit,
    String? businessId,
  }) async {
    final queryParams = <String, dynamic>{
      'q': query,
      'page': page,
      'limit': limit,
      if (businessId != null && businessId.isNotEmpty) 'businessId': businessId,
    };
    final res = await _network.getRequest(
      url: AppUrl.searchTask,
      queryParams: queryParams,
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load tasks');
    }
    return res.body!;
  }

  Future<void> updateEvent({
    required String eventId,
    Map<String, String>? fields,
    Map<String, File>? files,
  }) async {
    final res = await _network.multipartRequest(
      url: AppUrl.eventDetails(eventId),
      method: 'PATCH',
      fields: fields,
      files: files,
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Update failed');
    }
  }

  Future<void> updateRoute({
    required String routeId,
    Map<String, String>? fields,
    Map<String, File>? files,
  }) async {
    final res = await _network.multipartRequest(
      url: AppUrl.routeDetails(routeId),
      method: 'PATCH',
      fields: fields,
      files: files,
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Update failed');
    }
  }

  Future<void> updateRaffle({
    required String raffleId,
    Map<String, String>? fields,
    Map<String, File>? files,
  }) async {
    final res = await _network.multipartRequest(
      url: AppUrl.rafflesDetails(raffleId),
      method: 'PATCH',
      fields: fields,
      files: files,
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Update failed');
    }
  }

  Future<Map<String, dynamic>> createActivity({
    required String url,
    required Map<String, String> body,
    Map<String, File>? files,
  }) async {
    final res = await _network.multipartRequest(
      url: url,
      method: 'POST',
      fields: body,
      files: files,
    );
    if (!res.isSuccess) {
      final isSubscriptionDenial =
          res.body?['code'] == 'SUBSCRIPTION_REQUIRED' ||
          res.body?['code'] == 'INSUFFICIENT_SPOTLIGHT_CREDITS';
      final message =
          (isSubscriptionDenial ? res.errorMessage : null) ??
          res.body?['errors']?['details']?[0] ??
          res.body?['message'] ??
          res.errorMessage ??
          'Failed to create activity';
      throw Exception(message.toString());
    }
    return res.body ?? const {};
  }

  Future<Map<String, dynamic>> getEventRsvpList({
    required String eventId,
    int page = 1,
    int limit = 20,
    String? search,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.eventRsvpList(eventId),
      queryParams: {
        'page': page,
        'limit': limit,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load RSVP list');
    }
    return res.body!;
  }

  Future<String> exportEventRsvpCsv({required String eventId}) async {
    return _network.getTextBody(url: AppUrl.eventRsvpExport(eventId));
  }

  Future<Map<String, dynamic>> getEventCheckins({
    required String eventId,
    int page = 1,
    int limit = 20,
    String? search,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.eventCheckins(eventId),
      queryParams: {
        'page': page,
        'limit': limit,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load check-ins');
    }
    return res.body!;
  }

  Future<String> exportEventCheckinsCsv({required String eventId}) async {
    return _network.getTextBody(url: AppUrl.eventCheckinsExport(eventId));
  }

  Future<Map<String, dynamic>> getRouteCheckins({
    required String routeId,
    int page = 1,
    int limit = 20,
    String? search,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.routeCheckins(routeId),
      queryParams: {
        'page': page,
        'limit': limit,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load check-ins');
    }
    return res.body!;
  }

  Future<String> exportRouteCheckinsCsv({required String routeId}) async {
    return _network.getTextBody(url: AppUrl.routeCheckinsExport(routeId));
  }

  Future<Map<String, dynamic>> getRaffleParticipants({
    required String raffleId,
    int page = 1,
    int limit = 20,
    String? search,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.raffleParticipants(raffleId),
      queryParams: {
        'page': page,
        'limit': limit,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load raffle participants');
    }
    return res.body!;
  }

  Future<String> exportRaffleParticipantsCsv({required String raffleId}) async {
    return _network.getTextBody(url: AppUrl.raffleParticipantsExport(raffleId));
  }

  String _activityUrl(String type, String id) => switch (type) {
    'route' => AppUrl.routeDetails(id),
    'raffle' => AppUrl.rafflesDetails(id),
    _ => AppUrl.eventDetails(id),
  };

  /// `draft` ↔ `published` (`PATCH /events|routes|raffles/:id`).
  Future<void> setActivityStatus({
    required String type,
    required String id,
    required String status,
  }) async {
    final res = await _network.patchRequest(
      url: _activityUrl(type, id),
      body: {'status': status},
    );
    if (!res.isSuccess) throw Exception(_errorOf(res, 'Could not update'));
  }

  /// Ends the activity (status `cancelled`); attendees keep their history.
  Future<void> archiveActivity({
    required String type,
    required String id,
  }) async {
    final res = await _network.patchRequest(
      url: '${_activityUrl(type, id)}/archive',
    );
    if (!res.isSuccess) throw Exception(_errorOf(res, 'Could not archive'));
  }

  Future<void> deleteActivity({
    required String type,
    required String id,
  }) async {
    final res = await _network.deleteRequest(url: _activityUrl(type, id));
    if (!res.isSuccess) throw Exception(_errorOf(res, 'Could not delete'));
  }

  /// First field error from `{errors: {field: [msg]}}`, else the message.
  static String _errorOf(NetworkResponse res, String fallback) {
    final errors = res.body?['errors'];
    if (errors is Map) {
      for (final v in errors.values) {
        final first = v is List && v.isNotEmpty ? v.first : v;
        if (first is String && first.trim().isNotEmpty) return first;
      }
    }
    return res.errorMessage ?? res.body?['message']?.toString() ?? fallback;
  }
}
