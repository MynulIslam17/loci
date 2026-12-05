import 'package:flutter/material.dart';
import 'package:loci/features/location/presentation/widgets/authenticated_map_image.dart';

/// Map preview widget for Explore Activity screens using [AuthenticatedMapImage].
class ExploreActivityMapPreview extends StatelessWidget {
  const ExploreActivityMapPreview({
    super.key,
    this.mapImage,
    this.latitude,
    this.longitude,
    this.locationLabel,
    this.height = 160,
    this.borderRadius = 12.0,
    this.isLoading = false,
  });

  final String? mapImage;
  final double? latitude;
  final double? longitude;
  final String? locationLabel;
  final double height;
  final double borderRadius;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return AuthenticatedMapImage(
      imageUrl: mapImage,
      latitude: latitude,
      longitude: longitude,
      locationLabel: locationLabel,
      height: height,
      borderRadius: borderRadius,
      isLoading: isLoading,
    );
  }
}

/// Whether the picked point is still the saved one, so the server's map
/// preview (drawn from the saved coordinates) matches what the form shows.
/// Missing picks count as unchanged.
bool showsSavedSpot(
  double? pickedLat,
  double? pickedLng,
  double savedLat,
  double savedLng,
) {
  if (pickedLat == null || pickedLng == null) return true;
  const double tolerance = 1e-6;
  return (pickedLat - savedLat).abs() < tolerance &&
      (pickedLng - savedLng).abs() < tolerance;
}
