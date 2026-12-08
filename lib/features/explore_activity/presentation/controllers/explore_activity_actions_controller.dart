import 'package:get/get.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/explore_activity/domain/services/explore_activity_service.dart';

/// What the owner can do to an event, route or raffle from its card menu.
enum ExploreActivityAction { publish, unpublish, archive, delete }

/// Status changes for the business's own activities. Server rules:
/// `draft` ↔ `published`, archive sets `cancelled`, delete removes it.
class ExploreActivityActionsController extends GetxController {
  ExploreActivityActionsController(this._service);

  final ExploreActivityService _service;

  /// Ids with a request in flight (their menu shows a spinner).
  final RxSet<String> busyIds = <String>{}.obs;

  bool isBusy(String id) => busyIds.contains(id);

  /// Menu entries for a [status]. Archived (`cancelled`) items can only be
  /// deleted: republishing them isn't supported.
  static List<ExploreActivityAction> actionsFor(String status) {
    switch (status.trim().toLowerCase()) {
      case 'draft':
        return const [
          ExploreActivityAction.publish,
          ExploreActivityAction.delete,
        ];
      case 'published':
      case 'active':
        return const [
          ExploreActivityAction.unpublish,
          ExploreActivityAction.archive,
          ExploreActivityAction.delete,
        ];
      case 'cancelled':
      case 'archived':
        return const [ExploreActivityAction.delete];
      default:
        return const [
          ExploreActivityAction.archive,
          ExploreActivityAction.delete,
        ];
    }
  }

  /// Runs [action] on the activity; true when the server accepted it.
  /// [type] is `event`, `route` or `raffle`.
  Future<bool> run({
    required String type,
    required String id,
    required ExploreActivityAction action,
  }) async {
    if (id.isEmpty || isBusy(id)) return false;
    busyIds.add(id);
    try {
      switch (action) {
        case ExploreActivityAction.publish:
          await _service.setActivityStatus(
            type: type,
            id: id,
            status: 'published',
          );
        case ExploreActivityAction.unpublish:
          await _service.setActivityStatus(type: type, id: id, status: 'draft');
        case ExploreActivityAction.archive:
          await _service.archiveActivity(type: type, id: id);
        case ExploreActivityAction.delete:
          await _service.deleteActivity(type: type, id: id);
      }
      SnackbarService.success(_doneMessage(type, action));
      return true;
    } catch (e) {
      SnackbarService.error(AppErrorMessages.sanitize(e));
      return false;
    } finally {
      busyIds.remove(id);
    }
  }

  static String _doneMessage(String type, ExploreActivityAction action) {
    final noun = '${type[0].toUpperCase()}${type.substring(1)}';
    return switch (action) {
      ExploreActivityAction.publish => '$noun published',
      ExploreActivityAction.unpublish => '$noun moved to drafts',
      ExploreActivityAction.archive => '$noun archived',
      ExploreActivityAction.delete => '$noun deleted',
    };
  }
}
