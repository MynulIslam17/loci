import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:loci/core/constants/app_url.dart';
import 'package:loci/core/network/network_caller.dart';

/// The pages the backend serves at `GET /legal/:type`.
enum LegalPage {
  privacyPolicy('privacy-policy', 'Privacy Policy'),
  terms('terms', 'Terms & Conditions'),
  about('about', 'About Loci');

  const LegalPage(this.apiType, this.title);

  final String apiType;
  final String title;
}

class LegalDocument {
  const LegalDocument({
    required this.title,
    required this.content,
    this.updatedAt,
  });

  final String title;

  /// `# ` title, `## ` heading, `- ` list item, blank line between paragraphs.
  final String content;
  final DateTime? updatedAt;

  factory LegalDocument.fromJson(Map<String, dynamic> json, LegalPage page) =>
      LegalDocument(
        title: (json['title'] as String?)?.trim().isNotEmpty == true
            ? json['title'] as String
            : page.title,
        content: json['content'] as String? ?? '',
        updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
      );
}

/// Privacy policy, terms and about text. An admin edits them on the backend,
/// so the app no longer ships its own copy. Kept in memory once loaded.
class LegalRepository {
  LegalRepository(this._network);

  final NetworkCaller _network;
  static final Map<LegalPage, LegalDocument> _cache = {};

  @visibleForTesting
  static void clearCache() => _cache.clear();

  Future<LegalDocument> fetch(LegalPage page, {bool refresh = false}) async {
    final cached = _cache[page];
    if (cached != null && !refresh) return cached;

    final res = await _network.getRequest(url: AppUrl.legal(page.apiType));
    final data = res.body?['data'];
    if (!res.isSuccess || data is! Map) {
      throw Exception(res.errorMessage ?? 'Could not load ${page.title}');
    }
    final doc = LegalDocument.fromJson(Map<String, dynamic>.from(data), page);
    _cache[page] = doc;
    return doc;
  }
}
