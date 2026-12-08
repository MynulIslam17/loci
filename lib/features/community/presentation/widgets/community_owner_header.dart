import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/member_parse.dart';
import 'package:loci/features/community/presentation/controllers/my_community_controller.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/community/presentation/widgets/community_header_error.dart';
import 'package:loci/features/community/presentation/widgets/community_header_action_card.dart';
import 'package:loci/features/community/presentation/widgets/community_header_identity.dart';
import 'package:loci/features/community/presentation/widgets/community_owner_header_shimmer.dart';
import 'package:loci/features/community/presentation/widgets/community_ui_constants.dart';
import 'package:loci/routes/app_routes.dart';
import 'package:loci/shared/widgets/custom_button.dart';
import 'package:loci/shared/widgets/qrcode_maker.dart';
import 'package:loci/features/community/domain/community_qr_code.dart';

class CommunityOwnerHeader extends StatelessWidget {
  const CommunityOwnerHeader({super.key, this.appBarTitle});

  final String? appBarTitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final controller = Get.find<MyCommunityController>();

    return Obx(() {
      if (controller.isLoading.value && controller.community.value == null) {
        return const CommunityOwnerHeaderShimmer(showIdentity: true);
      }

      if (controller.showLoadError) {
        return Padding(
          padding: const EdgeInsets.only(bottom: CommunityUi.sectionSpacing),
          child: CommunityHeaderError(
            message: controller.errorMessage.value!,
            onRetry: controller.retry,
          ),
        );
      }

      final community = controller.community.value;
      final communityId = community?.id ?? '';
      final communityName = community?.name ?? 'Community';
      final rawMemberCount = community?.memberCount ?? 0;
      final memberCount = formatMembers(rawMemberCount);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.isRefreshing.value)
            LinearProgressIndicator(
              minHeight: 2,
              color: colorScheme.primary,
              backgroundColor: colorScheme.surfaceContainerHighest,
            ),
          CommunityHeaderIdentity(
            community: community,
            appBarTitle: appBarTitle,
          ),
          Row(
            children: [
              Expanded(
                child: CommunityHeaderActionCard(
                  icon: Icons.group_outlined,
                  label: memberNoun(rawMemberCount),
                  value: memberCount,
                  onTap: communityId.isEmpty
                      ? null
                      : () => Get.toNamed(
                          AppRoutes.communityMemberScreen,
                          arguments: {'communityId': communityId},
                        ),
                ),
              ),
              const SizedBox(width: CommunityUi.sectionSpacing),
              Expanded(
                child: CommunityHeaderActionCard(
                  icon: Icons.qr_code_2_rounded,
                  label: 'Join QR code',
                  onTap: () {
                    final qrCode = community?.qrCode.trim() ?? '';
                    if (qrCode.isEmpty) {
                      SnackbarService.error(
                        "This community's QR code isn't available yet. "
                        'Pull down to refresh and try again.',
                      );
                      return;
                    }
                    CustomQrCode.show(
                      context,
                      data: communityJoinUrl(qrCode),
                      title: communityName,
                      subtitle: 'Scan this QR code to join $communityName',
                      appName: 'Loci',
                      shareText:
                          'Join $communityName on Loci — open the Loci app '
                          'and scan this QR code.',
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: CommunityUi.sectionSpacing),
          CustomButton(
            onPressed: communityId.isEmpty
                ? null
                : () => Get.toNamed(
                    AppRoutes.createAnnouncement,
                    arguments: {
                      'communityId': communityId,
                      'postAsBusiness': true,
                    },
                  ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add, color: colorScheme.onPrimary, size: 22),
                const SizedBox(width: 6),
                Text(
                  'Announcement',
                  style: AppTextStyle.textMd(
                    weight: FontWeight.w600,
                    color: colorScheme.onPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    });
  }
}
