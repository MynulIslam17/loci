import 'package:flutter/material.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/shared/widgets/custom_image_container.dart';

/// Round community logo. Without a logo (or if it fails to load) it shows
/// the community's initials on a tinted circle instead of a broken-image
/// icon.
class CommunityAvatar extends StatelessWidget {
  const CommunityAvatar({
    super.key,
    required this.name,
    required this.imageUrl,
    this.size = 50,
  });

  final String name;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomCachedImage(
      width: size,
      height: size,
      isCircle: true,
      imageUrl: imageUrl,
      fallback: _Initials(text: communityInitials(name), size: size),
    );
  }
}

/// Up to two letters from the name, ignoring the generic word "Community"
/// and symbols: "Cha & Chill Kalabagan Community" → "CC",
/// "Burger King | Gulshan 2 Community" → "BK", "betopia Community" → "B".
String communityInitials(String name) {
  final words = name
      .split(RegExp(r'\s+'))
      .map((w) => w.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), ''))
      .where((w) => w.isNotEmpty)
      .toList();
  final meaningful = words
      .where((w) => w.toLowerCase() != 'community')
      .toList();
  final source = meaningful.isNotEmpty ? meaningful : words;
  if (source.isEmpty) return '?';
  final letters = source
      .take(2)
      .map((w) => String.fromCharCode(w.runes.first).toUpperCase())
      .join();
  return letters;
}

class _Initials extends StatelessWidget {
  const _Initials({required this.text, required this.size});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Semantics(
      excludeSemantics: true,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.primary.withValues(alpha: 0.14),
        ),
        child: Text(
          text,
          maxLines: 1,
          style: TextStyle(
            fontSize: size * 0.36,
            fontWeight: FontWeight.w700,
            color: colors.primary,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}
