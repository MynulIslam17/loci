import 'dart:async';

import 'package:get/get.dart';
import 'package:loci/core/enums/acitivty_ref_type.dart';
import 'package:loci/shared/models/pagination_model.dart';
import 'package:loci/features/community/data/models/activity_model.dart';
import 'package:loci/features/community/data/models/activity_search_response.dart';
import 'package:loci/features/community/presentation/controllers/my_community_controller.dart';
import 'package:loci/features/community/domain/services/community_service.dart';

class SearchActivityController extends GetxController {
  SearchActivityController(this._service);

  final CommunityService _service;

  // -------------------------------------------------
  // STATE
  // -------------------------------------------------
  final activities = <ActivityModel>[].obs;
  final isLoading = false.obs;
  final isPaginationLoading = false.obs;
  final errorMessage = RxnString();
  final meta = Rxn<PaginationMeta>();

  int _currentPage = 1;
  String _communityId = '';
  final currentType = ActivityRefType.event.obs;
  String _searchQuery = '';
  Timer? _debounce;

  static const int _limit = 5;

  bool get hasMore => meta.value?.hasNextPage ?? false;

  // -------------------------------------------------
  // SETUP  (sets params, no fetch — call once on screen init)
  // -------------------------------------------------
  void setup(String communityId, ActivityRefType type) {
    _communityId = communityId;
    currentType.value = type;
  }

  // -------------------------------------------------
  // DEBOUNCED ENTRY POINT — call this from the UI onChanged
  // -------------------------------------------------
  void onSearchChanged(String query) {
    _debounce?.cancel();
    final trimmed = query.trim();
    // Clearing the box goes back to the full list rather than nothing.
    _debounce = Timer(
      Duration(milliseconds: trimmed.isEmpty ? 0 : 400),
      () => search(trimmed),
    );
  }

  /// The current search text ('' = everything of [currentType]).
  String get searchQuery => _searchQuery;

  /// Shows the activities of the current type without a search term, so the
  /// owner can pick one without guessing a name. No-op if they're loaded.
  Future<void> loadInitial() async {
    if (_searchQuery.isEmpty &&
        meta.value != null &&
        errorMessage.value == null) {
      return;
    }
    _debounce?.cancel();
    await search('');
  }

  // -------------------------------------------------
  // SEARCH  (resets to page 1, triggers fetch)
  // -------------------------------------------------
  Future<void> search(String query) async {
    _searchQuery = query;
    await fetchActivities(isRefresh: true);
  }

  // -------------------------------------------------
  // CHANGE TYPE  (resets local state, no fetch until next search)
  // -------------------------------------------------
  void changeType(ActivityRefType type) {
    if (currentType.value == type) return;
    _debounce?.cancel();
    _requestSeq++; // drop any reply for the previous type
    isLoading.value = false;
    errorMessage.value = null;
    currentType.value = type;
    _searchQuery = '';
    _currentPage = 1;
    activities.clear();
    meta.value = null;
  }

  // -------------------------------------------------
  // FETCH FIRST PAGE
  // -------------------------------------------------
  /// Bumped for each first-page request; slower, older replies are dropped
  /// so fast typing or a type switch never shows results for another query.
  int _requestSeq = 0;

  Future<void> fetchActivities({bool isRefresh = false}) async {
    if (_communityId.isEmpty) return;
    final requestId = ++_requestSeq;

    try {
      isLoading.value = true;
      errorMessage.value = null;

      if (isRefresh) {
        _currentPage = 1;
        activities.clear();
      }

      final result = await _fetchPage(_currentPage);
      if (requestId != _requestSeq) return;
      _appendUnique(result.data);
      meta.value = result.meta;
    } catch (e) {
      if (requestId != _requestSeq) return;
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (requestId == _requestSeq) isLoading.value = false;
    }
  }

  /// The community's business: its events / routes / raffles are what an
  /// activity announcement can share. Resolved once per community.
  Future<String>? _businessId;
  String? _businessIdFor;

  /// Shared by concurrent requests; a failed lookup is retried next time.
  Future<String> _resolveBusinessId() {
    if (_businessIdFor != _communityId || _businessId == null) {
      _businessIdFor = _communityId;
      _businessId = _lookupBusinessId(_communityId)
        ..catchError((Object _) {
          _businessId = null;
          return '';
        });
    }
    return _businessId!;
  }

  Future<String> _lookupBusinessId(String communityId) async {
    String? id;
    if (Get.isRegistered<MyCommunityController>()) {
      final loaded = Get.find<MyCommunityController>().community.value;
      if (loaded?.id == communityId) id = loaded?.business.id;
    }
    if (id == null || id.isEmpty) {
      id = (await _service.getSingleCommunity(communityId)).business.id;
    }
    if (id.isEmpty) throw Exception("Couldn't find this community's business");
    return id;
  }

  Future<ActivitySearchResponse> _fetchPage(int page) async {
    final businessId = await _resolveBusinessId();
    return _service.getBusinessActivities(
      businessId: businessId,
      type: currentType.value,
      search: _searchQuery.isNotEmpty ? _searchQuery : null,
      page: page,
      limit: _limit,
    );
  }

  void _appendUnique(List<ActivityModel> items) {
    final seen = activities.map((a) => a.id).toSet();
    for (final item in items) {
      if (item.id.isNotEmpty && seen.add(item.id)) {
        activities.add(item);
      }
    }
  }

  @override
  void onClose() {
    _debounce?.cancel();
    super.onClose();
  }

  // -------------------------------------------------
  // PAGINATION
  // -------------------------------------------------
  Future<void> fetchMore() async {
    if (!hasMore || isPaginationLoading.value || isLoading.value) return;
    final requestId = _requestSeq;

    try {
      isPaginationLoading.value = true;

      _currentPage++;

      final result = await _fetchPage(_currentPage);
      if (requestId != _requestSeq) return;
      _appendUnique(result.data);
      meta.value = result.meta;
    } catch (e) {
      if (requestId != _requestSeq) return;
      _currentPage--;
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
    } finally {
      isPaginationLoading.value = false;
    }
  }
}
