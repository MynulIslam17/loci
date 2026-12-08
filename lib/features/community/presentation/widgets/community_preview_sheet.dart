import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/time_parser.dart';
import 'package:loci/features/community/data/models/community_preview.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/shared/widgets/business_avatar.dart';

/// Discover → tap a community: its business, description, member count and
/// a few recent posts (`GET /communities/:id/preview`), with Join.
class CommunityPreviewSheet extends StatefulWidget {
  const CommunityPreviewSheet({
    super.key,
    required this.communityId,
    required this.fallbackName,
    required this.fallbackDescription,
    required this.fallbackImage,
    required this.onJoin,
  });

  final String communityId;
  final String fallbackName;
  final String fallbackDescription;
  final String fallbackImage;

  /// Joins with the community's QR code; true once joined.
  final Future<bool> Function() onJoin;

  static Future<void> show(
    BuildContext context, {
    required String communityId,
    required String name,
    required String description,
    required String image,
    required Future<bool> Function() onJoin,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => CommunityPreviewSheet(
        communityId: communityId,
        fallbackName: name,
        fallbackDescription: description,
        fallbackImage: image,
        onJoin: onJoin,
      ),
    );
  }

  @override
  State<CommunityPreviewSheet> createState() => _CommunityPreviewSheetState();
}

class _CommunityPreviewSheetState extends State<CommunityPreviewSheet> {
  late final Future<CommunityPreview> _preview = Get.find<CommunityService>()
      .getCommunityPreview(widget.communityId);
  final _joining = false.obs;

  Future<void> _join() async {
    if (_joining.value) return;
    _joining.value = true;
    final ok = await widget.onJoin();
    if (!mounted) return;
    _joining.value = false;
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return FutureBuilder<CommunityPreview>(
      future: _preview,
      builder: (context, snap) {
        final p = snap.data;
        final name = (p?.name.isNotEmpty ?? false)
            ? p!.name
            : widget.fallbackName;
        final description = (p?.description.isNotEmpty ?? false)
            ? p!.description
            : widget.fallbackDescription;
        final image = (p?.image.isNotEmpty ?? false)
            ? p!.image
            : widget.fallbackImage;
        final loading = snap.connectionState != ConnectionState.done;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  BusinessAvatar(imageUrl: image, size: 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: AppTextStyle.textLg(
                            weight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                        if (p != null && p.businessName.isNotEmpty)
                          Text(
                            [
                              p.businessName,
                              if (p.businessCategory.isNotEmpty)
                                p.businessCategory,
                            ].join(' · '),
                            style: AppTextStyle.textSm(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        if (p != null)
                          Text(
                            // The owner isn't counted in memberCount.
                            'Owner + ${p.memberCount} '
                            '${p.memberCount == 1 ? 'member' : 'members'}',
                            style: AppTextStyle.textXs(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (description.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  description,
                  style: AppTextStyle.textSm(color: colors.onSurface),
                ),
              ],
              const SizedBox(height: 18),
              Text(
                'Recent posts',
                style: AppTextStyle.textSm(
                  weight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              if (loading)
                const LinearProgressIndicator(minHeight: 2)
              else if (snap.hasError)
                Text(
                  "Couldn't load recent posts.",
                  style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
                )
              else if (p!.recentPosts.isEmpty)
                Text(
                  'No posts yet.',
                  style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
                )
              else
                for (final post in p.recentPosts) _PostRow(post: post),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: p?.isMember ?? false
                    ? OutlinedButton(
                        onPressed: null,
                        child: Text(
                          p!.role == 'owner' ? 'Your community' : 'Joined',
                        ),
                      )
                    : Obx(
                        () => FilledButton(
                          onPressed: _joining.value ? null : _join,
                          child: _joining.value
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Join community'),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PostRow extends StatelessWidget {
  const _PostRow({required this.post});

  final CommunityPreviewPost post;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final type = post.type.isEmpty
        ? ''
        : post.type == 'question'
        ? 'Poll'
        : '${post.type[0].toUpperCase()}${post.type.substring(1)}';
    final when = post.createdAt == null
        ? ''
        : formatRelativeTime(post.createdAt!.toUtc().toIso8601String());
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [type, when].where((s) => s.isNotEmpty).join(' · '),
            style: AppTextStyle.textXs(
              color: colors.primary,
              weight: FontWeight.w600,
            ),
          ),
          if (post.text.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              post.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.textSm(color: colors.onSurface),
            ),
          ],
        ],
      ),
    );
  }
}
