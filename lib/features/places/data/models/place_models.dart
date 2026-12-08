/// A single autocomplete suggestion from `GET /places/autocomplete`.
class PlacePrediction {
  const PlacePrediction({
    required this.placeId,
    required this.mainText,
    required this.secondaryText,
  });

  final String placeId;
  final String mainText;
  final String secondaryText;

  factory PlacePrediction.fromJson(Map<String, dynamic> json) {
    return PlacePrediction(
      placeId: json['placeId']?.toString() ?? '',
      mainText: json['mainText']?.toString() ?? '',
      secondaryText: json['secondaryText']?.toString() ?? '',
    );
  }
}

/// Resolved place from `GET /places/{placeId}/details`.
///
/// The location picker reads only name, address and coordinates. With
/// `?view=full` (the "Not on Loci yet" page) the rest is filled in too.
class PlaceDetails {
  const PlaceDetails({
    required this.name,
    required this.address,
    required this.lat,
    required this.lng,
    this.phone,
    this.website,
    this.typeLabel,
    this.rating,
    this.ratingCount,
    this.openNow,
    this.weekdayHours = const [],
    this.photos = const [],
    this.googleMapsUri,
    this.businessId,
  });

  final String name;
  final String address;
  final double lat;
  final double lng;
  final String? phone;
  final String? website;

  /// Google's readable type, e.g. "Car wash".
  final String? typeLabel;
  final double? rating;
  final int? ratingCount;
  final bool? openNow;

  /// One line per day, e.g. "Monday: 9:00 AM – 5:00 PM".
  final List<String> weekdayHours;
  final List<PlacePhoto> photos;
  final String? googleMapsUri;

  /// Set when the place is already a claimed Loci business.
  final String? businessId;

  static String? _text(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  factory PlaceDetails.fromJson(Map<String, dynamic> json) {
    final coords = json['coordinates'] as Map<String, dynamic>? ?? const {};
    final hours = json['openingHours'];
    final photos = json['photos'];
    return PlaceDetails(
      name: json['name']?.toString() ?? '',
      address: json['address']?.toString() ?? '',
      lat: (coords['lat'] as num?)?.toDouble() ?? 0,
      lng: (coords['lng'] as num?)?.toDouble() ?? 0,
      phone: _text(json['phone']),
      website: _text(json['website']),
      typeLabel: _text(json['primaryTypeLabel']),
      rating: (json['rating'] as num?)?.toDouble(),
      ratingCount: (json['userRatingCount'] as num?)?.toInt(),
      openNow: hours is Map ? hours['openNow'] as bool? : null,
      weekdayHours: hours is Map && hours['weekdayText'] is List
          ? [
              for (final line in hours['weekdayText'] as List)
                if (_text(line) != null) _text(line)!,
            ]
          : const [],
      photos: photos is List
          ? [
              for (final p in photos)
                if (p is Map<String, dynamic> && _text(p['url']) != null)
                  PlacePhoto.fromJson(p),
            ]
          : const [],
      googleMapsUri: _text(json['googleMapsUri']),
      businessId: json['isRegistered'] == true
          ? _text(json['businessId'])
          : null,
    );
  }
}

/// A Google photo for a place: a short-lived link served through the backend,
/// shown with its authors' names (Google requires the attribution).
class PlacePhoto {
  const PlacePhoto({required this.url, this.attributions = const []});

  final String url;
  final List<String> attributions;

  factory PlacePhoto.fromJson(Map<String, dynamic> json) {
    final attr = json['attributions'];
    return PlacePhoto(
      url: json['url'].toString(),
      attributions: attr is List
          ? [
              for (final a in attr)
                if (a is Map && (a['displayName']?.toString() ?? '').isNotEmpty)
                  a['displayName'].toString(),
            ]
          : const [],
    );
  }
}
