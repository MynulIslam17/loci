import 'package:get/get.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/profile/domain/services/profile_service.dart';

/// Why the user is leaving (optional): the values `POST /users/me/delete`
/// accepts as `reason`.
enum DeletionReason {
  notUsing('not_using', "I don't use Loci anymore"),
  privacy('privacy_concerns', 'Privacy concerns'),
  tooComplex('too_complex', 'Too hard to use'),
  alternative('found_alternative', 'I found another app'),
  temporary('temporary_account', 'It was a temporary account'),
  other('other', 'Something else');

  const DeletionReason(this.value, this.label);
  final String value;
  final String label;
}

/// Account deletion, as the backend runs it:
/// 1. `POST /users/me/delete` emails a 6-digit code ([sendCode]).
/// 2. `POST /users/me/delete/confirm` with the code ([confirm]) schedules the
///    deletion in 30 days and signs the account out everywhere.
/// 3. Signing in again within those 30 days cancels it.
class DeleteAccountController extends GetxController {
  DeleteAccountController(this._service, this._auth);

  final ProfileService _service;
  final AuthController _auth;

  final RxBool _isLoading = false.obs;
  bool get isLoading => _isLoading.value;

  final Rxn<DeletionReason> reason = Rxn<DeletionReason>();

  /// Set once the code has been sent: the screen then asks for it.
  final Rxn<AccountDeletionRequest> request = Rxn<AccountDeletionRequest>();
  bool get codeSent => request.value != null;

  Future<void> sendCode({String? feedback}) async {
    if (_isLoading.value) return;
    _isLoading.value = true;
    try {
      request.value = await _service.requestAccountDeletion(
        reason: reason.value?.value,
        feedback: feedback,
      );
    } catch (e) {
      SnackbarService.error(_message(e));
    } finally {
      _isLoading.value = false;
    }
  }

  Future<void> confirm(String code) async {
    if (_isLoading.value) return;
    _isLoading.value = true;
    try {
      final date = await _service.confirmAccountDeletion(code.trim());
      // The backend has already ended every session; logout() clears this
      // device and goes to login (offAll), which closes this screen.
      await _auth.logout(showLoader: false);
      SnackbarService.success(
        date == null
            ? 'Your account will be deleted in 30 days. Sign in again before then to cancel.'
            : 'Your account will be deleted on ${_formatDate(date)}. '
                  'Sign in again before then to cancel.',
      );
    } catch (e) {
      SnackbarService.error(_message(e));
      _isLoading.value = false;
    }
  }

  /// Back to the first step, e.g. to send a new code.
  void startOver() => request.value = null;

  static String _message(Object e) =>
      e.toString().replaceFirst('Exception: ', '');

  static String _formatDate(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }
}
