import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/explore_activity/data/models/activity_attendee_model.dart';
import 'package:loci/features/explore_activity/data/models/attendee_page.dart';
import 'package:loci/features/explore_activity/domain/services/explore_activity_service.dart';
import 'package:loci/features/explore_activity/presentation/controllers/paged_attendee_controller.dart';
import 'package:get/get.dart';

class TotalParticipantsController
    extends PagedAttendeeController<RaffleParticipantAttendeeModel> {
  TotalParticipantsController(this._service);

  final ExploreActivityService _service;

  final RxBool _isExporting = false.obs;

  String? _raffleId;

  bool get isExporting => _isExporting.value;
  String? get raffleId => _raffleId;
  List<RaffleParticipantAttendeeModel> get participants => items;

  void initForRaffle(String raffleId) {
    if (_raffleId == raffleId && hasLoaded) {
      onSearchChanged('');
      return;
    }
    resetList();
    _raffleId = raffleId;
    fetchParticipants();
  }

  @override
  Future<AttendeePage<RaffleParticipantAttendeeModel>> fetchPage({
    required int page,
    required int limit,
    String? search,
  }) => _service.getRaffleParticipants(
    raffleId: _raffleId ?? '',
    page: page,
    limit: limit,
    search: search,
  );

  Future<void> fetchParticipants({bool isRefresh = false}) async {
    final id = _raffleId;
    if (id == null || id.isEmpty) return;
    await loadFirstPage(isRefresh: isRefresh);
  }

  Future<void> exportCsv() async {
    final id = _raffleId;
    if (id == null || id.isEmpty) {
      SnackbarService.error('Raffle ID not found');
      return;
    }

    try {
      _isExporting.value = true;
      final csv = await _service.exportRaffleParticipantsCsv(raffleId: id);
      if (csv.trim().isEmpty) {
        SnackbarService.error('No participant data to export');
        return;
      }

      final fileName = 'raffle-participants-$id.csv';
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Raffle Participants List',
        fileName: fileName,
        bytes: utf8.encode(csv),
      );

      if (savedPath != null) {
        SnackbarService.success('Participants list saved successfully');
      }
    } catch (e) {
      SnackbarService.error(AppErrorMessages.sanitize(e));
    } finally {
      _isExporting.value = false;
    }
  }
}
