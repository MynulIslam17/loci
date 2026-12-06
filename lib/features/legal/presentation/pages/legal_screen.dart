import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/network/network_caller.dart';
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
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            child: LegalText(doc.content, skipTitle: true),
          );
        },
      ),
    );
  }
}
