import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/dialog_helper.dart';
import 'package:loci/features/explore_activity/domain/services/explore_activity_service.dart';
import 'package:loci/features/explore_activity/presentation/controllers/explore_activity_actions_controller.dart';
import 'package:loci/features/explore_activity/presentation/widgets/explore_activity_status_badge.dart';

/// Card corner for the business's own activity: a status badge (hidden when
/// published, the normal state) and a ⋯ menu to publish, move to drafts,
/// archive or delete. [onChanged] runs after the server accepts a change.
class ExploreActivityStatusMenu extends StatelessWidget {
  const ExploreActivityStatusMenu({
    super.key,
    required this.type,
    required this.id,
    required this.title,
    required this.status,
    required this.onChanged,
    this.leading,
  });

  /// `event`, `route` or `raffle`.
  final String type;
  final String id;
  final String title;
  final String status;
  final VoidCallback onChanged;

  /// Shown before the status badge (e.g. the route's visibility badge).
  final Widget? leading;

  static ExploreActivityActionsController get _actions {
    if (Get.isRegistered<ExploreActivityActionsController>()) {
      return Get.find<ExploreActivityActionsController>();
    }
    return Get.put(
      ExploreActivityActionsController(Get.find<ExploreActivityService>()),
    );
  }

  bool get _showBadge {
    final s = status.trim().toLowerCase();
    return s.isNotEmpty && s != 'published' && s != 'active';
  }

  Future<void> _select(
    BuildContext context,
    ExploreActivityAction action,
  ) async {
    Future<void> go() async {
      final ok = await _actions.run(type: type, id: id, action: action);
      if (ok) onChanged();
    }

    final name = title.trim().isEmpty ? 'this $type' : '"${title.trim()}"';
    switch (action) {
      case ExploreActivityAction.publish:
        await go();
      case ExploreActivityAction.unpublish:
        await showDeleteDialog(
          context: context,
          title: 'Move to drafts?',
          message:
              '$name will be hidden from people until you publish it again.',
          confirmLabel: 'Move to drafts',
          onDelete: go,
        );
      case ExploreActivityAction.archive:
        await showDeleteDialog(
          context: context,
          title: 'Archive $type?',
          message:
              '$name will end and disappear from Explore. '
              'Attendee lists stay available. This can\'t be undone.',
          confirmLabel: 'Archive',
          onDelete: go,
        );
      case ExploreActivityAction.delete:
        await showDeleteDialog(
          context: context,
          title: 'Delete $type?',
          message: '$name will be removed permanently.',
          onDelete: go,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final actions = ExploreActivityActionsController.actionsFor(status);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 6)],
        if (_showBadge) ExploreActivityStatusBadge(status: status),
        Obx(() {
          if (_actions.isBusy(id)) {
            return const SizedBox(
              width: 40,
              height: 32,
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          return SizedBox(
            width: 40,
            height: 32,
            child: PopupMenuButton<ExploreActivityAction>(
              tooltip: 'More',
              padding: EdgeInsets.zero,
              icon: Icon(Icons.more_horiz, color: colors.onSurfaceVariant),
              onSelected: (a) => _select(context, a),
              itemBuilder: (_) => [
                for (final a in actions)
                  PopupMenuItem(
                    value: a,
                    child: _MenuRow(action: a, type: type),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.action, required this.type});

  final ExploreActivityAction action;
  final String type;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final (IconData icon, String label, Color color) = switch (action) {
      ExploreActivityAction.publish => (
        Icons.public,
        'Publish',
        colors.primary,
      ),
      ExploreActivityAction.unpublish => (
        Icons.edit_note_outlined,
        'Move to drafts',
        colors.onSurface,
      ),
      ExploreActivityAction.archive => (
        Icons.archive_outlined,
        'Archive',
        colors.onSurface,
      ),
      ExploreActivityAction.delete => (
        Icons.delete_outline,
        'Delete $type',
        colors.error,
      ),
    };
    return Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Text(label, style: AppTextStyle.textSm(color: color)),
      ],
    );
  }
}
