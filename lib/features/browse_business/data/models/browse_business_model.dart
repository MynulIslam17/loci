import 'package:loci/features/browse_business/data/models/owner_model.dart';

class BrowseBusinessModel {
  final String id;
  final String name;
  final String category;
  final String description;
  final String location;
  final String phone;
  final String website;
  final String logo;

  final List<String> photos;

  final double rating;
  final int reviewCount;

  final bool isActive;

  final String createdAt;
  final String updatedAt;

  final bool isSaved;

  final OwnerModel? owner;

  /// Google place id for a mention-search result that isn't on Loci yet
  /// ([id] is empty then). Null for businesses registered on Loci.
  final String? placeId;

  /// False for a Google place that isn't on Loci yet.
  final bool isRegistered;

  BrowseBusinessModel({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.location,
    required this.phone,
    required this.website,
    required this.logo,
    required this.photos,
    required this.rating,
    required this.reviewCount,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
    this.isSaved = false,
    this.owner,
    this.placeId,
    this.isRegistered = true,
  });

  /// One result of `GET /businesses/mention-search`: a Loci business
  /// (`businessId`) or a Google place not on Loci yet (`placeId`).
  factory BrowseBusinessModel.fromMentionSearch(Map<String, dynamic> json) {
    String str(Object? v) => v is String ? v : '';
    final businessId = str(json['businessId']);
    final placeId = str(json['placeId']);
    return BrowseBusinessModel(
      id: businessId,
      name: str(json['name']),
      category: str(json['category']),
      description: '',
      location: str(json['location']),
      phone: '',
      website: '',
      logo: str(json['logo']),
      photos: const [],
      rating: 0,
      reviewCount: 0,
      isActive: true,
      createdAt: '',
      updatedAt: '',
      placeId: placeId.isEmpty ? null : placeId,
      isRegistered: json['isRegistered'] is bool
          ? json['isRegistered'] as bool
          : businessId.isNotEmpty,
    );
  }

  factory BrowseBusinessModel.fromJson(Map<String, dynamic> json) {
    return BrowseBusinessModel(
      id: json['_id'] ?? '',
      name: json['name'] ?? '',
      category: json['category'] ?? '',
      description: json['description'] ?? '',
      location: json['location'] ?? '',
      phone: json['phone'] ?? '',
      website: json['website'] ?? '',
      logo: json['logo'] ?? '',
      photos: json['photos'] != null ? List<String>.from(json['photos']) : [],
      rating: (json['rating'] ?? 0).toDouble(),
      reviewCount: json['reviewCount'] ?? 0,
      isActive: json['isActive'] ?? false,
      createdAt: json['createdAt'] ?? '',
      updatedAt: json['updatedAt'] ?? '',
      isSaved: json['isSaved'] ?? false,
      owner: json['owner'] != null ? OwnerModel.fromJson(json['owner']) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      '_id': id,
      'name': name,
      'category': category,
      'description': description,
      'location': location,
      'phone': phone,
      'website': website,
      'logo': logo,
      'photos': photos,
      'rating': rating,
      'reviewCount': reviewCount,
      'isActive': isActive,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      'isSaved': isSaved,
      'owner': owner?.toJson(),
    };
  }
}
