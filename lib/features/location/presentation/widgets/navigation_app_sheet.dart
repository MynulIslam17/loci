import 'package:flutter/material.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/location/data/services/external_navigation_service.dart';
import 'package:loci/features/location/presentation/controllers/live_navigation_controller.dart';

/// "Start navigation": lets the user stay on Loci's map (primary) or hand
/// the trip to another navigation app. Dismissing the sheet does nothing.
Future<void> showNavigationAppChooser(
  BuildContext context,
  LiveNavigationController controller, {
  ExternalNavigationService? service,
}) async {
  final navigation = service ?? ExternalNavigationService();
  final List<NavigationApp> apps = await navigation.availableApps();
  if (!context.mounted) return;

  final String mode = controller.selectedTravelMode.value;
  final NavigationApp? choice = await showModalBottomSheet<NavigationApp>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    // Size to the options (the default caps the sheet at 9/16 of the
    // screen, which clips them on small phones and in landscape).
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => NavigationAppSheet(
      apps: apps,
      destinationTitle: controller.destinationTitle,
      ridesAsDriving: (app) => navigation.ridesAsDriving(app, mode),
    ),
  );
  if (choice == null) return;

  if (choice == NavigationApp.inApp) {
    controller.startNavigation();
    return;
  }
  final bool opened = await navigation.open(
    choice,
    latitude: controller.destLat,
    longitude: controller.destLng,
    travelMode: mode,
  );
  if (!opened) {
    SnackbarService.warning(
      "Couldn't open ${NavigationAppSheet.titleFor(choice)}. "
      'You can continue on this map.',
      title: 'Navigation',
    );
  }
}

/// The option list. Separate from [showNavigationAppChooser] so it can be
/// tested without platform calls.
class NavigationAppSheet extends StatelessWidget {
  const NavigationAppSheet({
    super.key,
    required this.apps,
    required this.destinationTitle,
    required this.ridesAsDriving,
  });

  final List<NavigationApp> apps;
  final String destinationTitle;
  final bool Function(NavigationApp app) ridesAsDriving;

  static String titleFor(NavigationApp app) => switch (app) {
    NavigationApp.inApp => 'Continue in Loci',
    NavigationApp.googleMaps => 'Google Maps',
    NavigationApp.appleMaps => 'Apple Maps',
    NavigationApp.googleMapsWeb => 'Google Maps in browser',
  };

  static String _subtitleFor(NavigationApp app) => switch (app) {
    NavigationApp.inApp => 'Step-by-step directions on this map',
    NavigationApp.googleMaps => 'Opens the Google Maps app',
    NavigationApp.appleMaps => 'Opens the Apple Maps app',
    NavigationApp.googleMapsWeb => 'Google Maps app not installed',
  };

  static IconData _iconFor(NavigationApp app) => switch (app) {
    NavigationApp.inApp => Icons.navigation_rounded,
    NavigationApp.googleMaps => Icons.map_rounded,
    NavigationApp.appleMaps => Icons.map_outlined,
    NavigationApp.googleMapsWeb => Icons.public_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Navigate with',
              style: AppTextStyle.textLg(
                color: colors.onSurface,
                weight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              destinationTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            for (final app in apps) ...[
              _OptionTile(
                icon: _iconFor(app),
                title: titleFor(app),
                subtitle: _subtitleFor(app),
                note: ridesAsDriving(app)
                    ? 'Ride opens as driving directions'
                    : null,
                primary: app == NavigationApp.inApp,
                external: app != NavigationApp.inApp,
                onTap: () => Navigator.of(context).pop(app),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.primary,
    required this.external,
    required this.onTap,
    this.note,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? note;
  final bool primary;
  final bool external;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: primary
          ? colors.primaryContainer.withValues(alpha: 0.55)
          : colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: primary ? colors.primary : colors.surface,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: primary ? colors.onPrimary : colors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyle.textMd(
                        color: colors.onSurface,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: AppTextStyle.textSm(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (note != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 14,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              note!,
                              style: AppTextStyle.textXs(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                external
                    ? Icons.open_in_new_rounded
                    : Icons.chevron_right_rounded,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
