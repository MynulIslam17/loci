import 'package:get/get.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/chat/data/models/chat_user_model.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';
import 'package:loci/features/chat/presentation/controllers/blocked_users_controller.dart';
import 'package:loci/features/chat/presentation/controllers/chat_list_controller.dart';
import 'package:loci/features/chat/presentation/controllers/new_chat_controller.dart';
import 'package:loci/features/profile/data/models/public_profile_model.dart';
import 'package:loci/features/profile/data/repositories/public_profile_repository.dart';
import 'package:loci/routes/app_routes.dart';

/// Backs another member's profile page.
///
/// Opens instantly with the name and photo the caller already had (post,
/// comment, chat), shows a cached copy from an earlier visit, then refreshes
/// it from the server in the background.
class UserProfileController extends GetxController {
  UserProfileController({
    required this.userId,
    String name = '',
    String avatar = '',
    this.openedFromChat = false,
    PublicProfileRepository? repository,
  }) : _repository =
           repository ?? PublicProfileRepository(Get.find<NetworkCaller>()),
       profile = Rx<PublicProfileModel>(
         _cache[userId] ??
             PublicProfileModel(id: userId, name: name, avatar: avatar),
       );

  /// Profiles seen this session, so reopening one never flashes a loader.
  static final Map<String, PublicProfileModel> _cache = {};

  final String userId;

  /// Opened from this person's chat: "Message" just goes back to it.
  final bool openedFromChat;

  final PublicProfileRepository _repository;

  final Rx<PublicProfileModel> profile;
  final RxBool isLoading = false.obs;
  final RxBool notFound = false.obs;
  final RxnString errorMessage = RxnString();
  final RxBool openingChat = false.obs;

  BlockedUsersController get blocks => BlockedUsersController.to;

  NewChatController? get _connections => Get.isRegistered<NewChatController>()
      ? Get.find<NewChatController>()
      : null;

  ChatListController? get _chats => Get.isRegistered<ChatListController>()
      ? Get.find<ChatListController>()
      : null;

  /// True once a full copy has arrived (now or on an earlier visit).
  bool get hasDetails => _cache.containsKey(userId);

  ChatUserModel get asChatUser => ChatUserModel(
    id: userId,
    name: profile.value.name,
    avatar: profile.value.avatar.isEmpty ? null : profile.value.avatar,
  );

  String get firstName {
    final name = profile.value.name.trim();
    if (name.isEmpty) return 'this member';
    return name.split(RegExp(r'\s+')).first;
  }

  /// Reactive: read inside Obx. Only connections can message each other;
  /// an existing chat with them counts too.
  bool get isConnected {
    final viaConnections =
        _connections?.connections.any(
          (c) => c.userId == userId || (c.userId.isEmpty && c.id == userId),
        ) ??
        false;
    if (viaConnections) return true;
    return _chats?.conversations.any((c) => c.otherParticipant?.id == userId) ??
        false;
  }

  @override
  void onInit() {
    super.onInit();
    load();
    _connections?.ensureLoaded();
    blocks.ensureLoaded();
  }

  Future<void> load() async {
    if (isLoading.value) return;
    isLoading.value = true;
    errorMessage.value = null;
    try {
      final fresh = await _repository.getProfile(userId);
      _cache[userId] = fresh;
      profile.value = fresh;
      notFound.value = false;
    } on ProfileNotFoundException {
      _cache.remove(userId);
      notFound.value = true;
    } catch (e) {
      // A cached or partial profile is still worth showing.
      errorMessage.value = AppErrorMessages.sanitize(e);
    } finally {
      isLoading.value = false;
    }
  }

  /// Opens (or creates) the direct chat with this member.
  Future<void> message() async {
    if (openedFromChat) {
      Get.back();
      return;
    }
    if (openingChat.value) return;

    // A chat already in the list opens at once, with no round trip.
    final existing = _chats?.conversations.firstWhereOrNull(
      (c) => c.otherParticipant?.id == userId,
    );
    if (existing != null) {
      _openChat(existing.id);
      return;
    }

    openingChat.value = true;
    try {
      final conversation = await Get.find<ChatService>().createConversation(
        userId,
      );
      _openChat(conversation.id);
    } catch (e) {
      SnackbarService.error(AppErrorMessages.sanitize(e));
    } finally {
      openingChat.value = false;
    }
  }

  void _openChat(String conversationId) {
    _chats?.clearUnread(conversationId);
    Get.toNamed(
      AppRoutes.message,
      arguments: {
        'conversationId': conversationId,
        'otherId': userId,
        'otherName': profile.value.name,
        'otherAvatar': profile.value.avatar.isEmpty
            ? null
            : profile.value.avatar,
      },
    );
  }

  /// Test hook: forget every cached profile.
  static void clearCache() => _cache.clear();
}
