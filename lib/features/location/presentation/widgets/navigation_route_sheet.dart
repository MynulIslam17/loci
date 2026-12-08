import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:loci/features/location/presentation/controllers/live_navigation_controller.dart';
import 'package:loci/features/location/presentation/widgets/navigation_app_sheet.dart';

/// Bottom panel of the live navigation screen.
///
/// Its height follows its content, so the primary button never covers
/// anything. Collapsed it shows what matters while moving (time, distance,
/// travel mode, action); expanded (drag up or tap the summary) it adds the
/// destination and the route note. [onHeightChanged] reports the panel's
/// height so the map can keep the route clear of it.
class NavigationRouteSheet extends StatefulWidget {
  const NavigationRouteSheet({
    super.key,
    required this.controller,
    required this.onHeightChanged,
  });

  final LiveNavigationController controller;
  final ValueChanged<double> onHeightChanged;

  @override
  State<NavigationRouteSheet> createState() => _NavigationRouteSheetState();
}

class _NavigationRouteSheetState extends State<NavigationRouteSheet> {
  bool _expanded = false;

  // Last route figures shown, kept on screen (dimmed) while a new route
  // loads after a mode switch so the panel doesn't flash "Finding route…".
  String? _lastDuration;
  String? _lastDistance;

  void _setExpanded(bool value) {
    if (value != _expanded) setState(() => _expanded = value);
  }

  void _onDragEnd(DragEndDetails details) {
    final double velocity = details.primaryVelocity ?? 0;
    if (velocity < -150) _setExpanded(true);
    if (velocity > 150) _setExpanded(false);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final colors = Theme.of(context).colorScheme;
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return _SizeReporter(
      onChange: widget.onHeightChanged,
      child: GestureDetector(
        onVerticalDragEnd: _onDragEnd,
        child: Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x29000000),
                blurRadius: 24,
                offset: Offset(0, -6),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Obx(() {
              final bool navigating = controller.isNavigating.value;
              final String mode = controller.selectedTravelMode.value;
              final String distance = controller.remainingDistance.value;
              final String duration = controller.estimatedDuration.value;
              final bool loading =
                  controller.isLoading.value || controller.isRouteLoading.value;
              final String? error =
                  controller.locationError.value ?? controller.routeError.value;
              final bool offline = controller.isOffline.value;
              if (duration != '--' && duration.trim().isNotEmpty) {
                _lastDuration = duration;
                _lastDistance = distance;
              } else if (error != null) {
                _lastDuration = null;
                _lastDistance = null;
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                      physics: const ClampingScrollPhysics(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Handle(
                            expanded: _expanded,
                            onTap: () => _setExpanded(!_expanded),
                          ),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _setExpanded(!_expanded),
                            child: _Summary(
                              duration: duration,
                              distance: distance,
                              previousDuration: _lastDuration,
                              previousDistance: _lastDistance,
                              mode: mode,
                              loading: loading,
                              hasError: error != null,
                              waitingForNetwork: offline,
                              trailing: navigating
                                  ? null
                                  : _ModeToggle(
                                      mode: mode,
                                      // Changing mode needs a new route.
                                      enabled: !offline,
                                      onChanged: controller.changeTravelMode,
                                    ),
                            ),
                          ),
                          if (offline) ...[
                            const SizedBox(height: 12),
                            _InfoBanner(
                              icon: Icons.wifi_off_rounded,
                              message: controller.hasRoute
                                  ? "You're offline. Keep following the route; "
                                        'it updates when you reconnect.'
                                  : "You're offline. The route will load when "
                                        'you reconnect.',
                            ),
                          ] else if (error != null) ...[
                            const SizedBox(height: 12),
                            _ErrorBanner(message: error),
                          ],
                          AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: _expanded
                                ? _Details(
                                    title: controller.destinationTitle,
                                    address: controller.locationLabel,
                                    mode: mode,
                                  )
                                : const SizedBox(width: double.infinity),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                    child: _PrimaryAction(
                      navigating: navigating,
                      loading: loading,
                      hasError: error != null,
                      canStart: controller.canStart,
                      // Choose Loci's map (primary) or another navigation app.
                      onStart: () =>
                          showNavigationAppChooser(context, controller),
                      onStop: controller.stopNavigation,
                      onRetry: controller.retry,
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _Handle extends StatelessWidget {
  const _Handle({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: expanded ? 'Show less' : 'Show route details',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 24,
          child: Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: colors.onSurface.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Time is the headline; distance and mode sit underneath.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.duration,
    required this.distance,
    required this.mode,
    required this.loading,
    required this.hasError,
    this.waitingForNetwork = false,
    this.previousDuration,
    this.previousDistance,
    this.trailing,
  });

  final bool waitingForNetwork;

  final String duration;
  final String distance;
  final String? previousDuration;
  final String? previousDistance;
  final String mode;
  final bool loading;
  final bool hasError;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bool fresh = duration != '--' && duration.trim().isNotEmpty;
    // A reload with an earlier route: keep its figures, dimmed.
    final bool stale = !fresh && loading && previousDuration != null;
    final bool hasRoute = fresh || stale;
    final String shownDistance = fresh ? distance : (previousDistance ?? '--');
    final String headline = fresh
        ? duration
        : stale
        ? previousDuration!
        : loading
        ? 'Finding route…'
        : waitingForNetwork
        ? 'Waiting for connection'
        : hasError
        ? 'No route yet'
        : '--';
    final String modeLabel = mode == 'walking' ? 'Walking' : 'Riding';
    final String subline = hasRoute && shownDistance != '--'
        ? '$shownDistance · $modeLabel'
        : modeLabel;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: AnimatedOpacity(
            opacity: stale ? 0.45 : 1,
            duration: const Duration(milliseconds: 180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  // Fade through: the old value fades out before the new
                  // one fades in, so two numbers never overlap.
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: const Interval(0.5, 1, curve: Curves.easeOut),
                  switchOutCurve: const Interval(0.5, 1, curve: Curves.easeIn),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [...previous, ?current],
                  ),
                  child: Text(
                    headline,
                    key: ValueKey(headline),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: hasRoute ? 26 : 20,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      color: hasRoute ? colors.primary : colors.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    );
  }
}

/// Segmented Walk / Ride switch with a single thumb that slides between
/// the options (nothing fades, so it never flashes).
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.mode,
    required this.onChanged,
    this.enabled = true,
  });

  final String mode;
  final ValueChanged<String> onChanged;
  final bool enabled;

  static const double _segmentWidth = 80;
  static const double _height = 36;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool walking = mode == 'walking';
    return IgnorePointer(
      ignoring: !enabled,
      child: AnimatedOpacity(
        opacity: enabled ? 1 : 0.45,
        duration: const Duration(milliseconds: 180),
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(999),
          ),
          child: SizedBox(
            width: _segmentWidth * 2,
            height: _height,
            child: Stack(
              children: [
                AnimatedAlign(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: walking
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: Container(
                    width: _segmentWidth,
                    height: _height,
                    decoration: BoxDecoration(
                      // Light: a raised white thumb. Dark: the surface is the
                      // darkest tone, so tint the thumb with the brand colour.
                      color: isDark
                          ? colors.primary.withValues(alpha: 0.22)
                          : colors.surface,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: isDark
                          ? null
                          : const [
                              BoxShadow(
                                color: Color(0x1F000000),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    _ModeSegment(
                      icon: Icons.directions_walk_rounded,
                      label: 'Walk',
                      selected: walking,
                      width: _segmentWidth,
                      onTap: () => onChanged('walking'),
                    ),
                    _ModeSegment(
                      icon: Icons.two_wheeler_rounded,
                      label: 'Ride',
                      selected: !walking,
                      width: _segmentWidth,
                      onTap: () => onChanged('twoWheeler'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({
    required this.icon,
    required this.label,
    required this.selected,
    required this.width,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final Color foreground = selected
        ? colors.primary
        : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Tapping the selected mode does nothing, but still claims the tap
        // so it can't fall through and toggle the panel.
        onTap: selected ? () {} : onTap,
        child: SizedBox(
          width: width,
          height: double.infinity,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Neutral notice (e.g. offline) — not an error the user must act on.
class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: colors.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 20,
            color: colors.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                color: colors.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown when the panel is expanded.
class _Details extends StatelessWidget {
  const _Details({
    required this.title,
    required this.address,
    required this.mode,
  });

  final String title;
  final String? address;
  final String mode;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final String? subtitle =
        (address?.trim().isNotEmpty == true && address!.trim() != title.trim())
        ? address
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: colors.outlineVariant),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.place_rounded,
                  size: 22,
                  color: colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Destination',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  mode == 'walking'
                      ? 'Walking routes may miss sidewalks or pedestrian paths. Follow local signs.'
                      : 'Two-wheel routes may miss suitable roads. Follow local signs.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Start / Stop / Retry — same rules as before, one place.
class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({
    required this.navigating,
    required this.loading,
    required this.hasError,
    required this.canStart,
    required this.onStart,
    required this.onStop,
    required this.onRetry,
  });

  final bool navigating;
  final bool loading;
  final bool hasError;
  final bool canStart;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final VoidCallback? onPressed = navigating
        ? onStop
        : loading
        ? null
        : hasError
        ? onRetry
        : canStart
        ? onStart
        : null;
    final String label = navigating
        ? 'Stop navigation'
        : hasError && !loading
        ? 'Retry route'
        : 'Start navigation';
    final Widget icon = loading && !navigating
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colors.onSurface.withValues(alpha: 0.5),
            ),
          )
        : Icon(
            navigating
                ? Icons.stop_rounded
                : hasError
                ? Icons.refresh_rounded
                : Icons.navigation_rounded,
          );

    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: navigating ? colors.error : null,
          foregroundColor: navigating ? colors.onError : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        icon: icon,
        label: Text(label),
      ),
    );
  }
}

/// Reports its child's height after each layout that changes it.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onChange, required super.child});

  final ValueChanged<double> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onChange);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSizeReporter renderObject,
  ) {
    renderObject.onChange = onChange;
  }
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onChange);

  ValueChanged<double> onChange;
  double? _lastHeight;

  @override
  void performLayout() {
    super.performLayout();
    final double height = size.height;
    if (height == _lastHeight) return;
    _lastHeight = height;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(height));
  }
}
