import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../providers/dietitian_test_offer_provider.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/error_copy.dart';
import 'bb_button.dart';
import 'bb_card.dart';
import 'practice_logo.dart';

/// The test a dietitian offers through Connect ([dietitianTestOfferProvider]),
/// on Home and in the Muster: „Test von Julia Berger: Zwiebel ab 5.
/// Dezember 2026", the optional note, „Annehmen" / „Ablehnen". Accepting
/// starts the normal test (its card takes over); an error shows core's
/// message. Nothing without an offer; its own gap below, so nothing is left
/// then.
class DietitianTestOfferCard extends ConsumerWidget {
  const DietitianTestOfferCard({super.key});

  static const acceptKey = Key('dietitian_offer_accept');
  static const declineKey = Key('dietitian_offer_decline');
  static const noteKey = Key('dietitian_offer_note');
  static const logoKey = Key('dietitian_offer_logo');

  /// Shown when core sends no name.
  static const _fallbackName = 'Deine Ernährungsberatung';

  Future<void> _answer(
    BuildContext context,
    WidgetRef ref, {
    required bool accept,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await ref
        .read(dietitianTestOfferProvider.notifier)
        .answer(accept: accept);
    if (error != null) showErrorSnackOn(messenger, error);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offer = ref.watch(shownDietitianTestOfferProvider);
    if (offer == null) return const SizedBox.shrink();
    final answering = ref.watch(dietitianTestOfferAnsweringProvider);
    final busy = answering != null;
    final note = offer.note;
    final badgeName = offer.practiceName ?? offer.dietitianName;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacingMd),
      child: BbCard(
        padding: AppConstants.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppConstants.spacing12,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppConstants.spacing12,
              children: [
                if (badgeName != null || offer.logoUrl != null)
                  PracticeLogo(
                    key: logoKey,
                    name: badgeName ?? '',
                    url: offer.logoUrl,
                    size: AppConstants.iconBadgeXs,
                    radius: AppConstants.radiusSm,
                    fontSize: AppTheme.fontSizeSM,
                  ),
                Expanded(
                  child: Semantics(
                    container: true,
                    child: Text(
                      'Test von ${offer.dietitianName ?? _fallbackName}: '
                      '${offer.subject.name} ab '
                      '${formatDateLong(offer.startsOn)}',
                      style: AppTheme.cardTitleStyle,
                    ),
                  ),
                ),
              ],
            ),
            if (note != null)
              Text(
                note,
                key: DietitianTestOfferCard.noteKey,
                style: AppTheme.bodyStyle,
              ),
            Row(
              spacing: AppConstants.spacing12,
              children: [
                Expanded(
                  child: BbButton(
                    tapKey: acceptKey,
                    label: 'Annehmen',
                    compact: true,
                    isLoading: answering == true,
                    onPressed: busy
                        ? null
                        : () => _answer(context, ref, accept: true),
                  ),
                ),
                Expanded(
                  child: BbButton(
                    tapKey: declineKey,
                    label: 'Ablehnen',
                    compact: true,
                    isOutlined: true,
                    isLoading: answering == false,
                    onPressed: busy
                        ? null
                        : () => _answer(context, ref, accept: false),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
