import 'package:get/get.dart';
import 'package:loci/features/community/data/models/community_model.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/routes/app_routes.dart';

/// Communities hub: "My communities" (joined/owned) and "Discover"
/// (communities to join).
///
/// Each list has its own search query, searched on the server, so searching
/// one list never filters the other. A newer request always wins: a slower,
/// older response is ignored.
///
/// UI → [AllCommunityController] → [CommunityService] → repository → API.
class AllCommunityController extends GetxController {
  AllCommunityController(this._service);

  final CommunityService _service;

  /// Discover page size. The joined list is not paginated by the API.
  static const int pageSize = 10;

  // ── My communities ────────────────────────────────────────────────────
  final joined = <CommunityModel>[].obs;
  final joinedQuery = ''.obs;
  final joinedLoading = false.obs;
  final joinedError = RxnString();
  final joinedLoaded = false.obs;
  int _joinedRequest = 0;

  // ── Discover ──────────────────────────────────────────────────────────
  final available = <CommunityModel>[].obs;
  final availableQuery = ''.obs;
  final availableLoading = false.obs;
  final availableError = RxnString();
  final availableLoaded = false.obs;
  final loadingMore = false.obs;
  final loadMoreFailed = false.obs;
  final hasNextPage = false.obs;
  int _page = 1;
  int _availableRequest = 0;

  /// Nothing has loaded and the first request failed.
  bool get hasFatalLoadError =>
      !joinedLoaded.value &&
      !availableLoaded.value &&
      !joinedLoading.value &&
      !availableLoading.value &&
      (joinedError.value != null || availableError.value != null);

  String? get errorMessage => joinedError.value ?? availableError.value;

  @override
  void onInit() {
    super.onInit();
    refreshCommunities();
  }

  /// Reloads both lists, keeping each list's current search.
  Future<void> refreshCommunities() {
    if (joinedQuery.value.trim() == availableQuery.value.trim()) {
      return _loadBoth(joinedQuery.value.trim());
    }
    return Future.wait([
      searchJoined(joinedQuery.value),
      searchAvailable(availableQuery.value),
    ]);
  }

  /// One request fills both lists when they share the same query.
  Future<void> _loadBoth(String query) async {
    final int joinedId = ++_joinedRequest;
    final int availableId = ++_availableRequest;
    joinedLoading.value = true;
    availableLoading.value = true;
    joinedError.value = null;
    availableError.value = null;
    loadMoreFailed.value = false;

    try {
      final model = await _service.getCommunities(
        page: 1,
        limit: pageSize,
        search: query,
      );
      if (joinedId == _joinedRequest) {
        joined.assignAll(model.joined);
        joinedLoaded.value = true;
      }
      if (availableId == _availableRequest) {
        _page = 1;
        available.assignAll(model.available);
        hasNextPage.value = model.meta?.hasNextPage ?? false;
        availableLoaded.value = true;
      }
    } catch (e) {
      final String message = _messageOf(e);
      if (joinedId == _joinedRequest) joinedError.value = message;
      if (availableId == _availableRequest) availableError.value = message;
    } finally {
      if (joinedId == _joinedRequest) joinedLoading.value = false;
      if (availableId == _availableRequest) availableLoading.value = false;
    }
  }

  /// Searches "My communities" only.
  Future<void> searchJoined(String query) async {
    joinedQuery.value = query;
    final int id = ++_joinedRequest;
    joinedLoading.value = true;
    joinedError.value = null;
    try {
      final model = await _service.getCommunities(
        page: 1,
        limit: pageSize,
        search: query.trim(),
      );
      if (id != _joinedRequest) return;
      joined.assignAll(model.joined);
      joinedLoaded.value = true;
    } catch (e) {
      if (id == _joinedRequest) joinedError.value = _messageOf(e);
    } finally {
      if (id == _joinedRequest) joinedLoading.value = false;
    }
  }

  /// Searches "Discover" only, starting again from the first page.
  Future<void> searchAvailable(String query) async {
    availableQuery.value = query;
    final int id = ++_availableRequest;
    availableLoading.value = true;
    availableError.value = null;
    loadMoreFailed.value = false;
    try {
      final model = await _service.getCommunities(
        page: 1,
        limit: pageSize,
        search: query.trim(),
      );
      if (id != _availableRequest) return;
      _page = 1;
      available.assignAll(model.available);
      hasNextPage.value = model.meta?.hasNextPage ?? false;
      availableLoaded.value = true;
    } catch (e) {
      if (id == _availableRequest) availableError.value = _messageOf(e);
    } finally {
      if (id == _availableRequest) availableLoading.value = false;
    }
  }

  /// Next "Discover" page for the current search.
  Future<void> loadMoreCommunities() async {
    if (!hasNextPage.value || loadingMore.value || availableLoading.value) {
      return;
    }
    final int id = _availableRequest;
    loadingMore.value = true;
    loadMoreFailed.value = false;
    try {
      final model = await _service.getCommunities(
        page: _page + 1,
        limit: pageSize,
        search: availableQuery.value.trim(),
      );
      // A new search or refresh started meanwhile: this page is stale.
      if (id != _availableRequest) return;
      _page++;
      final Set<String> seen = available.map((c) => c.id).toSet();
      available.addAll(model.available.where((c) => seen.add(c.id)));
      hasNextPage.value = model.meta?.hasNextPage ?? false;
    } catch (_) {
      if (id == _availableRequest) loadMoreFailed.value = true;
    } finally {
      loadingMore.value = false;
    }
  }

  void openCommunity(CommunityModel community) {
    Get.toNamed(
      AppRoutes.communityScreen,
      arguments: {
        'communityRole': community.role,
        'communityId': community.id,
        'communityName': community.name,
      },
    );
  }

  static String _messageOf(Object e) =>
      e.toString().replaceFirst('Exception: ', '');
}
