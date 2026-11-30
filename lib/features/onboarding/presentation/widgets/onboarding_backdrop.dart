import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Soft, slowly drifting colour glows behind the onboarding pages. The tint
/// blends between the steps' accents as the user swipes.
class OnboardingBackdrop extends StatelessWidget {
  const OnboardingBackdrop({
    super.key,
    required this.accents,
    required this.page,
    required this.drift,
  });

  final List<Color> accents;

  /// Continuous page position (0.0 … accents.length - 1).
  final double page;

  /// 0…1, repeating; idle motion of the glows.
  final Animation<double> drift;

  Color _accentAt(double page) {
    final int i = page.floor().clamp(0, accents.length - 1);
    final int j = math.min(i + 1, accents.length - 1);
    return Color.lerp(accents[i], accents[j], page - i)!;
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = _accentAt(page);
    final Color primary = Theme.of(context).colorScheme.primary;
    final double strength = dark ? .22 : .30;
    return AnimatedBuilder(
      animation: drift,
      builder: (BuildContext context, _) {
        final double t = drift.value * 2 * math.pi;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _Glow(
              color: accent.withValues(alpha: strength),
              size: 340,
              alignment: Alignment(
                lerpDouble(-1.1, .9, (page / 2).clamp(0, 1))! +
                    math.sin(t) * .08,
                -.75 + math.cos(t) * .05,
              ),
            ),
            _Glow(
              color: primary.withValues(alpha: strength * .8),
              size: 300,
              alignment: Alignment(
                lerpDouble(1.1, -.9, (page / 2).clamp(0, 1))! +
                    math.cos(t) * .07,
                .55 + math.sin(t) * .06,
              ),
            ),
            _Glow(
              color: accent.withValues(alpha: strength * .6),
              size: 220,
              alignment: Alignment(
                math.sin(t + 1.2) * .3,
                .05 + math.cos(t + .6) * .05,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({
    required this.color,
    required this.size,
    required this.alignment,
  });

  final Color color;
  final double size;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: <Color>[color, color.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}
