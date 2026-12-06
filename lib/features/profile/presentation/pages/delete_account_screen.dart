import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/dialog_helper.dart';
import 'package:loci/features/profile/domain/services/profile_service.dart';
import 'package:loci/features/profile/presentation/controllers/delete_account_controller.dart';
import 'package:loci/shared/widgets/custom_appbar.dart';
import 'package:loci/shared/widgets/custom_button.dart';
import 'package:loci/shared/widgets/custom_text_field.dart';

/// Step 1 explains what deletion means and sends a code to the account's
/// email; step 2 takes the code. Works for password, Google and Apple
/// accounts alike.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _feedback = TextEditingController();
  final _code = TextEditingController();
  final _codeForm = GlobalKey<FormState>();

  final DeleteAccountController _controller =
      Get.find<DeleteAccountController>();

  @override
  void dispose() {
    _feedback.dispose();
    _code.dispose();
    super.dispose();
  }

  void _confirm() {
    if (!_codeForm.currentState!.validate()) return;
    showDeleteDialog(
      context: context,
      title: 'Delete account?',
      message:
          'You will be signed out and your account will be deleted in 30 days. '
          'Sign in again before then to keep it.',
      confirmLabel: 'Delete',
      onDelete: () => _controller.confirm(_code.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const CustomAppbar(title: 'Delete Account'),
      body: SafeArea(
        child: Obx(() {
          final request = _controller.request.value;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            child: request == null
                ? _intro(context)
                : _codeStep(context, request),
          );
        }),
      ),
    );
  }

  Widget _intro(BuildContext context) {
    final colors = context.colorScheme;
    final body = AppTextStyle.textSm(color: colors.onSurfaceVariant);
    final heading = AppTextStyle.textMd(
      color: colors.onSurface,
      weight: FontWeight.w700,
    );
    Widget bullet(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('•  ', style: body),
          Expanded(child: Text(text, style: body)),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('What happens', style: heading),
        const SizedBox(height: 10),
        bullet("We email you a 6-digit code to confirm it's you."),
        bullet(
          'After you confirm, you are signed out and your account is deleted in 30 days.',
        ),
        bullet('Changed your mind? Sign in again within 30 days to cancel.'),
        bullet(
          'We then delete your profile, posts, comments, connections, community '
          'memberships and check-ins, and any business you own with its community.',
        ),
        bullet(
          'Messages you sent stay with the people you sent them to, shown as from "Deleted user".',
        ),
        const SizedBox(height: 12),
        _subscriptionNote(context),
        const SizedBox(height: 20),
        Text('Why are you leaving? (optional)', style: heading),
        const SizedBox(height: 8),
        Obx(
          () => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in DeletionReason.values)
                ChoiceChip(
                  label: Text(r.label),
                  selected: _controller.reason.value == r,
                  onSelected: (on) => _controller.reason.value = on ? r : null,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CustomTextField(
          controller: _feedback,
          hintText: 'Anything we could do better? (optional)',
          maxLine: 3,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          borderColor: colors.outline,
        ),
        const SizedBox(height: 24),
        Obx(
          () => CustomButton(
            text: 'Send code',
            textColor: colors.onError,
            backgroundColor: colors.error,
            isLoading: _controller.isLoading,
            onPressed: () => _controller.sendCode(feedback: _feedback.text),
          ),
        ),
      ],
    );
  }

  Widget _codeStep(BuildContext context, AccountDeletionRequest request) {
    final colors = context.colorScheme;
    return Form(
      key: _codeForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Enter the code',
            style: AppTextStyle.textMd(
              color: colors.onSurface,
              weight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            request.email.isEmpty
                ? 'We sent a 6-digit code to your email. It works for 10 minutes.'
                : 'We sent a 6-digit code to ${request.email}. It works for 10 minutes.',
            style: AppTextStyle.textSm(color: colors.onSurfaceVariant),
          ),
          if (request.storeProvider != null) ...[
            const SizedBox(height: 16),
            _storeWarning(context, request.storeProvider!),
          ],
          const SizedBox(height: 16),
          CustomTextField(
            controller: _code,
            hintText: '6-digit code',
            keyboardType: TextInputType.number,
            maxLength: 6,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            borderColor: colors.outline,
            validator: (v) => RegExp(r'^\d{6}$').hasMatch(v?.trim() ?? '')
                ? null
                : 'Enter the 6-digit code',
          ),
          const SizedBox(height: 20),
          Obx(
            () => CustomButton(
              text: 'Delete my account',
              textColor: colors.onError,
              backgroundColor: colors.error,
              isLoading: _controller.isLoading,
              onPressed: _confirm,
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: () {
                _code.clear();
                _controller.sendCode(feedback: _feedback.text);
              },
              child: const Text('Send a new code'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _subscriptionNote(BuildContext context) {
    final colors = context.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        'Deleting your account does not cancel a subscription bought in the '
        'App Store or Google Play. Cancel it in your store account settings.',
        style: AppTextStyle.textXs(
          color: colors.onSurfaceVariant,
          weight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _storeWarning(BuildContext context, String provider) {
    final colors = context.colorScheme;
    final store = provider == 'google' ? 'Google Play' : 'the App Store';
    final where = provider == 'google'
        ? 'Google Play > Payments & subscriptions'
        : 'Settings > your name > Subscriptions';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        'You still have a subscription from $store that will keep renewing. '
        'Cancel it in $where, or you will keep being charged.',
        style: AppTextStyle.textSm(
          color: colors.onErrorContainer,
          weight: FontWeight.w600,
        ),
      ),
    );
  }
}
