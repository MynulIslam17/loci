import 'dart:io';

import 'package:loci/features/event/data/models/event_detail_model.dart';
import 'package:loci/features/event/data/models/event_list_model.dart';
import 'package:loci/features/raffles/data/models/raffle_detail_model.dart';
import 'package:loci/features/raffles/data/models/raffle_list_model.dart';
import 'package:loci/features/routes/data/models/route_detail_model.dart';
import 'package:loci/features/routes/data/models/route_list_model.dart';
import 'package:loci/features/explore_activity/data/models/activity_attendee_model.dart';
import 'package:loci/features/explore_activity/data/models/attendee_page.dart';
import 'package:loci/features/explore_activity/data/models/update_event_request_model.dart';
import 'package:loci/features/explore_activity/data/models/update_raffle_request_model.dart';
import 'package:loci/features/explore_activity/data/models/update_route_request_model.dart';
import 'package:loci/features/explore_activity/data/models/activity_task_search_model.dart';
import 'package:loci/features/explore_activity/data/repositories/explore_activity_repository.dart';

/// Domain orchestration for explore activity. Controllers call this — never NetworkCaller.
class ExploreActivityService {
  final ExploreActivityRepository _repository;

  ExploreActivityService(this._repository);

  Future<EventListResponseModel> getEvents({
    required int page,
    required int limit,
    required String businessId,
    String? search,
  }) async {
    final body = await _repository.getEvents(
      page: page,
      limit: limit,
      businessId: businessId,
      search: search,
    );
    return EventListResponseModel.fromJson(body);
  }

  Future<RouteResponseModel> getRoutes({
    required int page,
    required int limit,
    required String businessId,
    String? search,
  }) async {
    final body = await _repository.getRoutes(
      page: page,
      limit: limit,
      businessId: businessId,
      search: search,
    );
    return RouteResponseModel.fromJson(body);
  }

  Future<RaffleListResponseModel> getRaffles({
    required int page,
    required int limit,
    required String businessId,
    String? search,
  }) async {
    final body = await _repository.getRaffles(
      page: page,
      limit: limit,
      businessId: businessId,
      search: search,
    );
    return RaffleListResponseModel.fromJson(body);
  }

  Future<EventDetailsModel> getEventDetails(
    String eventId, {
    String? businessId,
  }) async {
    final body = await _repository.getEventDetails(
      eventId,
      businessId: businessId,
    );
    final data = body['data'];
    if (data is! Map<String, dynamic>) {
      throw Exception('Failed to load event details');
    }
    return EventDetailsModel.fromJson(data);
  }

  Future<RouteDetails> getRouteDetails(
    String routeId, {
    String? businessId,
  }) async {
    final body = await _repository.getRouteDetails(
      routeId,
      businessId: businessId,
    );
    final data = body['data'];
    if (data == null) {
      throw Exception('No route data found');
    }
    return RouteDetails.fromJson(data as Map<String, dynamic>);
  }

  Future<RaffleDetailsModel> getRaffleDetails(String raffleId) async {
    final body = await _repository.getRaffleDetails(raffleId);
    return RaffleDetailsModel.fromJson(body);
  }

  Future<ActivityListResponseModel> searchTasks({
    required String query,
    required int page,
    required int limit,
    String? businessId,
  }) async {
    final body = await _repository.searchTasks(
      query: query,
      page: page,
      limit: limit,
      businessId: businessId,
    );
    return ActivityListResponseModel.fromJson(body);
  }

  Future<void> updateEvent(EventUpdateRequest request) {
    final fields = request.toFields();
    return _repository.updateEvent(
      eventId: request.eventId,
      fields: fields.isNotEmpty ? fields : null,
      files: request.toFiles(),
    );
  }

  Future<void> updateRoute(RouteUpdateRequest request) {
    final fields = request.toFields();
    return _repository.updateRoute(
      routeId: request.routeId,
      fields: fields.isNotEmpty ? fields : null,
      files: request.toFiles(),
    );
  }

  Future<void> updateRaffle(RaffleUpdateRequest request) {
    final fields = request.toFields();
    final files = request.toFiles();
    return _repository.updateRaffle(
      raffleId: request.raffleId,
      fields: fields.isNotEmpty ? fields : null,
      files: files.isNotEmpty ? files : null,
    );
  }

  Future<String> createActivity({
    required String url,
    required Map<String, String> body,
    Map<String, File>? files,
  }) async {
    final res = await _repository.createActivity(
      url: url,
      body: body,
      files: files,
    );
    return res['message']?.toString() ?? 'Created successfully';
  }

  Future<AttendeePage<RsvpAttendeeModel>> getEventRsvpList({
    required String eventId,
    int page = 1,
    int limit = 20,
    String? search,
  }) async {
    final body = await _repository.getEventRsvpList(
      eventId: eventId,
      page: page,
      limit: limit,
      search: search,
    );
    return AttendeePage.fromBody(body, RsvpAttendeeModel.fromJson);
  }

  Future<String> exportEventRsvpCsv({required String eventId}) {
    return _repository.exportEventRsvpCsv(eventId: eventId);
  }

  Future<AttendeePage<CheckInAttendeeModel>> getEventCheckins({
    required String eventId,
    int page = 1,
    int limit = 20,
    String? search,
  }) async {
    final body = await _repository.getEventCheckins(
      eventId: eventId,
      page: page,
      limit: limit,
      search: search,
    );
    return AttendeePage.fromBody(body, CheckInAttendeeModel.fromJson);
  }

  Future<String> exportEventCheckinsCsv({required String eventId}) {
    return _repository.exportEventCheckinsCsv(eventId: eventId);
  }

  Future<AttendeePage<CheckInAttendeeModel>> getRouteCheckins({
    required String routeId,
    int page = 1,
    int limit = 20,
    String? search,
  }) async {
    final body = await _repository.getRouteCheckins(
      routeId: routeId,
      page: page,
      limit: limit,
      search: search,
    );
    return AttendeePage.fromBody(body, CheckInAttendeeModel.fromJson);
  }

  Future<String> exportRouteCheckinsCsv({required String routeId}) {
    return _repository.exportRouteCheckinsCsv(routeId: routeId);
  }

  Future<AttendeePage<RaffleParticipantAttendeeModel>> getRaffleParticipants({
    required String raffleId,
    int page = 1,
    int limit = 20,
    String? search,
  }) async {
    final body = await _repository.getRaffleParticipants(
      raffleId: raffleId,
      page: page,
      limit: limit,
      search: search,
    );
    return AttendeePage.fromBody(
      body,
      RaffleParticipantAttendeeModel.fromJson,
    );
  }

  Future<String> exportRaffleParticipantsCsv({required String raffleId}) {
    return _repository.exportRaffleParticipantsCsv(raffleId: raffleId);
  }

  /// [type] is `event`, `route` or `raffle`; [status] `draft` or `published`.
  Future<void> setActivityStatus({
    required String type,
    required String id,
    required String status,
  }) => _repository.setActivityStatus(type: type, id: id, status: status);

  Future<void> archiveActivity({required String type, required String id}) =>
      _repository.archiveActivity(type: type, id: id);

  Future<void> deleteActivity({required String type, required String id}) =>
      _repository.deleteActivity(type: type, id: id);
}
