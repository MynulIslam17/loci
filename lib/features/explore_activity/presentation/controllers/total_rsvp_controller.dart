import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/explore_activity/data/models/activity_attendee_model.dart';
import 'package:loci/features/explore_activity/data/models/attendee_page.dart';
import 'package:loci/features/explore_activity/domain/services/explore_activity_service.dart';
import 'package:loci/features/explore_activity/presentation/controllers/paged_attendee_controller.dart';
import 'package:get/get.dart';

class TotalRsvpController extends PagedAttendeeController<RsvpAttendeeModel> {
  TotalRsvpController(this._service);

  final ExploreActivityService _service;

  final RxBool _isExporting = false.obs;

  String? _eventId;

  bool get isExporting => _isExporting.value;
  String? get eventId => _eventId;
  List<RsvpAttendeeModel> get attendees => items;

  void initForEvent(String eventId) {
    if (_eventId == eventId && hasLoaded) {
      onSearchChanged('');
      return;
    }
    resetList();
    _eventId = eventId;
    fetchRsvpList();
  }

  @override
  Future<AttendeePage<RsvpAttendeeModel>> fetchPage({
    required int page,
    required int limit,
    String? search,
  }) => _service.getEventRsvpList(
    eventId: _eventId ?? '',
    page: page,
    limit: limit,
    search: search,
  );

  Future<void> fetchRsvpList({bool isRefresh = false}) async {
    final id = _eventId;
    if (id == null || id.isEmpty) return;
    await loadFirstPage(isRefresh: isRefresh);
  }

  Future<void> exportCsv() async {
    final id = _eventId;
    if (id == null || id.isEmpty) {
      SnackbarService.error('Event ID not found');
      return;
    }

    try {
      _isExporting.value = true;
      final csv = await _service.exportEventRsvpCsv(eventId: id);
      if (csv.trim().isEmpty) {
        SnackbarService.error('No RSVP data to export');
        return;
      }

      final fileName = 'event-rsvp-$id.csv';
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save RSVP List',
        fileName: fileName,
        bytes: utf8.encode(csv),
      );

      if (savedPath != null) {
        SnackbarService.success('RSVP list saved successfully');
      }
    } catch (e) {
      SnackbarService.error(AppErrorMessages.sanitize(e));
    } finally {
      _isExporting.value = false;
    }
  }
}
