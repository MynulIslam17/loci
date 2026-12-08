import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:get/get.dart';
import 'package:loci/features/community/data/community_api_exception.dart';
import 'package:loci/core/utils/paginated_list_fetch_state.dart';
import 'package:loci/features/community/data/models/community_member_model.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/my_community_controller.dart';
import 'package:loci/shared/models/pagination_model.dart';

class CommunityMemberController extends GetxController {
  CommunityMemberController(this._service);

  final CommunityService _service;

  final PaginatedListFetchState _fetch = PaginatedListFetchState();

  final members = <CommunityMemberModel>[].obs;

  final isExporting = false.obs;

  final errorMessage = RxnString();

  /// Why the last add / remove / export failed. Kept apart from
  /// [errorMessage] (the list's load error) so a failed action never turns
  /// the member list into "Couldn't load members".
  final actionErrorMessage = RxnString();
  final successMessage = RxnString();
  final meta = Rxn<PaginationMeta>();

  bool get isInitialLoading => _fetch.initialLoading.value;
  bool get isRefreshing => _fetch.refreshing.value;
  bool get showInitialShimmer => _fetch.showInitialShimmer;
  bool get hasFetched => _fetch.hasFetched.value;
  RxBool get isLoading => _fetch.initialLoading;
  RxBool get isPaginationLoading => _fetch.loadingMore;

  int _currentPage = 1;
  String? _communityId;

  /// Community whose members are already loaded in memory. Used to avoid
  /// re-hitting the API every time the screen is re-opened.
  String? _loadedCommunityId;
  String _searchTerm = '';
  Timer? _debounce;

  /// Bumped for every first-page request; older responses are ignored, so a
  /// search typed while another load is running is never lost.
  int _requestSeq = 0;

  /// The search currently applied to [members].
  String get searchTerm => _searchTerm;
  final totalCount = 0.obs;

  bool get hasMore => meta.value?.hasNextPage ?? false;

  /// Number of members matching the active search, or null when no search
  /// is applied. Reads [meta] (reactive) so the header updates with results.
  int? get searchMatchCount {
    final m = meta.value;
    if (_searchTerm.isEmpty || m == null) return null;
    return m.total > 0 || members.isEmpty ? m.total : members.length;
  }

  /// Called when the screen opens. Fetches members only the first time for a
  /// given community; subsequent opens reuse the cached list. Use
  /// [refreshMembers] (pull-to-refresh) to force a reload.
  Future<void> init({
    required String communityId,
    bool forceRefresh = false,
  }) async {
    _debounce?.cancel();
    // A search typed before leaving the screen never ran; don't keep its
    // shimmer.
    isSearching.value = false;
    final canReuse = _loadedCommunityId == communityId && _searchTerm.isEmpty;
    _communityId = communityId;
    if (!forceRefresh && canReuse) return;
    _loadedCommunityId = null;
    _searchTerm = '';
    isSearching.value = false;
    members.clear();
    meta.value = null;
    totalCount.value = 0;
    _fetch.reset();
    await fetchMembers(isRefresh: true);
  }

  /// True from the first keystroke of a new search until its results arrive,
  /// so the list shows a shimmer instead of stale rows (or a premature
  /// "No matching members"). Pull-to-refresh doesn't set it.
  final isSearching = false.obs;

  void onSearchChanged(String query) {
    _debounce?.cancel();
    final trimmed = query.trim();
    if (trimmed == _searchTerm) {
      // Back to what's already shown (e.g. typed then deleted a letter).
      isSearching.value = false;
      return;
    }
    isSearching.value = true;
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _searchTerm = trimmed;
      fetchMembers(isRefresh: true);
    });
  }

  void clearSearch() {
    _debounce?.cancel();
    if (_searchTerm.isEmpty) {
      isSearching.value = false;
      return;
    }
    isSearching.value = true;
    _searchTerm = '';
    fetchMembers(isRefresh: true);
  }

  @override
  void onClose() {
    _debounce?.cancel();
    super.onClose();
  }

  Future<void> fetchMembers({bool isRefresh = false}) async {
    final communityId = _communityId;
    if (communityId == null || communityId.isEmpty) return;
    final int requestId = ++_requestSeq;

    if (isRefresh) {
      _currentPage = 1;
    }

    _loadedCommunityId = null;
    _fetch.endLoadMore();
    _fetch.beginFirstPage(isRefresh: isRefresh);
    errorMessage.value = null;

    try {
      final result = await _service.getCommunityMembers(
        communityId: communityId,
        page: _currentPage,
        limit: 20,
        searchTerm: _searchTerm.isNotEmpty ? _searchTerm : null,
      );
      if (requestId != _requestSeq) return;
      if (isRefresh) {
        members.assignAll(result.data);
      } else {
        members.addAll(result.data);
      }
      meta.value = result.meta;
      _loadedCommunityId = communityId;
      if (_searchTerm.isEmpty) {
        totalCount.value = result.meta.total;
        _syncHeaderMemberCount();
      }
      _fetch.endFirstPage();
      isSearching.value = false;
    } catch (e) {
      if (requestId != _requestSeq) return;
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
      _fetch.endFirstPage(markFetched: hasFetched);
      isSearching.value = false;
    }
  }

  Future<void> fetchMoreMembers() async {
    final communityId = _communityId;
    if (communityId == null || communityId.isEmpty) return;
    if (!hasMore ||
        isInitialLoading ||
        isRefreshing ||
        isPaginationLoading.value) {
      return;
    }

    final int requestId = _requestSeq;
    try {
      _fetch.beginLoadMore();

      final nextPage = _currentPage + 1;

      final result = await _service.getCommunityMembers(
        communityId: communityId,
        page: nextPage,
        limit: 20,
        searchTerm: _searchTerm.isNotEmpty ? _searchTerm : null,
      );

      // A new search or refresh started meanwhile: this page is stale.
      if (requestId != _requestSeq) return;
      members.addAll(result.data);
      meta.value = result.meta;
      _currentPage = nextPage;
    } catch (e) {
      if (requestId != _requestSeq) return;
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (requestId == _requestSeq) _fetch.endLoadMore();
    }
  }

  Future<void> refreshMembers() async {
    await fetchMembers(isRefresh: true);
  }

  Future<bool> addMember({required String email, String? note}) async {
    final communityId = _communityId;
    if (communityId == null || communityId.isEmpty) return false;

    try {
      actionErrorMessage.value = null;
      successMessage.value = null;
      successMessage.value = await _service.addCommunityMember(
        communityId: communityId,
        email: email,
        note: note,
      );
      await fetchMembers(isRefresh: true);
      return true;
    } catch (e) {
      actionErrorMessage.value = addMemberErrorText(e);
      return false;
    }
  }

  /// Plain-language reason a member couldn't be added, by backend code.
  static String addMemberErrorText(Object error) {
    final raw = error.toString().replaceFirst('Exception: ', '').trim();
    return switch (CommunityApiException.codeOf(error)) {
      CommunityErrorCode.alreadyMember =>
        'This person is already a member of the community.',
      CommunityErrorCode.invitePending =>
        'An invitation is already waiting for this person.',
      CommunityErrorCode.userNotFound => 'That Loci account no longer exists.',
      _ => raw.isEmpty ? 'Could not add member' : raw,
    };
  }

  Future<bool> removeMember(String memberId) async {
    final communityId = _communityId;
    if (communityId == null || communityId.isEmpty) return false;

    try {
      actionErrorMessage.value = null;
      await _service.removeMember(communityId: communityId, memberId: memberId);
      members.removeWhere((m) => m.id == memberId);
      if (_searchTerm.isEmpty) {
        totalCount.value = (totalCount.value - 1).clamp(0, 1 << 30);
        _syncHeaderMemberCount();
      }
      return true;
    } catch (e) {
      actionErrorMessage.value = e.toString().replaceFirst('Exception: ', '');
      return false;
    }
  }

  Future<bool> exportMembers() async {
    final communityId = _communityId;
    if (communityId == null || communityId.isEmpty) return false;

    try {
      isExporting.value = true;
      actionErrorMessage.value = null;
      final csv = await _service.exportCommunityMembers(
        communityId: communityId,
      );
      final saved = await FilePicker.platform.saveFile(
        fileName: 'community_members.csv',
        bytes: utf8.encode(csv),
      );
      return saved != null;
    } catch (e) {
      actionErrorMessage.value = e.toString().replaceFirst('Exception: ', '');
      return false;
    } finally {
      isExporting.value = false;
    }
  }

  void _syncHeaderMemberCount() {
    final communityId = _communityId;
    if (communityId == null || communityId.isEmpty) return;
    if (!Get.isRegistered<MyCommunityController>()) return;
    Get.find<MyCommunityController>().updateMemberCount(totalCount.value);
  }
}
