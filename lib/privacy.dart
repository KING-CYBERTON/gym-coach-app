import 'package:url_launcher/url_launcher.dart';

/// Google Play doesn't let the app open a page that leads to a payment, so this
/// page must never link to the billing page on the same website.
final _privacyPolicy = Uri.parse('https://gym-coach-dd1c5.web.app/privacy');

Future<void> openPrivacyPolicy() async {
  await launchUrl(_privacyPolicy, mode: LaunchMode.externalApplication);
}
