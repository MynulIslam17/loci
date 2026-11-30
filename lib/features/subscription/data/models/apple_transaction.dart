import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:loci/features/subscription/data/models/purchase_evidence.dart';

/// Routing facts about an Apple (StoreKit 2) transaction, read from its
/// signed payload WITHOUT verifying the signature.
///
/// Used only to decide *which* transaction to send and *whether* an event is
/// the answer to the purchase on screen. Entitlement is always decided by the
/// backend, which verifies the JWS.
class AppleTransactionInfo {
  const AppleTransactionInfo({
    required this.transactionId,
    this.originalTransactionId,
    this.environment,
    this.purchaseDate,
    this.expiresDate,
    this.revoked = false,
  });

  final String transactionId;
  final String? originalTransactionId;
  final String? environment;
  final DateTime? purchaseDate;
  final DateTime? expiresDate;

  /// Refunded / revoked by Apple (`revocationDate` present).
  final bool revoked;

  /// Null when the evidence isn't a StoreKit 2 JWS with a transaction id
  /// (Google Play, legacy receipts, malformed data).
  static AppleTransactionInfo? of(PurchaseDetails purchase) {
    final Map<String, dynamic>? p = jwsPayload(
      purchase.verificationData.serverVerificationData,
    );
    if (p == null) return null;
    final String? id = p['transactionId']?.toString() ?? purchase.purchaseID;
    if (id == null || id.isEmpty) return null;
    final String? original = p['originalTransactionId']?.toString();
    return AppleTransactionInfo(
      transactionId: id,
      originalTransactionId: original == null || original.isEmpty
          ? null
          : original,
      environment: p['environment']?.toString(),
      purchaseDate: _date(p['purchaseDate']),
      expiresDate: _date(p['expiresDate']),
      revoked: p['revocationDate'] != null,
    );
  }

  static DateTime? _date(Object? ms) => ms is num
      ? DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true)
      : null;

  /// One auto-renewable subscription: every renewal, upgrade and crossgrade
  /// shares the original transaction id. Sandbox and Production never mix.
  /// Null when the original id is unknown (the transaction stands alone).
  String? get subscriptionKey => originalTransactionId == null
      ? null
      : '$originalTransactionId|${environment ?? ''}';

  /// Not refunded and not past its expiry (no expiry = non-expiring).
  /// Billing grace is NOT inferred here — only the backend knows it.
  bool isActiveAt(DateTime now) =>
      !revoked && (expiresDate == null || expiresDate!.isAfter(now));

  /// True when this transaction is newer than [other] in the same
  /// subscription: later purchase date, then the larger numeric id.
  bool isNewerThan(AppleTransactionInfo other) {
    final DateTime? a = purchaseDate;
    final DateTime? b = other.purchaseDate;
    if (a != null && b != null && a != b) return a.isAfter(b);
    if (a != null && b == null) return true;
    if (a == null && b != null) return false;
    final BigInt? x = BigInt.tryParse(transactionId);
    final BigInt? y = BigInt.tryParse(other.transactionId);
    if (x != null && y != null) return x > y;
    return transactionId.compareTo(other.transactionId) > 0;
  }
}

/// The newest transaction of [info]'s subscription among [candidates]
/// (which may or may not include [purchase] itself). Revoked candidates are
/// never chosen to stand in for others — a refund is reported on its own.
PurchaseDetails latestOfSubscription(
  PurchaseDetails purchase,
  AppleTransactionInfo info,
  Iterable<PurchaseDetails> candidates,
) {
  PurchaseDetails latest = purchase;
  AppleTransactionInfo latestInfo = info;
  for (final PurchaseDetails candidate in candidates) {
    final AppleTransactionInfo? c = AppleTransactionInfo.of(candidate);
    if (c == null ||
        c.revoked ||
        c.subscriptionKey != info.subscriptionKey ||
        c.transactionId == latestInfo.transactionId) {
      continue;
    }
    if (c.isNewerThan(latestInfo)) {
      latest = candidate;
      latestInfo = c;
    }
  }
  return latest;
}
