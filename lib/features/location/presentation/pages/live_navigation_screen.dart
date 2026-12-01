import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/location/presentation/controllers/live_navigation_controller.dart';
import 'package:loci/features/location/presentation/widgets/navigation_route_sheet.dart';

/// One route from the user's current position to an event or route location.
class LiveNavigationScreen extends StatefulWidget {
  const LiveNavigationScreen({super.key});

  @override
  State<LiveNavigationScreen> createState() => _LiveNavigationScreenState();
}

class _LiveNavigationScreenState extends State<LiveNavigationScreen> {
  late final LiveNavigationController _controller;

  /// Measured height of the bottom panel; the map keeps the route clear of it.
  double _sheetHeight = 0;
  Timer? _fitAfterResize;

  @override
  void initState() {
    super.initState();
    _controller = Get.find<LiveNavigationController>();
  }

  @override
  void dispose() {
    _fitAfterResize?.cancel();
    super.dispose();
  }

  void _onSheetHeight(double height) {
    if (!mounted || (height - _sheetHeight).abs() < 1) return;
    setState(() => _sheetHeight = height);
    _fitAfterResize?.cancel();
    _fitAfterResize = Timer(const Duration(milliseconds: 260), () {
      if (mounted && !_controller.isNavigating.value) {
        _controller.fitRoute();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final colors = context.colorScheme;
    final mapBottomClearance = _sheetHeight + 12;
    // Map strip left between the top bar and the sheet; the route fit
    // must leave room for the route itself inside it.
    final visibleMapHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.paddingOf(context).top -
        (controller.isNavigating.value ? 180 : 80) -
        mapBottomClearance;
    controller.fitPadding = (visibleMapHeight / 4).clamp(12.0, 72.0);
    return Scaffold(
      body: Stack(
        children: [
          if (controller.isMapConfigured)
            Listener(
              onPointerMove: (_) => controller.onUserGesture(),
              child: Obx(
                () => GoogleMap(
                  initialCameraPosition: CameraPosition(
                    target: LatLng(
                      (controller.destLat != 0 || controller.destLng != 0) &&
                              controller.destLat.abs() <= 90
                          ? controller.destLat
                          : 23.7925,
                      (controller.destLat != 0 || controller.destLng != 0) &&
                              controller.destLng.abs() <= 180
                          ? controller.destLng
                          : 90.4078,
                    ),
                    zoom: 14,
                  ),
                  onMapCreated: controller.onMapCreated,
                  markers: Set<Marker>.of(controller.markers),
                  polylines: Set<Polyline>.of(controller.polylines),
                  padding: EdgeInsets.only(
                    top:
                        MediaQuery.paddingOf(context).top +
                        (controller.isNavigating.value ? 180 : 80),
                    bottom: mapBottomClearance,
                  ),
                  rotateGesturesEnabled: true,
                  tiltGesturesEnabled: true,
                  zoomGesturesEnabled: true,
                  scrollGesturesEnabled: true,
                  zoomControlsEnabled: false,
                  myLocationEnabled: false,
                  myLocationButtonEnabled: false,
                  mapToolbarEnabled: false,
                ),
              ),
            )
          else
            ColoredBox(
              color: colors.surfaceContainer,
              child: const Center(child: Text('Map unavailable in this build')),
            ),

          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _MapButton(
                        icon: const BackButtonIcon(),
                        tooltip: 'Back',
                        onPressed: () => Get.back(),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          height: 52,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: _cardDecoration(colors),
                          child: Row(
                            children: [
                              Icon(
                                Icons.place_rounded,
                                size: 20,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Directions to',
                                      style: TextStyle(
                                        fontSize: 11,
                                        height: 1.2,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                    Text(
                                      controller.destinationTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        height: 1.25,
                                        fontWeight: FontWeight.w700,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  Obx(() {
                    if (!controller.isNavigating.value) {
                      return const SizedBox.shrink();
                    }
                    return Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF14213D),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 15,
                            offset: Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.navigation_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  controller.currentInstruction.value,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (controller
                                    .distanceToNextTurn
                                    .value
                                    .isNotEmpty)
                                  Text(
                                    controller.distanceToNextTurn.value,
                                    style: const TextStyle(
                                      color: Color(0xFFD6E4FF),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  // Off route: recalculate without blocking the map or the
                  // Stop button.
                  Obx(
                    () => AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: controller.isRerouting.value
                          ? Padding(
                              key: const ValueKey('rerouting'),
                              padding: const EdgeInsets.only(top: 10),
                              child: _StatusPill(
                                color: colors.primary,
                                foreground: colors.onPrimary,
                                label: 'Off route · Rerouting…',
                              ),
                            )
                          : const SizedBox.shrink(key: ValueKey('on-route')),
                    ),
                  ),
                ],
              ),
            ),
          ),

          Positioned(
            right: 16,
            bottom: mapBottomClearance + 4,
            child: _MapControls(
              showZoom: visibleMapHeight > 300,
              onZoomIn: controller.zoomIn,
              onZoomOut: controller.zoomOut,
              onRecenter: controller.recenter,
              onShowRoute: controller.fitRoute,
              isFollowing: controller.isFollowing,
            ),
          ),

          Align(
            alignment: Alignment.bottomCenter,
            child: NavigationRouteSheet(
              controller: controller,
              onHeightChanged: _onSheetHeight,
            ),
          ),
        ],
      ),
    );
  }
}

BoxDecoration _cardDecoration(ColorScheme colors) => BoxDecoration(
  color: colors.surface,
  borderRadius: BorderRadius.circular(18),
  boxShadow: const [
    BoxShadow(color: Color(0x22000000), blurRadius: 14, offset: Offset(0, 4)),
  ],
);

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.color,
    required this.foreground,
    required this.label,
  });

  final Color color;
  final Color foreground;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: foreground),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final Widget icon;
  final String tooltip;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 52,
      height: 52,
      decoration: _cardDecoration(colors),
      child: IconButton(
        icon: icon,
        tooltip: tooltip,
        color: colors.onSurface,
        onPressed: onPressed,
      ),
    );
  }
}

/// Map controls stacked on the right: zoom as one group (folds away when
/// the visible map gets small), then recenter and show-route.
class _MapControls extends StatelessWidget {
  const _MapControls({
    required this.showZoom,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onRecenter,
    required this.onShowRoute,
    required this.isFollowing,
  });

  final bool showZoom;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onRecenter;
  final VoidCallback onShowRoute;
  final RxBool isFollowing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SizeTransition(
              sizeFactor: animation,
              alignment: Alignment.bottomCenter,
              child: child,
            ),
          ),
          child: showZoom
              ? Padding(
                  key: const ValueKey('zoom'),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ControlGroup(
                    children: [
                      _ControlButton(
                        icon: Icons.add_rounded,
                        tooltip: 'Zoom in',
                        onPressed: onZoomIn,
                      ),
                      _ControlButton(
                        icon: Icons.remove_rounded,
                        tooltip: 'Zoom out',
                        onPressed: onZoomOut,
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('no-zoom')),
        ),
        _ControlGroup(
          children: [
            Obx(
              () => _ControlButton(
                icon: isFollowing.value
                    ? Icons.my_location_rounded
                    : Icons.location_searching_rounded,
                tooltip: 'Recenter',
                color: isFollowing.value ? colors.primary : null,
                onPressed: onRecenter,
              ),
            ),
            _ControlButton(
              icon: Icons.alt_route_rounded,
              tooltip: 'Show route',
              onPressed: onShowRoute,
            ),
          ],
        ),
      ],
    );
  }
}

class _ControlGroup extends StatelessWidget {
  const _ControlGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(
          Container(width: 28, height: 1, color: colors.outlineVariant),
        );
      }
      items.add(children[i]);
    }
    return Container(
      width: 48,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22000000),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: items),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48,
    height: 48,
    child: IconButton(
      icon: Icon(icon, size: 22),
      tooltip: tooltip,
      color: color ?? Theme.of(context).colorScheme.onSurface,
      onPressed: onPressed,
    ),
  );
}
