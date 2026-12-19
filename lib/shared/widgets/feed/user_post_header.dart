import 'package:flutter/material.dart';
import 'package:loci/core/utils/dialog_helper.dart';
import 'package:loci/shared/widgets/custom_image_container.dart';

import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/app_colors.dart';

class UserPostHeader extends StatelessWidget {
  final String fullName;
  final String date;
  final String category;
  final String imagePath;
  final bool isModerator;
  final String? imageCacheKey;

  /// Shows a "Delete post" menu (with a confirm step) when set.
  final VoidCallback? onDelete;

  /// Shows "Report post" in the same menu when set (posts by someone else).
  final VoidCallback? onReport;

  /// Opens the author's profile when the photo or name is tapped.
  final VoidCallback? onProfileTap;

  const UserPostHeader({
    super.key,
    required this.fullName,
    required this.date,
    required this.category,
    required this.imagePath,
    this.isModerator = false,
    this.imageCacheKey,
    this.onDelete,
    this.onReport,
    this.onProfileTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;

    // Only the picture and the name open the profile, not the whole row:
    // a tap on the date, the category or empty space does nothing.
    Widget tappable(Widget child) => onProfileTap == null
        ? child
        : Semantics(
            button: true,
            label: 'View $fullName\'s profile',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onProfileTap,
              child: child,
            ),
          );

    final identity = Row(
      children: [
        tappable(
          CustomCachedImage(
            imageUrl: imagePath,
            cacheKey: imageCacheKey,
            width: 34,
            height: 34,
            isCircle: true,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: tappable(
                      Text(
                        fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.textMd(
                          weight: FontWeight.w600,
                          color: theme.onSurface,
                        ),
                      ),
                    ),
                  ),
                  if (isModerator) ...[
                    const SizedBox(width: 8),
                    _ModeratorTag(colorScheme: theme),
                  ],
                  if (category.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    const Text(
                      "•",
                      style: TextStyle(color: AppColors.neutral300),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.textXs(
                          color: AppColors.primaryG500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                date,
                style: AppTextStyle.textXs(color: theme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );

    return Row(
      children: [
        Expanded(child: identity),
        if (onDelete != null || onReport != null)
          PopupMenuButton<String>(
            tooltip: 'Post options',
            padding: EdgeInsets.zero,
            icon: Icon(Icons.more_horiz, color: theme.onSurfaceVariant),
            onSelected: (action) {
              if (action == 'report') {
                onReport?.call();
                return;
              }
              showDeleteDialog(
                context: context,
                title: 'Delete post',
                message:
                    'Delete this post for everyone in the community? '
                    'Its comments and votes are deleted too.',
                onDelete: onDelete!,
              );
            },
            itemBuilder: (_) => [
              if (onReport != null)
                const PopupMenuItem(
                  value: 'report',
                  child: Row(
                    children: [
                      Icon(Icons.flag_outlined, size: 20),
                      SizedBox(width: 8),
                      Text('Report post'),
                    ],
                  ),
                ),
              if (onDelete != null)
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline, color: Colors.red, size: 20),
                      SizedBox(width: 8),
                      Text('Delete post'),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _ModeratorTag extends StatelessWidget {
  const _ModeratorTag({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        'Moderator',
        style: AppTextStyle.textXs(
          weight: FontWeight.w600,
          color: colorScheme.primary,
        ),
      ),
    );
  }
}
