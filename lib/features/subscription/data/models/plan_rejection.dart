import 'package:loci/features/subscription/data/models/verify_result.dart';

/// The backend refused a paid action because of the plan
/// (`SUBSCRIPTION_REQUIRED`) or the Spotlight balance
/// (`INSUFFICIENT_SPOTLIGHT_CREDITS`). Nothing was created or charged.
class PlanRejectionException implements Exception {
  const PlanRejectionException(this.code, this.message);

  final String code;
  final String message;

  static bool isPlanCode(Object? code) =>
      code == SubscriptionErrorCodes.subscriptionRequired ||
      code == SubscriptionErrorCodes.insufficientSpotlightCredits;

  @override
  String toString() => message;
}
