import 'package:flutter/material.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';

/// Why a post or comment is reported. [value] is the API's `reason`.
enum ReportReason {
  spam('spam', 'Spam'),
  harassment('harassment', 'Harassment or bullying'),
  hateSpeech('hate_speech', 'Hate speech'),
  inappropriate('inappropriate_content', 'Inappropriate content'),
  impersonation('impersonation', 'Pretending to be someone else'),
  other('other', 'Something else');

  const ReportReason(this.value, this.label);

  final String value;
  final String label;
}

/// What the user chose in [showReportContentSheet].
class ReportChoice {
  const ReportChoice(this.reason, {this.details});

  final ReportReason reason;

  /// Optional note for the reviewers (max 1000 characters).
  final String? details;
}

/// Asks why [what] ("post" or "comment") is being reported. Null when the
/// user closes the sheet.
Future<ReportChoice?> showReportContentSheet(
  BuildContext context, {
  required String what,
}) {
  return showModalBottomSheet<ReportChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ReportContentSheet(what: what),
  );
}

class _ReportContentSheet extends StatefulWidget {
  const _ReportContentSheet({required this.what});

  final String what;

  @override
  State<_ReportContentSheet> createState() => _ReportContentSheetState();
}

class _ReportContentSheetState extends State<_ReportContentSheet> {
  ReportReason? _reason;
  final _details = TextEditingController();

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = _reason;
    if (reason == null) return;
    final details = _details.text.trim();
    Navigator.pop(
      context,
      ReportChoice(reason, details: details.isEmpty ? null : details),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: colors.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              'Report ${widget.what}',
              style: AppTextStyle.textLg(
                weight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              "Why are you reporting this ${widget.what}? The Loci team "
              "reviews every report. The author isn't told who reported it.",
              style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            RadioGroup<ReportReason>(
              groupValue: _reason,
              onChanged: (r) => setState(() => _reason = r),
              child: Column(
                children: [
                  for (final r in ReportReason.values)
                    RadioListTile<ReportReason>(
                      value: r,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(r.label),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _details,
              maxLength: 1000,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: 'Add details (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _reason == null ? null : _submit,
                child: const Text('Send report'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
