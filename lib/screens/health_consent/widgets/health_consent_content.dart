import 'package:material_ui/material_ui.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../utils/url_utils.dart';

/// The GDPR Art. 9 health-data consent text and (unless [showCheckbox] is
/// false) the privacy policy link and the explicit-consent checkbox. The text
/// names no provider and no provider's country: the linked policy does. Shared by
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

  /// The heading both consent screens show above this content.
  static const title = 'Deine Einträge sind bei uns sicher';

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Damit Belly Buddy dir Muster und FODMAP-Hinweise zeigen kann, '
          'speichern wir deine Einträge:',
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
          'So passen wir darauf auf:',
          style: TextStyle(
            fontSize: AppTheme.fontSizeBody,
            fontWeight: FontWeight.w600,
            color: AppTheme.foreground,
          ),
        ),
        AppConstants.gap8,
        const HealthConsentBullet(
          'Deine Einträge liegen auf unseren Servern in Deutschland, '
          'übertragen wird alles verschlüsselt.',
          icon: Icons.lock_outline,
        ),
        const HealthConsentBullet(
          'Wir verkaufen deine Daten nicht und zeigen keine Werbung.',
          icon: Icons.block,
        ),
        const HealthConsentBullet(
          'Nur du siehst deine Einträge – außer du teilst sie selbst, etwa '
          'mit deiner Beraterin oder deinem Berater.',
          icon: Icons.person_outline,
        ),
        const HealthConsentBullet(
          'Du kannst deine Einwilligung jederzeit widerrufen, etwa indem du '
          'dein Konto in den Einstellungen löschst – dann löschen wir deine '
          'Einträge.',
          icon: Icons.delete_outline,
        ),
        AppConstants.gap12,
        const Text(
          'Fotos und Beschreibungen deiner Mahlzeiten wertet eine KI für uns '
          'aus – bei den wöchentlichen Tipps, „Für mich anpassen“ und im Chat '
          'mit dem Belly Buddy auch die dafür nötigen Einträge und deine '
          'Nachrichten, erst wenn du das einschaltest, antippst oder dem '
          'Buddy schreibst. Muster sind eine Beobachtung, kein medizinischer '
          'Befund.',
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
      'Ich willige ausdrücklich ein, dass meine Einträge, auch zu meiner '
      'Gesundheit, wie beschrieben verarbeitet werden.';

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

/// One line of a list in the consent copy, after [icon].
class HealthConsentBullet extends StatelessWidget {
  final String text;

  /// The leading icon; a check mark by default.
  final IconData icon;

  const HealthConsentBullet(
    this.text, {
    super.key,
    this.icon = Icons.check_circle_outline,
  });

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
          Icon(icon, size: AppConstants.iconSizeXs, color: AppTheme.primary),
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
