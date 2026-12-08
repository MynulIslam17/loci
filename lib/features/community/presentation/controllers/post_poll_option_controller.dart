import 'package:get/get.dart';
import 'package:loci/features/community/data/community_api_exception.dart';
import 'package:loci/features/community/domain/services/community_service.dart';

class PostPollOptionController extends GetxController {
  PostPollOptionController(this._service);

  final CommunityService _service;

  final isLoading = false.obs;
  final errorMessage = RxnString();

  /// Backend error code of the last failure (e.g. `DUPLICATE_POLL_OPTION`).
  final errorCode = RxnString();

  Future<PollOptionUpdate?> addPollOption({
    required String announcementId,
    required String question,
    String? imageUrl,
    String? businessId,
    String? placeId,
  }) async {
    if (question.trim().isEmpty) return null;

    isLoading.value = true;
    errorMessage.value = null;
    errorCode.value = null;

    try {
      return await _service.addPollOption(
        announcementId: announcementId,
        text: question.trim(),
        imageUrl: imageUrl,
        businessId: businessId,
        placeId: placeId,
      );
    } catch (e) {
      errorMessage.value = e.toString().replaceFirst('Exception: ', '');
      errorCode.value = CommunityApiException.codeOf(e);
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  void reset() {
    isLoading.value = false;
    errorMessage.value = null;
    errorCode.value = null;
  }
}
