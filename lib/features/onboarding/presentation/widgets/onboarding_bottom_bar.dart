import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';

/// Page indicator + Next / Get started button for the onboarding screen.
class OnboardingBottomBar extends StatelessWidget {
  const OnboardingBottomBar({
    super.key,
    required this.page,
    required this.totalPages,
    required this.onNext,
  });

  /// Continuous page position, so the indicator follows the finger.
  final double page;
  final int totalPages;
  final VoidCallback onNext;

  bool get isLastPage => page.round() == totalPages - 1;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 24, 20),
      child: Row(
        children: <Widget>[
          OnboardingPageIndicator(page: page, count: totalPages),
          const Spacer(),
          OnboardingNextButton(
            progress: (page + 1) / totalPages,
            expanded: isLastPage,
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

/// Dots where the active pill stretches towards the next dot while
/// swiping, then settles on it.
class OnboardingPageIndicator extends StatelessWidget {
  const OnboardingPageIndicator({
    super.key,
    required this.page,
    required this.count,
  });

  final double page;
  final int count;

  static const double _dot = 8;
  static const double _active = 28;
  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    return Semantics(
      label: 'Step ${page.round() + 1} of $count',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(count, (int i) {
          final double closeness = (1 - (page - i).abs()).clamp(0.0, 1.0);
          final double t = Curves.easeOut.transform(closeness);
          return Container(
            margin: EdgeInsets.only(right: i == count - 1 ? 0 : _gap),
            height: _dot,
            width: _dot + (_active - _dot) * t,
            decoration: BoxDecoration(
              color: Color.lerp(
                colors.outlineVariant.withValues(alpha: .6),
                colors.primary,
                t,
              ),
              borderRadius: BorderRadius.circular(_dot),
            ),
          );
        }),
      ),
    );
  }
}

/// Round arrow button wrapped in a progress ring; on the last step it
/// grows into a "Get started" pill.
class OnboardingNextButton extends StatelessWidget {
  const OnboardingNextButton({
    super.key,
    required this.progress,
    required this.expanded,
    required this.onPressed,
  });

  final double progress;
  final bool expanded;
  final VoidCallback onPressed;

  static const double _size = 64;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      width: expanded ? 172 : _size,
      height: _size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: expanded ? 0 : 1,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: progress.clamp(0, 1)),
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutCubic,
              builder: (BuildContext context, double value, _) => CustomPaint(
                size: const Size.square(_size),
                painter: _RingPainter(
                  value: value,
                  track: colors.primary.withValues(alpha: .15),
                  color: colors.primary,
                ),
              ),
            ),
          ),
          AnimatedPadding(
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            padding: EdgeInsets.all(expanded ? 4 : 8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_size),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    colors.primary,
                    Color.lerp(colors.primary, Colors.black, .18)!,
                  ],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: colors.primary.withValues(alpha: .35),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(_size),
                  onTap: onPressed,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      transitionBuilder: (Widget child, Animation<double> a) =>
                          FadeTransition(
                            opacity: a,
                            child: ScaleTransition(scale: a, child: child),
                          ),
                      child: expanded
                          ? Row(
                              key: const ValueKey<String>('start'),
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    'Get started',
                                    maxLines: 1,
                                    overflow: TextOverflow.fade,
                                    softWrap: false,
                                    style: AppTextStyle.textMd(
                                      color: colors.onPrimary,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  color: colors.onPrimary,
                                  size: 20,
                                ),
                              ],
                            )
                          : Icon(
                              Icons.arrow_forward_rounded,
                              key: const ValueKey<String>('next'),
                              color: colors.onPrimary,
                              semanticLabel: 'Next',
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.track, required this.color});

  final double value;
  final Color track;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const double stroke = 3;
    final Rect rect = (Offset.zero & size).deflate(stroke / 2);
    final Paint base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, 2 * math.pi, false, base);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * value,
      false,
      base
        ..color = color
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}
