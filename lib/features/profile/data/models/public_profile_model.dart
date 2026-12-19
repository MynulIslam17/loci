/// What the app shows about another member.
///
/// `GET /users/:id` returns far more than this (email, phone, birthday...).
/// Only these public fields are read, so nothing private is ever kept in
/// memory or shown, whatever the server sends.
class PublicProfileModel {
  final String id;
  final String name;
  final String avatar;
  final String about;
  final String company;
  final DateTime? memberSince;

  /// False for suspended, banned or closed accounts.
  final bool isActive;

  const PublicProfileModel({
    required this.id,
    required this.name,
    this.avatar = '',
    this.about = '',
    this.company = '',
    this.memberSince,
    this.isActive = true,
  });

  factory PublicProfileModel.fromJson(Map<String, dynamic> json) {
    String text(Object? v) => (v ?? '').toString().trim();
    final status = text(json['status']).toLowerCase();
    final erased = json['accountErasedAt'] != null;
    return PublicProfileModel(
      id: text(json['id'] ?? json['_id']),
      name: erased ? '' : text(json['name']),
      avatar: erased ? '' : text(json['avatar']),
      about: erased ? '' : text(json['about']),
      company: erased ? '' : text(json['company']),
      memberSince: DateTime.tryParse(text(json['createdAt']))?.toLocal(),
      isActive: !erased && (status.isEmpty || status == 'active'),
    );
  }
}
