import 'package:get/get.dart';
import 'package:loci/features/community/data/community_api_exception.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/all_community_controller.dart';

/// UI → [JoinCommunityController] → [CommunityService] → repository → API.
class JoinCommunityController extends GetxController {
  JoinCommunityController(this._service);

  final CommunityService _service;

  final joiningId = RxnString();
  final errorMessage = RxnString();
  final successMessage = RxnString();

  bool isJoining(String id) => joiningId.value == id;

  Future<bool> joinCommunity({required String joinId}) async {
    joiningId.value = joinId;
    errorMessage.value = null;
    successMessage.value = null;

    try {
      successMessage.value = await _service.joinCommunity(qrCode: joinId);
      if (Get.isRegistered<AllCommunityController>()) {
        await Get.find<AllCommunityController>().refreshCommunities();
      }
      return true;
    } catch (e) {
      if (CommunityApiException.codeOf(e) == CommunityErrorCode.alreadyJoined) {
        // Already in: same end state as a join, so show it as one.
        successMessage.value = "You're already a member of this community.";
        if (Get.isRegistered<AllCommunityController>()) {
          await Get.find<AllCommunityController>().refreshCommunities();
        }
        return true;
      }
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
      return false;
    } finally {
      joiningId.value = null;
    }
  }
}
