import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/places/data/models/place_models.dart';
import 'package:loci/features/places/domain/services/places_service.dart';
import 'package:loci/routes/app_routes.dart';
import 'package:loci/shared/models/post_card_view_model.dart';
import 'package:loci/shared/widgets/business_avatar.dart';
import 'package:loci/shared/widgets/custom_appbar.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

/// Where a poll option leads: the Loci business profile when the business is
/// registered, else [PlaceProfileScreen] built from Google Maps data.
abstract final class PollOptionNavigation {
  static void open(PostPollOption option) {
    final businessId = option.businessId;
    if (businessId != null) {
      Get.toNamed(
        AppRoutes.businessProfile,
        arguments: {'businessId': businessId},
      );
      return;
    }
    final placeId = option.placeId;
    if (placeId != null) {
      Get.to(
        () => PlaceProfileScreen(
          placeId: placeId,
          name: option.text,
          logo: option.image,
        ),
      );
    }
  }
}

/// Profile page for a business that isn't on Loci yet, from Google Maps
/// data (`GET /places/:placeId/details`: name, address, coordinates).
/// Google's photos, hours and reviews open in Google Maps; the owner can
/// claim it through the existing claim flow.
class PlaceProfileScreen extends StatefulWidget {
  const PlaceProfileScreen({
    super.key,
    required this.placeId,
    required this.name,
    this.logo,
  });

  final String placeId;
  final String name;
  final String? logo;

  @override
  State<PlaceProfileScreen> createState() => _PlaceProfileScreenState();
}

class _PlaceProfileScreenState extends State<PlaceProfileScreen> {
  late final _details = Rxn<PlaceDetails>();
  final _loading = true.obs;
  final _failed = false.obs;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _loading.value = true;
    _failed.value = false;
    try {
      _details.value = await Get.find<PlacesService>().details(
        placeId: widget.placeId,
        sessionToken: const Uuid().v4(),
      );
    } catch (_) {
      _failed.value = true;
    } finally {
      if (mounted) _loading.value = false;
    }
  }

  String get _name {
    final n = _details.value?.name ?? '';
    return n.isNotEmpty ? n : widget.name;
  }

  bool get _hasCoords {
    final d = _details.value;
    return d != null && (d.lat != 0 || d.lng != 0);
  }

  /// Google Maps place page (app if installed, else browser).
  Uri get _mapsUri => Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': _name,
    'query_place_id': widget.placeId,
  });

  Uri get _directionsUri => Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': _name,
    'destination_place_id': widget.placeId,
  });

  Future<void> _launch(Uri uri) async {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) SnackbarService.error("Couldn't open Google Maps.");
  }

  Future<void> _claim() async {
    final result = await Get.toNamed(
      AppRoutes.clamBusinessProfile,
      arguments: {
        'placeId': widget.placeId,
        'name': _name,
        'location': _details.value?.address ?? '',
        'logo': widget.logo ?? '',
      },
    );
    if (result is Map && result['success'] == true) {
      final message = result['message'] as String?;
      SnackbarService.success(
        message != null && message.isNotEmpty ? message : 'Claim submitted',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const CustomAppbar(title: 'Business'),
      body: Obx(() {
        final details = _details.value;
        final address = details?.address ?? '';
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Row(
              children: [
                BusinessAvatar(imageUrl: widget.logo, size: 64),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _name,
                        style: AppTextStyle.textLg(
                          weight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const _NotOnLociChip(),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _InfoRow(
              icon: Icons.place_outlined,
              child: _loading.value && details == null
                  ? const LinearProgressIndicator(minHeight: 2)
                  : Text(
                      address.isNotEmpty
                          ? address
                          : (_failed.value
                                ? "Couldn't load the address."
                                : 'No address listed'),
                      style: AppTextStyle.textSm(color: colors.onSurface),
                    ),
            ),
            if (_failed.value)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: _load, child: const Text('Retry')),
              ),
            if (_hasCoords) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: 180,
                  child: GoogleMap(
                    initialCameraPosition: CameraPosition(
                      target: LatLng(details!.lat, details.lng),
                      zoom: 15,
                    ),
                    markers: {
                      Marker(
                        markerId: MarkerId(widget.placeId),
                        position: LatLng(details.lat, details.lng),
                        infoWindow: InfoWindow(title: _name),
                      ),
                    },
                    liteModeEnabled: true,
                    zoomControlsEnabled: false,
                    scrollGesturesEnabled: false,
                    zoomGesturesEnabled: false,
                    rotateGesturesEnabled: false,
                    tiltGesturesEnabled: false,
                    myLocationButtonEnabled: false,
                    mapToolbarEnabled: false,
                    onTap: (_) => _launch(_mapsUri),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _launch(_directionsUri),
                    icon: const Icon(Icons.directions_outlined, size: 18),
                    label: const Text('Directions'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _launch(_mapsUri),
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('Google Maps'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Photos, opening hours and reviews are on Google Maps.',
              style: AppTextStyle.textXs(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Is this your business?',
                    style: AppTextStyle.textMd(
                      weight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Claim it to add photos, hours and offers, and to see '
                    'when people mention it in polls.',
                    style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _claim,
                      child: const Text('Claim this business'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _NotOnLociChip extends StatelessWidget {
  const _NotOnLociChip();

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.place_outlined, size: 13, color: colors.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(
            'Not on Loci yet · from Google Maps',
            style: AppTextStyle.textXs(
              color: colors.onSurfaceVariant,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.child});

  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: context.colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(padding: const EdgeInsets.only(top: 2), child: child),
        ),
      ],
    );
  }
}
