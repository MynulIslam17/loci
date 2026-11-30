class MyBusinessResponseModel {
  final bool success;
  final String message;
  final List<BusinessModel> data;

  MyBusinessResponseModel({
    required this.success,
    required this.message,
    required this.data,
  });

  factory MyBusinessResponseModel.fromJson(Map<String, dynamic> json) {
    return MyBusinessResponseModel(
      success: json['success'] ?? false,
      message: json['message'] ?? '',
      data: json['data'] != null && json['data'] is List
          ? (json['data'] as List)
                .map((e) => BusinessModel.fromJson(e))
                .toList()
          : [],
    );
  }
}

class BusinessModel {
  final String id;
  final String name;
  final String? category;
  final String? description;
  final String? logo;
  final String? location;
  final List<String> photos;

  /// Owner's user id (`owner` may be populated or a bare id). Null when the
  /// response doesn't include it.
  final String? ownerId;

  BusinessModel({
    required this.id,
    required this.name,
    this.category,
    this.description,
    this.logo,
    this.location,
    this.photos = const [],
    this.ownerId,
  });

  static String? _ownerIdOf(Object? owner) {
    final Object? id = owner is Map ? (owner['_id'] ?? owner['id']) : owner;
    final String? value = id?.toString();
    return value == null || value.isEmpty ? null : value;
  }

  factory BusinessModel.fromJson(Map<String, dynamic> json) {
    return BusinessModel(
      id: json['_id'] ?? '',
      name: json['name'] ?? '',
      category: json['category'],
      description: json['description'],
      logo: json['logo'],
      location: json['location']?.toString(),
      photos: json['photos'] != null
          ? List<String>.from(json['photos'])
          : const [],
      ownerId: _ownerIdOf(json['owner']),
    );
  }

  BusinessModel copyWith({
    String? id,
    String? name,
    String? category,
    String? description,
    String? logo,
    String? location,
    List<String>? photos,
  }) {
    return BusinessModel(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      description: description ?? this.description,
      logo: logo ?? this.logo,
      location: location ?? this.location,
      photos: photos ?? this.photos,
      ownerId: ownerId,
    );
  }
}
