import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/onboarding/data/models/onboarding_item.dart';
import 'package:loci/features/onboarding/presentation/widgets/onboarding_backdrop.dart';
import 'package:loci/features/onboarding/presentation/widgets/onboarding_bottom_bar.dart';
import 'package:loci/routes/app_routes.dart';

class OnboardingScreen extends StatefulWidget {
  final List<OnboardingItem>? items;

  const OnboardingScreen({super.key, this.items});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {
  final PageController _pageController = PageController();
  final ValueNotifier<double> _page = ValueNotifier<double>(0);
  int _currentPage = 0;

  /// Idle drift of the background glows and the floating animation.
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );

  /// One-shot entrance when the screen first appears.
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  late final List<OnboardingItem> _pages;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _pages = widget.items ?? OnboardingItem.defaultItems;
    _pageController.addListener(() {
      _page.value = _pageController.hasClients
          ? (_pageController.page ?? 0)
          : 0;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduceMotion) {
      _drift.stop();
      _intro.value = 1;
    } else {
      if (!_drift.isAnimating) _drift.repeat();
      if (_intro.isDismissed) _intro.forward();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _page.dispose();
    _drift.dispose();
    _intro.dispose();
    super.dispose();
  }

  void _onPageChanged(int page) {
    HapticFeedback.selectionClick();
    setState(() => _currentPage = page);
  }

  void _nextPage() {
    if (_currentPage < _pages.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeInOutCubic,
      );
    } else {
      HapticFeedback.lightImpact();
      _navigateToLogin();
    }
  }

  void _navigateToLogin() {
    Get.offAllNamed(AppRoutes.login);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    final bool isLast = _currentPage == _pages.length - 1;

    return Scaffold(
      backgroundColor: colors.surface,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: ValueListenableBuilder<double>(
              valueListenable: _page,
              builder: (BuildContext context, double page, _) =>
                  OnboardingBackdrop(
                    accents: _pages
                        .map((OnboardingItem i) => i.accent)
                        .toList(),
                    page: page,
                    drift: _drift,
                  ),
            ),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                _TopBar(visible: !isLast, onSkip: _navigateToLogin),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    onPageChanged: _onPageChanged,
                    itemCount: _pages.length,
                    itemBuilder: (BuildContext context, int index) {
                      return ValueListenableBuilder<double>(
                        valueListenable: _page,
                        builder: (BuildContext context, double page, _) =>
                            _OnboardingPage(
                              item: _pages[index],
                              delta: index - page,
                              active: index == _currentPage,
                              drift: _drift,
                              intro: _intro,
                              reduceMotion: _reduceMotion,
                            ),
                      );
                    },
                  ),
                ),
                ValueListenableBuilder<double>(
                  valueListenable: _page,
                  builder: (BuildContext context, double page, _) =>
                      OnboardingBottomBar(
                        page: page,
                        totalPages: _pages.length,
                        onNext: _nextPage,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.visible, required this.onSkip});

  final bool visible;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    return SizedBox(
      height: 56,
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            offset: visible ? Offset.zero : const Offset(.4, 0),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 220),
              opacity: visible ? 1 : 0,
              child: IgnorePointer(
                ignoring: !visible,
                child: Material(
                  color: colors.surface.withValues(alpha: .7),
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: colors.outlineVariant.withValues(alpha: .6),
                    ),
                  ),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: onSkip,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Text(
                        'Skip',
                        style: AppTextStyle.textSm(
                          color: colors.onSurfaceVariant,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One step: a floating Lottie scene and its text. [delta] is this page's
/// distance from the centre of the screen (-1 … 1 while swiping), which
/// drives the tilt, depth and text parallax.
class _OnboardingPage extends StatelessWidget {
  const _OnboardingPage({
    required this.item,
    required this.delta,
    required this.active,
    required this.drift,
    required this.intro,
    required this.reduceMotion,
  });

  final OnboardingItem item;
  final double delta;
  final bool active;
  final Animation<double> drift;
  final Animation<double> intro;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    final double d = delta.clamp(-1.0, 1.0);
    final double fade = (1 - d.abs()).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double stage = math.min(box.maxWidth - 48, box.maxHeight * .58);
        return AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[drift, intro]),
          builder: (BuildContext context, _) {
            final double enter = Curves.easeOutCubic.transform(intro.value);
            final double bob = reduceMotion
                ? 0
                : math.sin(drift.value * 2 * math.pi) * 6;
            final Matrix4 tilt = Matrix4.identity()
              ..setEntry(3, 2, .0012)
              ..rotateY(reduceMotion ? 0 : d * .55)
              ..scaleByDouble(
                (1 - d.abs() * .18) * (.85 + .15 * enter),
                (1 - d.abs() * .18) * (.85 + .15 * enter),
                1,
                1,
              );
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Opacity(
                    opacity: (fade * .7 + .3) * enter,
                    child: Transform.translate(
                      offset: Offset(0, bob + (1 - enter) * 30),
                      child: Transform(
                        alignment: Alignment.center,
                        transform: tilt,
                        child: _LottieStage(
                          item: item,
                          size: stage,
                          active: active,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: math.min(32, box.maxHeight * .04)),
                  _ParallaxText(
                    shift: d * 110,
                    rise: (1 - enter) * 24,
                    opacity: fade * enter,
                    child: Text(
                      item.title,
                      textAlign: TextAlign.center,
                      style: AppTextStyle.displayXs(
                        color: colors.onSurface,
                        weight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _ParallaxText(
                    shift: d * 190,
                    rise: (1 - enter) * 36,
                    opacity: fade * enter,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        item.description,
                        textAlign: TextAlign.center,
                        style: AppTextStyle.textMd(
                          color: colors.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ParallaxText extends StatelessWidget {
  const _ParallaxText({
    required this.shift,
    required this.rise,
    required this.opacity,
    required this.child,
  });

  final double shift;
  final double rise;
  final double opacity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Transform.translate(offset: Offset(shift, rise), child: child),
    );
  }
}

/// The Lottie scene on a soft glowing disc. Only the visible step plays.
class _LottieStage extends StatelessWidget {
  const _LottieStage({
    required this.item,
    required this.size,
    required this.active,
  });

  final OnboardingItem item;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Container(
            width: size * .92,
            height: size * .92,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: <Color>[
                  item.accent.withValues(alpha: dark ? .30 : .38),
                  item.accent.withValues(alpha: dark ? .08 : .12),
                ],
              ),
              border: Border.all(
                color: item.accent.withValues(alpha: .25),
                width: 1.2,
              ),
            ),
          ),
          Lottie.asset(
            item.lottiePath,
            width: size,
            height: size,
            fit: BoxFit.contain,
            animate: active,
            repeat: true,
            frameRate: FrameRate.max,
            errorBuilder: (BuildContext context, Object error, _) =>
                const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
