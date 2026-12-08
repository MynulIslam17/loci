import 'dart:async';

import 'package:get/get.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/features/explore_activity/data/models/attendee_page.dart';

/// Server-paged, server-searched attendee list. Subclasses supply [fetchPage];
/// the screen calls [loadMore] near the end of the list.
abstract class PagedAttendeeController<T> extends GetxController {
  static const pageSize = 20;

  final RxBool _isLoading = false.obs;
  final RxBool _isRefreshing = false.obs;
  final RxBool _isLoadingMore = false.obs;
  final RxBool _hasMore = false.obs;
  final RxInt _total = 0.obs;
  final RxnString _errorMessage = RxnString();
  final RxList<T> _items = <T>[].obs;

  int _page = 0;
  String _searchQuery = '';
  Timer? _searchDebounce;

  /// Bumped on every first-page load so a stale response is dropped.
  int _generation = 0;

  bool get isLoading => _isLoading.value;
  bool get isRefreshing => _isRefreshing.value;
  bool get isLoadingMore => _isLoadingMore.value;
  bool get hasMore => _hasMore.value;
  String? get errorMessage => _errorMessage.value;
  List<T> get items => _items;

  /// Server total for the current search (not just the loaded rows).
  int get totalCount => _total.value;

  bool get hasLoaded => _page > 0;

  Future<AttendeePage<T>> fetchPage({
    required int page,
    required int limit,
    String? search,
  });

  void onSearchChanged(String query) {
    if (query.trim() == _searchQuery.trim()) return;
    _searchQuery = query;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      Duration(milliseconds: query.trim().isEmpty ? 0 : 350),
      () => loadFirstPage(),
    );
  }

  /// Reloads page 1 (initial load, retry, pull to refresh, new search).
  Future<void> loadFirstPage({bool isRefresh = false}) async {
    final generation = ++_generation;
    if (isRefresh) {
      _isRefreshing.value = true;
    } else {
      _isLoading.value = true;
    }
    _errorMessage.value = null;
    try {
      final result = await fetchPage(
        page: 1,
        limit: pageSize,
        search: _searchQuery,
      );
      if (generation != _generation) return;
      _items.assignAll(result.items);
      _total.value = result.total;
      _hasMore.value = result.hasNextPage;
      _page = 1;
    } catch (e) {
      if (generation != _generation) return;
      _errorMessage.value = AppErrorMessages.sanitize(e);
    } finally {
      if (generation == _generation) {
        _isLoading.value = false;
        _isRefreshing.value = false;
        _isLoadingMore.value = false;
      }
    }
  }

  Future<void> loadMore() async {
    if (!_hasMore.value || _isLoadingMore.value || _isLoading.value) return;
    final generation = _generation;
    _isLoadingMore.value = true;
    try {
      final result = await fetchPage(
        page: _page + 1,
        limit: pageSize,
        search: _searchQuery,
      );
      if (generation != _generation) return;
      _items.addAll(result.items);
      _total.value = result.total;
      _hasMore.value = result.hasNextPage && result.items.isNotEmpty;
      _page++;
    } catch (_) {
      // Keep what's loaded; the next scroll to the end retries.
    } finally {
      if (generation == _generation) _isLoadingMore.value = false;
    }
  }

  /// Clears state when the screen opens for a different activity.
  void resetList() {
    _generation++;
    _searchDebounce?.cancel();
    _searchQuery = '';
    _page = 0;
    _items.clear();
    _total.value = 0;
    _hasMore.value = false;
    _errorMessage.value = null;
  }

  @override
  void onClose() {
    _searchDebounce?.cancel();
    super.onClose();
  }
}
