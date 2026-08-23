import 'package:flutter/material.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'toggle_item.dart';

class BillingToggleSection extends StatelessWidget {
  final bool isMonthly;
  final ValueChanged<bool> onChanged;

  const BillingToggleSection({
    super.key,
    required this.isMonthly,
    required this.onChanged,
  });

  static const double _itemHeight = 48;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          // surfaceContainerHighest + a border keeps the track distinct from
          // the surface behind it in dark mode, where surfaceContainer would
          // blend in and the whole toggle looked invisible.
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        // One solid highlight pill that slides between the two segments, so
        // there is always exactly one clean highlight — no cross-fade blend
        // between the outgoing/incoming tab while switching.
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double pillWidth = constraints.maxWidth / 2;

            return SizedBox(
              height: _itemHeight,
              width: constraints.maxWidth,
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    left: isMonthly ? 0 : pillWidth,
                    top: 0,
                    bottom: 0,
                    width: pillWidth,
                    child: Container(
                      decoration: BoxDecoration(
                        // Brand-coloured selected pill — clearly visible in
                        // both light and dark, unlike the old surface pill that
                        // matched the background in dark mode.
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withValues(alpha: 0.3),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      ToggleItem(
                        title: "Monthly",
                        isSelected: isMonthly,
                        onTap: () => onChanged(true),
                      ),
                      ToggleItem(
                        title: "Billed One-time",
                        isSelected: !isMonthly,
                        onTap: () => onChanged(false),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
