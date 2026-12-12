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
import '../../../widgets/common/bb_tap_area.dart';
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
      // The gap to the first group below; nothing without a practice.
      padding: const EdgeInsets.only(bottom: AppConstants.spacingLg),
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

  @override
  Widget build(BuildContext context) {
    final contact = practice.contact;
    final termin = practice.nextTermin;
    final phoneUrl = contact.phoneDialUrl;
    final websiteUrl = contact.websiteUrl;
    final links = <Widget>[
      if (contact.phone != null && phoneUrl != null)
        _ContactLink(
          key: phoneKey,
          icon: Icons.phone_outlined,
          label: contact.phone!,
          semanticsPrefix: 'Praxis anrufen',
          url: phoneUrl,
          open: openUrl,
        )
      else if (contact.phone != null)
        Text(contact.phone!, style: AppTheme.bodyStyle),
      if (contact.email != null)
        _ContactLink(
          key: emailKey,
          icon: Icons.mail_outline,
          label: contact.email!,
          semanticsPrefix: 'E-Mail an die Praxis',
          url: 'mailto:${contact.email}',
          open: openUrl,
        ),
      if (contact.website != null && websiteUrl != null)
        _ContactLink(
          key: websiteKey,
          icon: Icons.language,
          label: contact.websiteDisplay!,
          semanticsPrefix: 'Website der Praxis öffnen',
          url: websiteUrl,
          open: openUrl,
        )
      else if (contact.website != null)
        Text(contact.website!, style: AppTheme.bodyStyle),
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
    required this.semanticsPrefix,
    required this.url,
    required this.open,
  });

  static const _failed = 'Der Link konnte nicht geöffnet werden.';

  final IconData icon;
  final String label;
  final String semanticsPrefix;
  final String url;
  final UrlOpener open;

  @override
  Widget build(BuildContext context) {
    return BbTapArea(
      onTap: () =>
          openExternalUrl(context, url, failureMessage: _failed, open: open),
      label: '$semanticsPrefix: $label',
      excludeChild: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppConstants.spacing6,
        children: [
          Icon(
            icon,
            size: AppConstants.iconSizeSm,
            color: AppTheme.primaryText,
          ),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.bodyStyle.copyWith(
                color: AppTheme.primaryText,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
