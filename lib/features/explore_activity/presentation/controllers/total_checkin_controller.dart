import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/explore_activity/data/models/activity_attendee_model.dart';
import 'package:loci/features/explore_activity/data/models/attendee_page.dart';
import 'package:loci/features/explore_activity/domain/services/explore_activity_service.dart';
import 'package:loci/features/explore_activity/presentation/controllers/paged_attendee_controller.dart';
import 'package:get/get.dart';

class TotalCheckinController
    extends PagedAttendeeController<CheckInAttendeeModel> {
  TotalCheckinController(this._service);

  final ExploreActivityService _service;

  final RxBool _isExporting = false.obs;

  String? _entityId;
  String _activityType = 'event'; // 'event' or 'route'

  bool get isExporting => _isExporting.value;
  String? get entityId => _entityId;
  String get activityType => _activityType;
  List<CheckInAttendeeModel> get attendees => items;

  void initForActivity({required String entityId, String type = 'event'}) {
    if (_entityId == entityId && _activityType == type && hasLoaded) {
      onSearchChanged('');
      return;
    }
    resetList();
    _entityId = entityId;
    _activityType = type;
    fetchCheckins();
  }

  @override
  Future<AttendeePage<CheckInAttendeeModel>> fetchPage({
    required int page,
    required int limit,
    String? search,
  }) {
    final id = _entityId ?? '';
    return _activityType == 'route'
        ? _service.getRouteCheckins(
            routeId: id,
            page: page,
            limit: limit,
            search: search,
          )
        : _service.getEventCheckins(
            eventId: id,
            page: page,
            limit: limit,
            search: search,
          );
  }

  Future<void> fetchCheckins({bool isRefresh = false}) async {
    final id = _entityId;
    if (id == null || id.isEmpty) return;
    await loadFirstPage(isRefresh: isRefresh);
  }

  Future<void> exportCsv() async {
    final id = _entityId;
    if (id == null || id.isEmpty) {
      SnackbarService.error('Activity ID not found');
      return;
    }

    try {
      _isExporting.value = true;
      final String csv;
      if (_activityType == 'route') {
        csv = await _service.exportRouteCheckinsCsv(routeId: id);
      } else {
        csv = await _service.exportEventCheckinsCsv(eventId: id);
      }

      if (csv.trim().isEmpty) {
        SnackbarService.error('No check-in data to export');
        return;
      }

      final fileName = '$_activityType-checkins-$id.csv';
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Check-in Leads',
        fileName: fileName,
        bytes: utf8.encode(csv),
      );

      if (savedPath != null) {
        SnackbarService.success('Check-in leads saved successfully');
      }
    } catch (e) {
      SnackbarService.error(AppErrorMessages.sanitize(e));
    } finally {
      _isExporting.value = false;
    }
  }
}
