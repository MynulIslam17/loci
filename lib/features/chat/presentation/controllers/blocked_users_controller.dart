import 'dart:async';

import 'package:get/get.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/auth/presentation/controllers/auth_controller.dart';
import 'package:loci/features/chat/data/models/chat_user_model.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';

/// Who I have blocked (`/blocks`), shared by the chat screen, the chat menu
/// and the Blocked users screen.
///
/// The list belongs to the signed-in account: it is reloaded when the user
/// changes, so blocks never carry across an account switch in one session.
class BlockedUsersController extends GetxController {
  BlockedUsersController(this._service);

  /// The app-wide instance, created on first use.
  static BlockedUsersController get to =>
      Get.isRegistered<BlockedUsersController>()
      ? Get.find<BlockedUsersController>()
      : Get.put(
          BlockedUsersController(Get.find<ChatService>()),
          permanent: true,
        );

  final ChatService _service;

  final RxList<ChatUserModel> blocked = <ChatUserModel>[].obs;
  final RxBool isLoading = false.obs;
  final RxnString errorMessage = RxnString();

  /// User ids with a block/unblock request in flight.
  final RxSet<String> busy = <String>{}.obs;

  String? _loadedFor;
  Future<void>? _inFlight;

  String get _myId => Get.isRegistered<AuthController>()
      ? (Get.find<AuthController>().userModel?.id ?? '')
      : '';

  bool isBlocked(String userId) => blocked.any((u) => u.id == userId);

  /// Loads once per account; [force] refetches (pull to refresh).
  Future<void> ensureLoaded({bool force = false}) {
    final me = _myId;
    if (me.isEmpty) return Future.value();
    if (_loadedFor != me) {
      blocked.clear();
      _loadedFor = null;
    }
    if (!force && _loadedFor == me) return Future.value();
    return _inFlight ??= _load(me).whenComplete(() => _inFlight = null);
  }

  Future<void> _load(String me) async {
    isLoading.value = true;
    errorMessage.value = null;
    try {
      final users = await _service.getBlockedUsers();
      if (_myId != me) return; // account switched mid-request
      blocked.assignAll(users);
      _loadedFor = me;
    } catch (e) {
      errorMessage.value = AppErrorMessages.sanitize(e);
    } finally {
      isLoading.value = false;
    }
  }

  /// Blocks [user]. Optimistic; rolled back if the server refuses.
  Future<bool> block(ChatUserModel user) async {
    if (user.id.isEmpty || busy.contains(user.id)) return false;
    busy.add(user.id);
    final already = isBlocked(user.id);
    if (!already) blocked.insert(0, user);
    try {
      await _service.blockUser(user.id);
      SnackbarService.success(
        '${user.name.isEmpty ? 'This user' : user.name} can no longer message you.',
        title: 'Blocked',
      );
      return true;
    } catch (e) {
      if (!already) blocked.removeWhere((u) => u.id == user.id);
      SnackbarService.error(AppErrorMessages.sanitize(e));
      return false;
    } finally {
      busy.remove(user.id);
    }
  }

  /// Unblocks [userId]. Optimistic; rolled back if the server refuses.
  Future<bool> unblock(String userId) async {
    if (userId.isEmpty || busy.contains(userId)) return false;
    busy.add(userId);
    final idx = blocked.indexWhere((u) => u.id == userId);
    final removed = idx == -1 ? null : blocked.removeAt(idx);
    try {
      await _service.unblockUser(userId);
      SnackbarService.success(
        '${(removed?.name ?? '').isEmpty ? 'They' : removed!.name} can message you again.',
        title: 'Unblocked',
      );
      return true;
    } catch (e) {
      if (removed != null) blocked.insert(idx, removed);
      SnackbarService.error(AppErrorMessages.sanitize(e));
      return false;
    } finally {
      busy.remove(userId);
    }
  }
}
