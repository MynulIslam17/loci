import 'package:loci/core/constants/app_url.dart';
import 'package:loci/core/network/network_caller.dart';

/// Chat data layer: remote HTTP via [NetworkCaller].
class ChatRepository {
  final NetworkCaller _network;

  ChatRepository(this._network);

  /// Page-based pagination: `GET /conversations?page=&limit=` (meta carries
  /// `hasNextPage`).
  Future<Map<String, dynamic>> getConversations({
    int page = 1,
    int limit = 20,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.conversations,
      queryParams: {'page': '$page', 'limit': '$limit'},
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load chats');
    }
    return res.body!;
  }

  /// `POST /messages/delivered` — tells the server this device received its
  /// queued messages (app launch / push handler). Idempotent and cheap;
  /// without it senders don't get their second tick while the app is closed.
  Future<void> notifyDelivered() async {
    final res = await _network.postRequest(
      url: AppUrl.messagesDelivered,
      body: const {},
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to report delivery');
    }
  }

  /// `POST /conversations/:id/read` — marks the whole conversation read.
  Future<void> markConversationRead(String conversationId) async {
    final res = await _network.postRequest(
      url: AppUrl.conversationRead(conversationId),
      body: const {},
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to mark as read');
    }
  }

  /// `DELETE /messages/:id` — unsend (delete for everyone).
  Future<void> unsendMessage(String messageId) async {
    final res = await _network.deleteRequest(
      url: AppUrl.editMessage(messageId),
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to unsend message');
    }
  }

  /// `DELETE /messages/:id/me` — hide the message only for this user.
  Future<void> deleteMessageForMe(String messageId) async {
    final res = await _network.deleteRequest(
      url: AppUrl.deleteMessageForMe(messageId),
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to delete message');
    }
  }

  /// `POST /messages/:id/reactions` — add or replace my reaction.
  Future<void> reactToMessage(String messageId, String emoji) async {
    final res = await _network.postRequest(
      url: AppUrl.messageReactions(messageId),
      body: {'emoji': emoji},
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to react');
    }
  }

  /// `DELETE /messages/:id/reactions` — remove my reaction.
  Future<void> removeReaction(String messageId) async {
    final res = await _network.deleteRequest(
      url: AppUrl.messageReactions(messageId),
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to remove reaction');
    }
  }

  /// `POST /conversations` — idempotent: reuses the existing direct thread
  /// with [participantId] or creates a new one.
  Future<Map<String, dynamic>> createConversation(String participantId) async {
    final res = await _network.postRequest(
      url: AppUrl.conversations,
      body: {'participantId': participantId},
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to start conversation');
    }
    return res.body!;
  }

  /// Cursor-paginated history. Pass [before] (a message id / cursor from the
  /// previous page's meta) to fetch older messages.
  Future<Map<String, dynamic>> getMessages(
    String conversationId, {
    int limit = 30,
    String? before,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.conversationMessages(conversationId),
      queryParams: {
        'limit': '$limit',
        if (before != null && before.isNotEmpty) 'before': before,
      },
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load messages');
    }
    return res.body!;
  }

  Future<void> deleteConversation(String conversationId) async {
    final res = await _network.deleteRequest(
      url: AppUrl.conversationById(conversationId),
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to delete conversation');
    }
  }

  /// `POST /conversations/:id/messages` as multipart: attachments (field
  /// `attachments`, up to 10) with optional text. [tempId] makes a retry
  /// idempotent server-side, so re-sending after a lost response never
  /// creates a second message or re-uploads to storage.
  Future<Map<String, dynamic>> sendMessageWithAttachments(
    String conversationId, {
    required List<UploadPart> parts,
    String? content,
    String? replyTo,
    String? tempId,
    void Function(double progress)? onProgress,
    Future<void>? abortTrigger,
    Duration? responseTimeout,
  }) async {
    final res = await _network.uploadMultipart(
      url: AppUrl.conversationMessages(conversationId),
      parts: parts,
      fields: {
        if (content != null && content.trim().isNotEmpty) 'content': content,
        if (replyTo != null && replyTo.isNotEmpty) 'replyTo': replyTo,
        if (tempId != null && tempId.isNotEmpty) 'tempId': tempId,
      },
      onProgress: onProgress,
      abortTrigger: abortTrigger,
      responseTimeout: responseTimeout ?? const Duration(minutes: 3),
    );
    if (res.statusCode == NetworkCaller.uploadCancelledStatusCode) {
      throw const UploadCancelledException();
    }
    if (!res.isSuccess || res.body == null) {
      throw ChatRequestException(
        res.errorMessage ?? 'Failed to send attachment',
        statusCode: res.statusCode,
        code: res.errorCode,
      );
    }
    return res.body!;
  }

  /// `GET /blocks` — users I have blocked (paginated, `blocked` populated).
  Future<Map<String, dynamic>> getBlockedUsers({
    int page = 1,
    int limit = 100,
  }) async {
    final res = await _network.getRequest(
      url: AppUrl.blocks,
      queryParams: {'page': '$page', 'limit': '$limit'},
    );
    if (!res.isSuccess || res.body == null) {
      throw Exception(res.errorMessage ?? 'Failed to load blocked users');
    }
    return res.body!;
  }

  /// `POST /blocks/:userId`. 409 means already blocked, which is the outcome
  /// the caller wanted, so it counts as success.
  Future<void> blockUser(String userId) async {
    final res = await _network.postRequest(
      url: AppUrl.blockUser(userId),
      body: const {},
    );
    if (!res.isSuccess && res.statusCode != 409) {
      throw Exception(res.errorMessage ?? 'Failed to block user');
    }
  }

  /// `DELETE /blocks/:userId`. 404 means not blocked: already the goal.
  Future<void> unblockUser(String userId) async {
    final res = await _network.deleteRequest(url: AppUrl.blockUser(userId));
    if (!res.isSuccess && res.statusCode != 404) {
      throw Exception(res.errorMessage ?? 'Failed to unblock user');
    }
  }

  /// `POST /reports` — report a user or a message to moderators.
  Future<void> submitReport({
    String? reportedUser,
    String? reportedMessage,
    required String reason,
    String? description,
  }) async {
    final res = await _network.postRequest(
      url: AppUrl.reports,
      body: {
        'reportedUser': ?reportedUser,
        'reportedMessage': ?reportedMessage,
        'reason': reason,
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
      },
    );
    if (!res.isSuccess) {
      throw Exception(res.errorMessage ?? 'Failed to submit report');
    }
  }
}

/// The user cancelled an attachment upload.
class UploadCancelledException implements Exception {
  const UploadCancelledException();
  @override
  String toString() => 'Upload cancelled';
}

/// A chat request the server answered with an error. [statusCode] tells a
/// refusal (4xx: do not auto-retry) from a network failure (<= 0 or 5xx).
class ChatRequestException implements Exception {
  const ChatRequestException(
    this.message, {
    required this.statusCode,
    this.code,
  });
  final String message;
  final int statusCode;

  /// Machine-readable code from the error envelope, when the server sends one.
  final String? code;

  /// The server refused the file's format (e.g. it doesn't take m4a yet).
  /// Matches the planned `UNSUPPORTED_FILE_TYPE` code, a 415, or today's
  /// upload filter answer: 400 "File type audio/mp4 is not allowed".
  /// The whole file was sent but the server never answered.
  bool get isNoAnswer => statusCode == NetworkCaller.uploadNoAnswerStatusCode;

  bool get isUnsupportedFileType {
    if (code == 'UNSUPPORTED_FILE_TYPE' || statusCode == 415) return true;
    return statusCode == 400 &&
        RegExp(
          r'file type .* not allowed|unsupported (file|media)',
          caseSensitive: false,
        ).hasMatch(message);
  }

  /// A 4xx answer that will be the same next time (blocked, too large,
  /// invalid). Not 401 (session being refreshed), 408 (timeout) or 429 (rate
  /// limited): those pass, so the send retries.
  bool get isRefusal =>
      statusCode >= 400 &&
      statusCode < 500 &&
      statusCode != 401 &&
      statusCode != 408 &&
      statusCode != 429;

  @override
  String toString() => message;
}
