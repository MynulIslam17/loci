import 'dart:io';

import 'package:flutter/material.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:url_launcher/url_launcher.dart';

/// Apple's standard EULA. App Store Connect uses it as the License Agreement,
/// so it is the Terms of Use for App Store subscriptions.
final Uri appleStandardEulaUri = Uri.parse(
  'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/',
);

/// Loci's own terms, used for Google Play subscriptions.
final Uri lociTermsUri = Uri.parse('https://lociapp.io/terms');

/// The Privacy Policy URL set in App Store Connect and Google Play.
final Uri lociPrivacyUri = Uri.parse('https://lociapp.io/privacy');

const String openLegalLinkFailed =
    'Couldn\'t open the page. Please try again.';

/// Terms of Use link for the store that sells the subscription. Pure for
/// testing.
Uri termsOfUseUri({required bool isIOS}) =>
    isIOS ? appleStandardEulaUri : lociTermsUri;

/// Auto-renewal terms shown next to the purchase button, as App Store
/// Review Guideline 3.1.2 and Google Play require. Pure for testing.
String autoRenewDisclosure({required bool isIOS}) {
  final String account = isIOS ? 'Apple ID' : 'Google Play account';
  final String settings = isIOS
      ? 'your App Store account settings'
      : 'Google Play';
  return 'Payment is charged to your $account when you confirm the purchase. '
      'Your subscription renews automatically at the same price for the same '
      'period unless you cancel it at least 24 hours before the current '
      'period ends. You can manage or cancel it anytime in $settings.';
}

/// Auto-renewal terms plus Terms of Use (EULA) and Privacy Policy links, for
/// the bottom of the plans screen.
class SubscriptionLegalFooter extends StatelessWidget {
  const SubscriptionLegalFooter({super.key, this.isIOS, this.openUrl});

  /// Overrides [Platform.isIOS], for tests.
  final bool? isIOS;

  /// Overrides how a link is opened, for tests. Returns whether it opened.
  final Future<bool> Function(Uri uri)? openUrl;

  bool get _isIOS => isIOS ?? Platform.isIOS;

  Future<void> _open(Uri uri) async {
    bool opened = false;
    try {
      opened = await (openUrl ??
          (Uri u) => launchUrl(u, mode: LaunchMode.inAppBrowserView))(uri);
    } catch (_) {
      opened = false;
    }
    if (!opened) SnackbarService.error(openLegalLinkFailed);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colorScheme;
    final TextStyle linkStyle = AppTextStyle.textXs(
      color: colors.primary,
      weight: FontWeight.w600,
    ).copyWith(decoration: TextDecoration.underline);

    Widget link(String label, Uri uri) => InkWell(
      onTap: () => _open(uri),
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Text(label, style: linkStyle),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          autoRenewDisclosure(isIOS: _isIOS),
          textAlign: TextAlign.center,
          style: AppTextStyle.textXs(color: colors.onSurfaceVariant),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            link(
              _isIOS ? 'Terms of Use (EULA)' : 'Terms of Use',
              termsOfUseUri(isIOS: _isIOS),
            ),
            Text(
              '·',
              style: AppTextStyle.textXs(color: colors.onSurfaceVariant),
            ),
            link('Privacy Policy', lociPrivacyUri),
          ],
        ),
      ],
    );
  }
}
