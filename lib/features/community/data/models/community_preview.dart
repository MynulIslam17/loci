/// `GET /communities/:id/preview` — what a non-member sees before joining.
class CommunityPreview {
  const CommunityPreview({
    required this.id,
    required this.name,
    required this.description,
    required this.image,
    required this.businessName,
    required this.businessLogo,
    required this.businessCategory,
    required this.memberCount,
    required this.role,
    required this.qrCode,
    required this.recentPosts,
  });

  final String id;
  final String name;
  final String description;
  final String image;
  final String businessName;
  final String businessLogo;
  final String businessCategory;

  /// Members, not counting the owner.
  final int memberCount;

  /// `owner` / `member` when the viewer already belongs, else null.
  final String? role;

  /// Joins via `POST /communities/join {qrCode}`.
  final String qrCode;
  final List<CommunityPreviewPost> recentPosts;

  bool get isMember => role != null && role!.isNotEmpty;

  factory CommunityPreview.fromJson(Map<String, dynamic> json) {
    String str(Object? v) => v is String ? v : '';
    final business = json['business'];
    final b = business is Map ? business : const {};
    final posts = json['recentPosts'];
    final role = str(json['role']);
    return CommunityPreview(
      id: str(json['id']).isNotEmpty ? str(json['id']) : str(json['_id']),
      name: str(json['name']),
      description: str(json['description']),
      image: str(json['image']),
      businessName: str(b['name']),
      businessLogo: str(b['logo']),
      businessCategory: str(b['category']),
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 0,
      role: role.isEmpty ? null : role,
      qrCode: str(json['qrCode']),
      recentPosts: [
        if (posts is List)
          for (final p in posts)
            if (p is Map<String, dynamic>) CommunityPreviewPost.fromJson(p),
      ],
    );
  }
}

class CommunityPreviewPost {
  const CommunityPreviewPost({
    required this.type,
    required this.text,
    required this.createdAt,
  });

  final String type;
  final String text;
  final DateTime? createdAt;

  factory CommunityPreviewPost.fromJson(Map<String, dynamic> json) {
    String str(Object? v) => v is String ? v : '';
    final text = [
      json['details'],
      json['description'],
      json['question'],
      json['title'],
      json['text'],
    ].map(str).firstWhere((s) => s.trim().isNotEmpty, orElse: () => '');
    return CommunityPreviewPost(
      type: str(json['type']),
      text: text.trim(),
      createdAt: DateTime.tryParse(str(json['createdAt']))?.toLocal(),
    );
  }
}
