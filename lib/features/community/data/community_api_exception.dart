import 'package:loci/core/network/network_response.dart';

/// A failed community API call, keeping the backend's machine-readable
/// `code` (e.g. `ALREADY_MEMBER`, `DUPLICATE_POLL_OPTION`) next to its
/// message so callers can switch on the code instead of matching words.
///
/// [toString] stays `Exception: <message>` so existing handlers that strip
/// that prefix keep working.
class CommunityApiException implements Exception {
  const CommunityApiException(this.message, {this.code, this.statusCode});

  /// Builds one from a failed [res], falling back to [fallback] text.
  factory CommunityApiException.from(NetworkResponse res, String fallback) {
    final bodyMessage = res.body?['message'];
    final bodyCode = res.body?['code'];
    return CommunityApiException(
      (bodyMessage is String && bodyMessage.trim().isNotEmpty)
          ? bodyMessage
          : (res.errorMessage ?? fallback),
      code: res.errorCode ?? (bodyCode is String ? bodyCode : null),
      statusCode: res.statusCode,
    );
  }

  final String message;
  final String? code;
  final int? statusCode;

  /// The backend code of [error] if it is a [CommunityApiException].
  static String? codeOf(Object error) =>
      error is CommunityApiException ? error.code : null;

  @override
  String toString() => 'Exception: $message';
}

/// Error codes the community endpoints return (see the backend API guide).
abstract final class CommunityErrorCode {
  static const userNotFound = 'USER_NOT_FOUND';
  static const alreadyMember = 'ALREADY_MEMBER';
  static const invitePending = 'INVITE_PENDING';
  static const alreadyJoined = 'ALREADY_JOINED';
  static const duplicatePollOption = 'DUPLICATE_POLL_OPTION';
  static const optionHasVotes = 'OPTION_HAS_VOTES';
  static const notAllowed = 'NOT_ALLOWED';
  static const ownerCannotLeave = 'OWNER_CANNOT_LEAVE';
  static const notAMember = 'NOT_A_MEMBER';
  static const activityNotShareable = 'ACTIVITY_NOT_SHAREABLE';
  static const subscriptionRequired = 'SUBSCRIPTION_REQUIRED';
  static const alreadyReported = 'ALREADY_REPORTED';
  static const cannotReportOwn = 'CANNOT_REPORT_OWN';
}
