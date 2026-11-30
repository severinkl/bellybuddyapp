import 'package:material_ui/material_ui.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../utils/url_utils.dart';

/// The GDPR Art. 9 health-data consent text and (unless [showCheckbox] is
/// false) the privacy policy link and the explicit-consent checkbox. Shared by
/// the post-login [HealthConsentScreen] and the registration wizard's
/// consent step so both ask for the same consent with the same wording; the
/// wizard pins the [HealthConsentPrivacyLink] and the [HealthConsentCheckbox]
/// below the scrolling text instead ([showCheckbox] false).
class HealthConsentContent extends StatelessWidget {
  /// Whether the consent checkbox is ticked.
  final bool checked;

  /// Called with the new checkbox value; null disables the checkbox.
  final ValueChanged<bool>? onChanged;

  /// Whether the privacy policy link and the checkbox follow the text.
  final bool showCheckbox;

  /// Opens the links (`launchUrl`; tests record the launches).
  final UrlOpener openUrl;

  static const checkboxKey = HealthConsentCheckbox.checkboxKey;
  static const consentText = HealthConsentCheckbox.consentText;

  const HealthConsentContent({
    super.key,
    required this.checked,
    required this.onChanged,
    this.showCheckbox = true,
    this.openUrl = launchUrl,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Belly Buddy verarbeitet Gesundheitsdaten von dir, um dir '
          'Muster und FODMAP-Hinweise zu zeigen. Dazu gehören:',
          style: TextStyle(
            fontSize: AppTheme.fontSizeBody,
            color: AppTheme.foreground,
          ),
        ),
        AppConstants.gap8,
        const HealthConsentBullet('Mahlzeiten mit Fotos'),
        const HealthConsentBullet('Getränke'),
        const HealthConsentBullet('Bauchgefühl und Symptome'),
        const HealthConsentBullet('Toiletten-Einträge'),
        AppConstants.gap12,
        const Text(
          'Fotos und Beschreibungen deiner Mahlzeiten wertet ein '
          'KI-Dienstleister für uns aus. Für die wöchentlichen Tipps und „Für '
          'mich anpassen“ bekommt er nur die dafür nötigen Einträge und '
          'Angaben (bei den Tipps auch, was du gerade meidest, deine '
          'Altersgruppe und dein Geschlecht) – erst, wenn du das einschaltest '
          'bzw. antippst.',
          style: TextStyle(
            fontSize: AppTheme.fontSizeBody,
            color: AppTheme.foreground,
          ),
        ),
        HealthConsentProvidersLink(open: openUrl),
        AppConstants.gap8,
        const Text(
          'Muster rechnen wir ohne KI. Sie sind eine Beobachtung, kein '
          'medizinischer Befund.',
          style: TextStyle(
            fontSize: AppTheme.fontSizeBody,
            color: AppTheme.foreground,
          ),
        ),
        AppConstants.gap12,
        const Text(
          'Du kannst deine Einwilligung jederzeit widerrufen, indem du '
          'dein Konto in den Einstellungen löschst.',
          style: TextStyle(
            fontSize: AppTheme.fontSizeBody,
            color: AppTheme.mutedForeground,
          ),
        ),
        if (showCheckbox) ...[
          AppConstants.gap8,
          HealthConsentPrivacyLink(open: openUrl),
          AppConstants.gap8,
          HealthConsentCheckbox(checked: checked, onChanged: onChanged),
        ],
      ],
    );
  }
}

/// „Datenschutzerklärung lesen": opens the privacy policy.
class HealthConsentPrivacyLink extends StatelessWidget {
  const HealthConsentPrivacyLink({super.key, this.open = launchUrl});

  /// Opens the link (`launchUrl`; tests record the launches).
  final UrlOpener open;

  static const label = 'Datenschutzerklärung lesen';

  @override
  Widget build(BuildContext context) => _HealthConsentLink(
    label: label,
    url: AppConstants.privacyPolicyUrl,
    failureMessage: 'Die Datenschutzerklärung konnte nicht geöffnet werden.',
    open: open,
  );
}

/// „Wer das ist: Dienstleister": opens the list of service providers, which
/// names the KI-Dienstleister.
class HealthConsentProvidersLink extends StatelessWidget {
  const HealthConsentProvidersLink({super.key, this.open = launchUrl});

  /// Opens the link (`launchUrl`; tests record the launches).
  final UrlOpener open;

  static const label = 'Wer das ist: Dienstleister';

  @override
  Widget build(BuildContext context) => _HealthConsentLink(
    label: label,
    url: AppConstants.serviceProvidersUrl,
    failureMessage: 'Die Dienstleister-Seite konnte nicht geöffnet werden.',
    open: open,
  );
}

/// A link line under the consent copy: opens [url] in the browser.
class _HealthConsentLink extends StatelessWidget {
  const _HealthConsentLink({
    required this.label,
    required this.url,
    required this.failureMessage,
    required this.open,
  });

  final String label;
  final String url;
  final String failureMessage;
  final UrlOpener open;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => openExternalUrl(
          context,
          url,
          failureMessage: failureMessage,
          open: open,
        ),
        icon: const Icon(Icons.open_in_new, size: AppConstants.iconSizeXs),
        label: Text(label),
      ),
    );
  }
}

/// The explicit-consent checkbox with its statement.
class HealthConsentCheckbox extends StatelessWidget {
  const HealthConsentCheckbox({
    super.key,
    required this.checked,
    required this.onChanged,
  });

  /// Whether the box is ticked.
  final bool checked;

  /// Called with the new value; null disables the checkbox.
  final ValueChanged<bool>? onChanged;

  static const checkboxKey = Key('health_consent_checkbox');
  static const consentText =
      'Ich willige ausdrücklich ein, dass meine Gesundheitsdaten wie '
      'beschrieben verarbeitet werden.';

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return InkWell(
      borderRadius: BorderRadius.circular(AppConstants.radiusSm),
      onTap: onChanged == null ? null : () => onChanged(!checked),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            key: checkboxKey,
            value: checked,
            activeColor: AppTheme.primary,
            onChanged: onChanged == null ? null : (v) => onChanged(v ?? false),
          ),
          const Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: AppConstants.spacing12),
              child: Text(
                consentText,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeBody,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.foreground,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One line of a list in the consent copy, after a check icon.
class HealthConsentBullet extends StatelessWidget {
  final String text;

  const HealthConsentBullet(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: AppConstants.spacingXs,
        bottom: AppConstants.spacingXs,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.check_circle_outline,
            size: AppConstants.iconSizeXs,
            color: AppTheme.primary,
          ),
          const SizedBox(width: AppConstants.spacingSm),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: AppTheme.fontSizeBody,
                color: AppTheme.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
