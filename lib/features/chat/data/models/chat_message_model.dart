import 'package:loci/features/chat/data/models/chat_user_model.dart';

/// A single chat message, matching `GET /conversations/:id/messages` and the
/// `chat:message_received` socket payload (`{ message }`).
class ChatMessageModel {
  final String id;
  final String conversationId;
  final ChatUserModel sender;
  final String? content;
  final List<ChatAttachment> attachments;
  final List<ChatReaction> reactions;
  final bool isEdited;
  final bool isDeleted;
  final String status; // sent | delivered | read
  final String? createdAt;
  final String? editedAt;

  /// Server-enforced action windows (ISO timestamps): unsend within 15 min,
  /// edit within 24h of sending. Run countdowns off these, not device clocks.
  final String? unsendableUntil;
  final String? editableUntil;

  /// Server-computed button gates (`canUnsend` / `canEdit` in payloads);
  /// null when the payload omits them (e.g. socket acks).
  final bool? canUnsendFlag;
  final bool? canEditFlag;

  /// Populated preview of the message being replied to, when present.
  final ChatReplyPreview? replyTo;

  ChatMessageModel({
    required this.id,
    required this.conversationId,
    required this.sender,
    this.content,
    this.attachments = const [],
    this.reactions = const [],
    this.isEdited = false,
    this.isDeleted = false,
    this.status = 'sent',
    this.createdAt,
    this.editedAt,
    this.unsendableUntil,
    this.editableUntil,
    this.canUnsendFlag,
    this.canEditFlag,
    this.replyTo,
  });

  bool isMine(String myUserId) => sender.id == myUserId;

  bool get hasText => (content ?? '').trim().isNotEmpty;
  bool get hasAttachments => attachments.isNotEmpty;

  /// True while the server still accepts `unsend` (delete for everyone).
  /// Server flag when provided, narrowed by the live countdown window.
  bool get canUnsend => (canUnsendFlag ?? true) && _notExpired(unsendableUntil);

  /// True while the server still accepts edits.
  bool get canEdit => (canEditFlag ?? true) && _notExpired(editableUntil);

  /// The emoji this user reacted with, or null.
  String? myReaction(String myUserId) {
    for (final r in reactions) {
      if (r.userId == myUserId) return r.emoji;
    }
    return null;
  }

  static bool _notExpired(String? iso) {
    if (iso == null) return false;
    final until = DateTime.tryParse(iso);
    if (until == null) return false;
    return DateTime.now().toUtc().isBefore(until.toUtc());
  }

  ChatMessageModel copyWith({
    String? id,
    String? conversationId,
    String? content,
    List<ChatAttachment>? attachments,
    List<ChatReaction>? reactions,
    bool? isEdited,
    bool? isDeleted,
    String? status,
    String? createdAt,
    bool clearContent = false,
  }) {
    return ChatMessageModel(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      sender: sender,
      content: clearContent ? null : (content ?? this.content),
      attachments: clearContent ? const [] : (attachments ?? this.attachments),
      reactions: reactions ?? this.reactions,
      isEdited: isEdited ?? this.isEdited,
      isDeleted: isDeleted ?? this.isDeleted,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      editedAt: editedAt,
      unsendableUntil: unsendableUntil,
      editableUntil: editableUntil,
      canUnsendFlag: canUnsendFlag,
      canEditFlag: canEditFlag,
      replyTo: replyTo,
    );
  }

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    return ChatMessageModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      conversationId: (json['conversationId'] ?? '').toString(),
      sender: ChatUserModel.fromJson(json['sender']),
      content: json['content'],
      attachments: ChatAttachment.listFromJson(json['attachments']),
      reactions:
          (json['reactions'] as List<dynamic>?)
              ?.map((e) => ChatReaction.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      isEdited: json['isEdited'] == true,
      isDeleted: json['isDeleted'] == true,
      status: json['status'] ?? 'sent',
      createdAt: json['createdAt']?.toString(),
      editedAt: json['editedAt']?.toString(),
      unsendableUntil: json['unsendableUntil']?.toString(),
      editableUntil: json['editableUntil']?.toString(),
      canUnsendFlag: json['canUnsend'] is bool
          ? json['canUnsend'] as bool
          : null,
      canEditFlag: json['canEdit'] is bool ? json['canEdit'] as bool : null,
      replyTo: switch (json['replyTo']) {
        // Populated preview or a bare message id, depending on the endpoint.
        final Map m => ChatReplyPreview.fromJson(Map<String, dynamic>.from(m)),
        final String id when id.isNotEmpty => ChatReplyPreview(id: id),
        _ => null,
      },
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'conversationId': conversationId,
      'sender': sender.toJson(),
      if (content != null) 'content': content,
      'attachments': attachments.map((e) => e.toJson()).toList(),
      'reactions': reactions.map((e) => e.toJson()).toList(),
      'isEdited': isEdited,
      'isDeleted': isDeleted,
      'status': status,
      if (createdAt != null) 'createdAt': createdAt,
      if (editedAt != null) 'editedAt': editedAt,
      if (unsendableUntil != null) 'unsendableUntil': unsendableUntil,
      if (editableUntil != null) 'editableUntil': editableUntil,
      if (canUnsendFlag != null) 'canUnsend': canUnsendFlag,
      if (canEditFlag != null) 'canEdit': canEditFlag,
      if (replyTo != null) 'replyTo': replyTo!.toJson(),
    };
  }
}

/// Minimal quoted-message preview attached to replies.
///
/// The server populates the whole quoted message, so the preview can say
/// "Photo" or "Voice message" for a reply to an attachment.
class ChatReplyPreview {
  final String id;
  final String? content;
  final String? senderId;
  final List<ChatAttachment> attachments;

  ChatReplyPreview({
    required this.id,
    this.content,
    this.senderId,
    this.attachments = const [],
  });

  factory ChatReplyPreview.fromMessage(ChatMessageModel m) => ChatReplyPreview(
    id: m.id,
    content: m.content,
    senderId: m.sender.id,
    attachments: m.attachments,
  );

  factory ChatReplyPreview.fromJson(Map<String, dynamic> json) {
    final sender = json['sender'];
    return ChatReplyPreview(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      content: json['content']?.toString(),
      senderId: sender is Map
          ? (sender['id'] ?? sender['_id'])?.toString()
          : sender?.toString(),
      attachments: ChatAttachment.listFromJson(json['attachments']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      if (content != null) 'content': content,
      if (senderId != null) 'sender': senderId,
      if (attachments.isNotEmpty)
        'attachments': attachments.map((e) => e.toJson()).toList(),
    };
  }
}

/// Server attachment kinds (`AttachmentType` on the backend).
abstract final class AttachmentKind {
  static const image = 'image';
  static const video = 'video';
  static const audio = 'audio';
  static const document = 'document';
}

/// One file on a message, as stored by the server, or a local file that is
/// still uploading ([localPath] set, [url] empty).
class ChatAttachment {
  final String url;
  final String type; // image | video | audio | document
  final String? originalName;
  final String? filename;
  final String? mimeType;
  final int? size;

  /// On-device copy: the file being uploaded, or the one just sent (so my own
  /// photo doesn't flash while the network copy loads). May have been purged
  /// by the OS; always fall back to [url].
  final String? localPath;

  /// Voice notes: length in milliseconds, recorded on this device or sent by
  /// the server (`duration`), when known.
  final int? durationMs;

  ChatAttachment({
    required this.url,
    required this.type,
    this.originalName,
    this.filename,
    this.mimeType,
    this.size,
    this.localPath,
    this.durationMs,
  });

  bool get isImage => type == AttachmentKind.image;
  bool get isVideo => type == AttachmentKind.video;
  bool get isAudio => type == AttachmentKind.audio;
  bool get isDocument => !isImage && !isVideo && !isAudio;

  /// Name to show for a file.
  String get displayName {
    final n = originalName ?? filename;
    if (n != null && n.isNotEmpty) return n;
    final last = Uri.tryParse(url)?.pathSegments.lastOrNull;
    return (last == null || last.isEmpty) ? 'File' : last;
  }

  /// Lower-case extension without the dot, or ''.
  String get extension {
    final name = displayName;
    final dot = name.lastIndexOf('.');
    return dot == -1 ? '' : name.substring(dot + 1).toLowerCase();
  }

  ChatAttachment copyWith({
    String? localPath,
    int? durationMs,
    String? originalName,
    String? mimeType,
    int? size,
  }) => ChatAttachment(
    url: url,
    type: type,
    originalName: originalName ?? this.originalName,
    filename: filename,
    mimeType: mimeType ?? this.mimeType,
    size: size ?? this.size,
    localPath: localPath ?? this.localPath,
    durationMs: durationMs ?? this.durationMs,
  );

  static int? _positiveMs(dynamic raw) =>
      raw is num && raw.isFinite && raw > 0 ? raw.toInt() : null;

  static List<ChatAttachment> listFromJson(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => ChatAttachment.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  factory ChatAttachment.fromJson(Map<String, dynamic> json) {
    final rawType = (json['type'] ?? '').toString();
    return ChatAttachment(
      url: (json['url'] ?? '').toString(),
      // Older payloads said "file"; the server enum says "document".
      type: switch (rawType) {
        AttachmentKind.image ||
        AttachmentKind.video ||
        AttachmentKind.audio => rawType,
        _ => AttachmentKind.document,
      },
      originalName: json['originalName']?.toString(),
      filename: json['filename']?.toString(),
      mimeType: json['mimeType']?.toString(),
      size: (json['size'] as num?)?.toInt(),
      localPath: json['localPath']?.toString(),
      // `durationMs` is this app's own cache; the server calls it `duration`.
      durationMs:
          _positiveMs(json['durationMs']) ?? _positiveMs(json['duration']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'url': url,
      'type': type,
      if (originalName != null) 'originalName': originalName,
      if (filename != null) 'filename': filename,
      if (mimeType != null) 'mimeType': mimeType,
      if (size != null) 'size': size,
      if (localPath != null) 'localPath': localPath,
      if (durationMs != null) 'durationMs': durationMs,
    };
  }
}

class ChatReaction {
  final String userId;
  final String emoji;

  ChatReaction({required this.userId, required this.emoji});

  factory ChatReaction.fromJson(Map<String, dynamic> json) {
    // `user` is a bare id in list/socket payloads but may arrive populated.
    final user = json['user'];
    return ChatReaction(
      userId: user is Map
          ? (user['id'] ?? user['_id'] ?? '').toString()
          : (user ?? '').toString(),
      emoji: json['emoji'] ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {'user': userId, 'emoji': emoji};
  }
}
