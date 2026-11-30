import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/services/connectivity/connectivity_service.dart';

/// LinkedIn-style full-width connectivity strip.
///
/// Pink while offline. On reconnect it turns green, holds briefly, then
/// slides up and out. The strip sits above the app and pushes it down (it
/// never covers app content); while it is shown it also covers the status
/// bar area, so the app below gets no top inset.
class OfflineIndicatorBanner extends StatefulWidget {
  final Widget child;

  const OfflineIndicatorBanner({super.key, required this.child});

  static const Color _offlineBar = Color(0xFFF6D6D7);
  static const Color _onlineBar = Color(0xFFC8E6C9);
  static const SystemUiOverlayStyle _barOverlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
  );

  @override
  State<OfflineIndicatorBanner> createState() => _OfflineIndicatorBannerState();
}

class _OfflineIndicatorBannerState extends State<OfflineIndicatorBanner> {
  /// Colour of the strip while it collapses (keeps it green after
  /// "Back online." instead of flashing pink on the way out).
  bool _lastRestored = false;

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<ConnectivityService>()) {
      return widget.child;
    }

    final connectivity = Get.find<ConnectivityService>();
    final media = MediaQuery.of(context);
    final topInset = media.padding.top;

    return Obx(() {
      final offline =
          connectivity.isOffline.value && connectivity.isAppReady.value;
      final restored =
          connectivity.justReconnected.value && connectivity.isAppReady.value;
      final showBar = offline || restored;
      if (showBar) _lastRestored = restored && !offline;

      // The widget tree below keeps the same shape whether or not the strip
      // shows, so the app (navigator, routes, state) is never rebuilt from
      // scratch — only re-laid out.
      return TweenAnimationBuilder<double>(
        tween: Tween<double>(end: showBar ? 1 : 0),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeInOutCubic,
        child: widget.child,
        builder: (context, t, child) {
          // The strip already covers the status bar, so the app's own top
          // inset shrinks as the strip grows.
          final double appTop = math.max(0, topInset * (1 - t));
          return Column(
            children: [
              ClipRect(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor: t,
                  child: t == 0
                      ? const SizedBox(width: double.infinity)
                      : AnnotatedRegion<SystemUiOverlayStyle>(
                          value: OfflineIndicatorBanner._barOverlay,
                          child: _NetworkStatusBar(
                            statusBarHeight: topInset,
                            restored: _lastRestored,
                          ),
                        ),
                ),
              ),
              Expanded(
                child: MediaQuery(
                  data: media.copyWith(
                    padding: media.padding.copyWith(top: appTop),
                    viewPadding: media.viewPadding.copyWith(
                      top: math.max(0, media.viewPadding.top * (1 - t)),
                    ),
                  ),
                  child: child!,
                ),
              ),
            ],
          );
        },
      );
    });
  }
}

class _NetworkStatusBar extends StatelessWidget {
  const _NetworkStatusBar({
    required this.statusBarHeight,
    required this.restored,
  });

  final double statusBarHeight;
  final bool restored;

  static const Color _text = Color(0xFF3D3D3D);
  static const Color _offlineIcon = Color(0xFF5C5C5C);
  static const Color _onlineIcon = Color(0xFF2E7D32);

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      color: restored
          ? OfflineIndicatorBanner._onlineBar
          : OfflineIndicatorBanner._offlineBar,
      padding: EdgeInsets.fromLTRB(16, statusBarHeight + 6, 16, 10),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: restored ? _onlineIcon : _offlineIcon,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: restored
                ? const Icon(Icons.check, size: 12, color: Colors.white)
                : Container(
                    width: 8,
                    height: 1.8,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          Text(
            restored ? 'Back online.' : 'Network offline.',
            style: AppTextStyle.textSm(
              color: _text,
              weight: FontWeight.w500,
            ).copyWith(decoration: TextDecoration.none),
          ),
        ],
      ),
    );
  }
}
