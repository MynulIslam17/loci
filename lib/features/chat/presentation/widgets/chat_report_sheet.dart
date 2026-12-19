import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/app_error_messages.dart';
import 'package:loci/core/utils/show_snackbar.dart';

/// Report reasons, matching the server's `ReportReason` enum.
const List<(String, String)> chatReportReasons = [
  ('spam', 'Spam or scam'),
  ('harassment', 'Harassment or bullying'),
  ('hate_speech', 'Hate speech'),
  ('inappropriate_content', 'Inappropriate content'),
  ('impersonation', 'Pretending to be someone else'),
  ('other', 'Something else'),
];

/// Bottom sheet to report a user or a message. [onSubmit] performs the call;
/// the sheet shows progress, closes on success and keeps the input on error.
/// [offerBlock] adds a "Also block" switch, returned as true when on.
Future<bool?> showChatReportSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required Future<void> Function(String reason, String? details) onSubmit,
  String? offerBlockName,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ReportSheet(
      title: title,
      subtitle: subtitle,
      onSubmit: onSubmit,
      offerBlockName: offerBlockName,
    ),
  );
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({
    required this.title,
    required this.subtitle,
    required this.onSubmit,
    required this.offerBlockName,
  });

  final String title;
  final String subtitle;
  final Future<void> Function(String reason, String? details) onSubmit;
  final String? offerBlockName;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final RxnString _reason = RxnString();
  final RxBool _alsoBlock = false.obs;
  final RxBool _sending = false.obs;
  final RxString _detailsText = ''.obs;
  final TextEditingController _details = TextEditingController();

  @override
  void dispose() {
    _details.dispose();
    _reason.close();
    _alsoBlock.close();
    _sending.close();
    _detailsText.close();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason.value;
    if (reason == null || _sending.value) return;
    _sending.value = true;
    try {
      final text = _details.text.trim();
      await widget.onSubmit(reason, text.isEmpty ? null : text);
      if (!mounted) return;
      Navigator.pop(context, _alsoBlock.value);
      SnackbarService.success(
        'Thanks for letting us know. Our team will review it.',
        title: 'Report sent',
      );
    } catch (e) {
      if (mounted) _sending.value = false;
      SnackbarService.error(AppErrorMessages.sanitize(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    bool needsDetails() => _reason.value == 'other';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.outline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.title,
                  style: AppTextStyle.textLg(
                    color: scheme.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.subtitle,
                  style: AppTextStyle.textSm(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                Obx(
                  () => RadioGroup<String>(
                    groupValue: _reason.value,
                    onChanged: (v) {
                      if (!_sending.value) _reason.value = v;
                    },
                    child: Column(
                      children: [
                        for (final (value, label) in chatReportReasons)
                          RadioListTile<String>(
                            value: value,
                            contentPadding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            title: Text(
                              label,
                              style: AppTextStyle.textSm(
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Obx(
                  () => TextField(
                    controller: _details,
                    enabled: !_sending.value,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 1000,
                    onChanged: (v) => _detailsText.value = v,
                    textCapitalization: TextCapitalization.sentences,
                    style: AppTextStyle.textSm(color: scheme.onSurface),
                    decoration: InputDecoration(
                      hintText: needsDetails()
                          ? 'Tell us what happened (required)'
                          : 'Add details (optional)',
                      hintStyle: AppTextStyle.textSm(
                        color: scheme.onSurfaceVariant,
                      ),
                      filled: true,
                      fillColor: scheme.surfaceContainer,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                if (widget.offerBlockName != null)
                  Obx(
                    () => SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _alsoBlock.value,
                      onChanged: _sending.value
                          ? null
                          : (v) => _alsoBlock.value = v,
                      title: Text(
                        'Also block ${widget.offerBlockName}',
                        style: AppTextStyle.textSm(
                          color: scheme.onSurface,
                          weight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'They won’t be able to message you.',
                        style: AppTextStyle.textXs(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: Obx(
                    () => FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed:
                          _reason.value == null ||
                              _sending.value ||
                              (needsDetails() &&
                                  _detailsText.value.trim().isEmpty)
                          ? null
                          : _submit,
                      child: _sending.value
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: scheme.onError,
                              ),
                            )
                          : Text(
                              'Submit report',
                              style: AppTextStyle.textSm(
                                color: scheme.onError,
                                weight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
