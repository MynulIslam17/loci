import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/legal/data/legal_repository.dart';
import 'package:loci/features/legal/presentation/widgets/legal_text.dart';
import 'package:loci/shared/widgets/adaptive_progress.dart';
import 'package:loci/shared/widgets/custom_appbar.dart';
import 'package:loci/shared/widgets/error_state.dart';

/// Privacy Policy, Terms & Conditions or About, loaded from the backend
/// (`GET /legal/:type`) so an admin can change the text without an app release.
class LegalScreen extends StatefulWidget {
  const LegalScreen({super.key, required this.page, this.repository});

  final LegalPage page;

  /// For tests; defaults to one built on the app's [NetworkCaller].
  final LegalRepository? repository;

  @override
  State<LegalScreen> createState() => _LegalScreenState();
}

class _LegalScreenState extends State<LegalScreen> {
  late final LegalRepository _repository =
      widget.repository ?? LegalRepository(Get.find<NetworkCaller>());
  late Future<LegalDocument> _doc = _repository.fetch(widget.page);

  void _retry() {
    setState(() {
      _doc = _repository.fetch(widget.page, refresh: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CustomAppbar(title: widget.page.title),
      body: FutureBuilder<LegalDocument>(
        future: _doc,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: AdaptiveProgress());
          }
          final doc = snapshot.data;
          if (snapshot.hasError || doc == null) {
            return ErrorStateWidget(
              message: 'Could not load ${widget.page.title}. Please try again.',
              onRetry: _retry,
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _LegalHeader(page: widget.page, updatedAt: doc.updatedAt),
                const SizedBox(height: 16),
                LegalText(doc.content),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LegalHeader extends StatelessWidget {
  const _LegalHeader({required this.page, this.updatedAt});

  final LegalPage page;
  final DateTime? updatedAt;

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  String get _summary => switch (page) {
    LegalPage.privacyPolicy =>
      'What Loci collects, how it is used, and the choices you have.',
    LegalPage.terms => 'The rules for using Loci. Please read them carefully.',
    LegalPage.about =>
      'Connecting you with the businesses and people around you.',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    // White in light and dark mode: the card is always the brand teal.
    const onBrand = Colors.white;
    final date = updatedAt?.toLocal();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.primary,
            Color.lerp(colors.primary, Colors.black, 0.25)!,
          ],
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: onBrand.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: switch (page) {
              LegalPage.about => ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ColoredBox(
                  color: Colors.white,
                  child: Image.asset(
                    'assets/images/logo.png',
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              LegalPage.privacyPolicy => const Icon(
                Icons.privacy_tip_outlined,
                color: onBrand,
                size: 26,
              ),
              LegalPage.terms => const Icon(
                Icons.gavel_rounded,
                color: onBrand,
                size: 24,
              ),
            },
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  page.title,
                  style: AppTextStyle.textLg(
                    color: onBrand,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _summary,
                  style: AppTextStyle.textSm(
                    color: onBrand.withValues(alpha: 0.88),
                  ),
                ),
                if (date != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: onBrand.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Updated ${date.day} ${_months[date.month - 1]} ${date.year}',
                      style: AppTextStyle.textXs(
                        color: onBrand,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
