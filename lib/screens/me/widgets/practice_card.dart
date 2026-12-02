import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/practice_info.dart';
import '../../../providers/practice_provider.dart';
import '../../../utils/url_utils.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/practice_logo.dart';

/// „Begleitet von" and the practice name on „Ich": the card of
/// [practiceProvider];
/// nothing while there is no practice (or it still loads). [openUrl] opens
/// the contact links (tests record them).
class PracticeCardSlot extends ConsumerWidget {
  const PracticeCardSlot({super.key, this.openUrl = launchUrl});

  final UrlOpener openUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final practice = ref.watch(practiceProvider).value;
    if (practice == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacing12),
      child: PracticeCard(practice: practice, openUrl: openUrl),
    );
  }
}

class PracticeCard extends StatelessWidget {
  const PracticeCard({
    super.key,
    required this.practice,
    this.openUrl = launchUrl,
  });

  static const phoneKey = Key('practice_phone');
  static const emailKey = Key('practice_email');
  static const websiteKey = Key('practice_website');
  static const terminKey = Key('practice_termin');

  static const _failed = 'Der Link konnte nicht geöffnet werden.';

  final PracticeInfo practice;
  final UrlOpener openUrl;

  /// „Fr., 4. Dez. · 10:00"; the time only when the practice sent one.
  static String terminLine(PracticeInfo p) {
    final at = p.nextTermin!;
    final day = DateFormat('E, d. MMM', 'de_DE').format(at);
    final time = p.terminHasTime
        ? ' · ${DateFormat.Hm('de_DE').format(at)}'
        : '';
    return 'Nächster Termin: $day$time';
  }

  static String _webUrl(String site) =>
      isHttpUrl(site) ? site : 'https://$site';

  static String _display(String site) =>
      site.replaceFirst(RegExp(r'^https?://'), '');

  @override
  Widget build(BuildContext context) {
    final contact = practice.contact;
    final termin = practice.nextTermin;
    final links = <Widget>[
      if (contact.phone != null)
        _ContactLink(
          key: phoneKey,
          icon: Icons.phone_outlined,
          label: contact.phone!,
          semantics: 'Praxis anrufen: ${contact.phone}',
          onTap: () => openExternalUrl(
            context,
            'tel:${contact.phone!.replaceAll(RegExp(r'[^0-9+]'), '')}',
            failureMessage: _failed,
            open: openUrl,
          ),
        ),
      if (contact.email != null)
        _ContactLink(
          key: emailKey,
          icon: Icons.mail_outline,
          label: contact.email!,
          semantics: 'E-Mail an die Praxis: ${contact.email}',
          onTap: () => openExternalUrl(
            context,
            'mailto:${contact.email}',
            failureMessage: _failed,
            open: openUrl,
          ),
        ),
      if (contact.website != null)
        _ContactLink(
          key: websiteKey,
          icon: Icons.language,
          label: _display(contact.website!),
          semantics: 'Website der Praxis öffnen: ${_display(contact.website!)}',
          onTap: () => openExternalUrl(
            context,
            _webUrl(contact.website!),
            failureMessage: _failed,
            open: openUrl,
          ),
        ),
    ];
    return BbCard(
      padding: AppConstants.paddingMd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppConstants.spacing12,
        children: [
          const Text('BEGLEITET VON', style: AppTheme.captionMutedStyle),
          Row(
            spacing: AppConstants.spacing12,
            children: [
              PracticeLogo(name: practice.name, url: practice.logoUrl),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(practice.name, style: AppTheme.cardTitleStyle),
                ),
              ),
            ],
          ),
          if (termin != null)
            Text(
              terminLine(practice),
              key: terminKey,
              style: AppTheme.bodyStyle.copyWith(fontWeight: FontWeight.w700),
            ),
          if (links.isNotEmpty)
            Wrap(
              spacing: AppConstants.spacingMd,
              runSpacing: AppConstants.spacingXs,
              children: links,
            ),
        ],
      ),
    );
  }
}

class _ContactLink extends StatelessWidget {
  const _ContactLink({
    super.key,
    required this.icon,
    required this.label,
    required this.semantics,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semantics;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppConstants.radiusSm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppConstants.minTapTarget,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AppConstants.spacing6,
            children: [
              Icon(
                icon,
                size: AppConstants.iconSizeSm,
                color: AppTheme.primaryText,
              ),
              Text(
                label,
                style: AppTheme.bodyStyle.copyWith(
                  color: AppTheme.primaryText,
                  decoration: TextDecoration.underline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
