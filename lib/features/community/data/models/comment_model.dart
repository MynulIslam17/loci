import 'package:loci/shared/models/pagination_model.dart';

class CommentModel {
  final String id;
  final String content;
  final String createdAt;
  final CommentAuthor author;

  CommentModel({
    required this.id,
    required this.content,
    required this.createdAt,
    required this.author,
  });

  /// Tolerates missing or malformed fields: a comment from a deleted user,
  /// or one without an avatar, must not break the whole list.
  factory CommentModel.fromJson(Map<String, dynamic> json) => CommentModel(
    id: _string(json['_id'] ?? json['id']),
    content: _string(json['content'] ?? json['text']),
    createdAt: _string(json['createdAt']),
    author: CommentAuthor.fromJson(json['user'] ?? json['author']),
  );

  /// Null when [json] isn't a comment object at all.
  static CommentModel? tryParse(Object? json) {
    if (json is! Map) return null;
    try {
      return CommentModel.fromJson(Map<String, dynamic>.from(json));
    } catch (_) {
      return null;
    }
  }
}

class CommentAuthor {
  /// Shown when the commenter's account is gone or has no name.
  static const String unknownName = 'Loci user';

  final String id;
  final String name;
  final String avatar;

  CommentAuthor({required this.id, required this.name, required this.avatar});

  /// Accepts a populated user object, a bare user id, or nothing.
  factory CommentAuthor.fromJson(Object? json) {
    if (json is String) {
      return CommentAuthor(id: json, name: unknownName, avatar: '');
    }
    if (json is! Map) {
      return CommentAuthor(id: '', name: unknownName, avatar: '');
    }
    final name = _string(json['name']).trim();
    return CommentAuthor(
      id: _string(json['_id'] ?? json['id']),
      name: name.isEmpty ? unknownName : name,
      avatar: _string(json['avatar']),
    );
  }
}

class CommentResponse {
  final List<CommentModel> comments;
  final PaginationMeta meta;

  CommentResponse({required this.comments, required this.meta});

  factory CommentResponse.fromJson(Map<String, dynamic> json) {
    final data = json['data'];
    final meta = json['meta'];
    return CommentResponse(
      // Skip entries that aren't comment objects instead of failing the page.
      comments: data is List
          ? data.map(CommentModel.tryParse).whereType<CommentModel>().toList()
          : const [],
      meta: meta is Map<String, dynamic>
          ? PaginationMeta.fromJson(meta)
          : PaginationMeta.fromJson(const {}),
    );
  }
}

String _string(Object? value) => value == null ? '' : value.toString();
