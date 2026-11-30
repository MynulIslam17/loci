import 'package:flutter/painting.dart';

/// Represents a single onboarding step.
///
/// To update the text, descriptions or animations, edit [defaultItems].
class OnboardingItem {
  final String title;
  final String description;

  /// Lottie animation shown above the text (an asset under assets/lottie/).
  final String lottiePath;

  /// Tint of the soft background glow behind this step.
  final Color accent;

  const OnboardingItem({
    required this.title,
    required this.description,
    required this.lottiePath,
    required this.accent,
  });

  /// Default onboarding slides shown during first-time launch.
  static const List<OnboardingItem> defaultItems = <OnboardingItem>[
    OnboardingItem(
      title: 'Discover Together',
      description:
          'Connect with locals by asking questions, sharing answers, and discovering great businesses.',
      // A network of people talking online.
      lottiePath: 'assets/lottie/lottie2.json',
      accent: Color(0xFFF08A9B),
    ),
    OnboardingItem(
      title: 'Discover your Place',
      description:
          'Find local events, meet friendly faces, and discover your place together.',
      // Friendly people waving hello.
      lottiePath: 'assets/lottie/lottie3.json',
      accent: Color(0xFFF5B85C),
    ),
    OnboardingItem(
      title: 'Where locals Lead',
      description: 'Simplify networking and elevate your events.',
      // A team planning together.
      lottiePath: 'assets/lottie/lottie1.json',
      accent: Color(0xFF5BBFB0),
    ),
  ];
}
