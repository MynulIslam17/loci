import 'package:flutter/widgets.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/community/data/community_api_exception.dart';
import 'package:loci/shared/widgets/feed/report_content_sheet.dart';

/// Report a community post or comment: asks why, sends it with [send], then
/// says how it went. [what] is "post" or "comment".
Future<void> reportCommunityContent(
  BuildContext context, {
  required String what,
  required Future<void> Function(ReportChoice choice) send,
}) async {
  final choice = await showReportContentSheet(context, what: what);
  if (choice == null) return;
  try {
    await send(choice);
    SnackbarService.success(
      "Thanks for telling us. We'll review this $what.",
      title: 'Report sent',
    );
  } catch (e) {
    final message = reportErrorMessage(e, what);
    // Already reported: nothing went wrong, the first report still counts.
    if (CommunityApiException.codeOf(e) == CommunityErrorCode.alreadyReported) {
      SnackbarService.info(message, title: 'Already reported');
    } else {
      SnackbarService.error(message);
    }
  }
}

/// User-facing text for a failed report.
String reportErrorMessage(Object error, String what) {
  switch (CommunityApiException.codeOf(error)) {
    case CommunityErrorCode.alreadyReported:
      return "You've already reported this $what.";
    case CommunityErrorCode.cannotReportOwn:
      return "You can't report your own $what.";
  }
  if (error is CommunityApiException) return error.message;
  return "Couldn't send the report. Please try again.";
}
