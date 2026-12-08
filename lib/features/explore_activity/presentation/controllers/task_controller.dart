import 'package:get/get.dart';
import 'package:loci/features/explore_activity/data/models/activity_task_search_model.dart';
import 'package:loci/features/explore_activity/domain/services/explore_activity_service.dart';

class TaskController extends GetxController {
  TaskController(this._service);

  final ExploreActivityService _service;

  final RxBool isLoading = false.obs;
  final RxBool isPaginationLoading = false.obs;
  final RxnString errorMessage = RxnString();
  final RxList<TaskModel> taskList = <TaskModel>[].obs;

  int _currentPage = 1;
  final RxBool hasMore = true.obs;
  final int _limit = 20;

  String _searchQuery = '';

  /// The search endpoint requires a query; until one is typed the sheet
  /// shows a prompt instead of a misleading "No activities found".
  final RxBool awaitingQuery = true.obs;

  /// Bumped per request so a slow answer for an older keystroke can't
  /// overwrite the results of a newer one.
  int _generation = 0;

  Future<void> fetchTasks({
    bool isRefresh = false,
    String query = '',
    String? businessId,
  }) async {
    if (isRefresh) {
      _currentPage = 1;
      hasMore.value = true;
      taskList.clear();
    }

    _searchQuery = query.trim();
    final int generation = ++_generation;
    errorMessage.value = null;
    awaitingQuery.value = _searchQuery.isEmpty;
    if (_searchQuery.isEmpty) {
      taskList.clear();
      hasMore.value = false;
      isLoading.value = false;
      return;
    }
    isLoading.value = true;

    try {
      final model = await _service.searchTasks(
        query: _searchQuery,
        page: _currentPage,
        limit: _limit,
        businessId: businessId,
      );
      if (generation != _generation) return;
      taskList.assignAll(model.activities);
      hasMore.value = model.meta.hasNextPage;
    } catch (e) {
      if (generation != _generation) return;
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (generation == _generation) isLoading.value = false;
    }
  }

  Future<void> loadMoreTasks({String? businessId}) async {
    if (_searchQuery.isEmpty ||
        !hasMore.value ||
        isPaginationLoading.value) {
      return;
    }

    isPaginationLoading.value = true;
    _currentPage++;

    try {
      final model = await _service.searchTasks(
        query: _searchQuery,
        page: _currentPage,
        limit: _limit,
        businessId: businessId,
      );
      taskList.addAll(model.activities);
      hasMore.value = model.meta.hasNextPage;
    } catch (e) {
      _currentPage--;
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
    } finally {
      isPaginationLoading.value = false;
    }
  }

  void reset() {
    isLoading.value = false;
    isPaginationLoading.value = false;
    errorMessage.value = null;
    taskList.clear();
    _currentPage = 1;
    hasMore.value = true;
    _searchQuery = '';
    awaitingQuery.value = true;
    _generation++;
  }
}
