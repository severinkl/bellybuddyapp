import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/practice_info.dart';
import '../../../providers/practice_provider.dart';
import '../../../utils/date_format_utils.dart';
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

  final PracticeInfo practice;
  final UrlOpener openUrl;

  /// „Fr., 4. Dez. · 10:00"; the time only when the practice sent one.
  static String terminLine(PracticeInfo p) {
    final at = p.nextTermin!;
    final time = p.terminHasTime ? ' · ${formatTime(at)}' : '';
    return 'Nächster Termin: ${formatWeekdayDayMonth(at)}$time';
  }

  static String _webUrl(String site) =>
      isHttpUrl(site) ? site : 'https://$site';

  static String _display(String site) =>
      site.replaceFirst(RegExp(r'^https?://'), '');

  @override
  Widget build(BuildContext context) {
    final contact = practice.contact;
    final termin = practice.nextTermin;
    Widget link(
      Key key,
      IconData icon,
      String? value,
      String semanticsPrefix, {
      required String url,
      String? label,
    }) => _ContactLink(
      key: key,
      icon: icon,
      label: label ?? value!,
      semantics: '$semanticsPrefix: ${label ?? value}',
      url: url,
      open: openUrl,
    );
    final links = <Widget>[
      if (contact.phone != null)
        link(
          phoneKey,
          Icons.phone_outlined,
          contact.phone,
          'Praxis anrufen',
          url: 'tel:${contact.phone!.replaceAll(RegExp(r'[^0-9+]'), '')}',
        ),
      if (contact.email != null)
        link(
          emailKey,
          Icons.mail_outline,
          contact.email,
          'E-Mail an die Praxis',
          url: 'mailto:${contact.email}',
        ),
      if (contact.website != null)
        link(
          websiteKey,
          Icons.language,
          contact.website,
          'Website der Praxis öffnen',
          url: _webUrl(contact.website!),
          label: _display(contact.website!),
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
  static const _failed = 'Der Link konnte nicht geöffnet werden.';

  const _ContactLink({
    super.key,
    required this.icon,
    required this.label,
    required this.semantics,
    required this.url,
    required this.open,
  });

  final IconData icon;
  final String label;
  final String semantics;
  final String url;
  final UrlOpener open;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        onTap: () =>
            openExternalUrl(context, url, failureMessage: _failed, open: open),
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
