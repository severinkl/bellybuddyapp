import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/dietitian_test_offer_provider.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_card.dart';

/// The test a dietitian offers through Connect ([dietitianTestOfferProvider]),
/// on Home and in the Muster: „Test von Julia Berger: Zwiebel ab 5.
/// Dezember", the optional note, „Annehmen" / „Ablehnen". Accepting starts
/// the normal test (its card takes over); an error shows core's message.
/// Nothing without an offer; its own gap below, so nothing is left then.
class DietitianTestOfferCard extends ConsumerStatefulWidget {
  const DietitianTestOfferCard({super.key});

  static const acceptKey = Key('dietitian_offer_accept');
  static const declineKey = Key('dietitian_offer_decline');
  static const noteKey = Key('dietitian_offer_note');

  @override
  ConsumerState<DietitianTestOfferCard> createState() => _State();
}

class _State extends ConsumerState<DietitianTestOfferCard> {
  bool _busy = false;

  Future<void> _answer({required bool accept}) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final error = await ref
        .read(dietitianTestOfferProvider.notifier)
        .answer(accept: accept);
    if (mounted) setState(() => _busy = false);
    if (error != null) showErrorSnackOn(messenger, error);
  }

  @override
  Widget build(BuildContext context) {
    final offer = ref.watch(dietitianTestOfferProvider).value;
    if (offer == null) return const SizedBox.shrink();
    final note = offer.note;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacingMd),
      child: BbCard(
        padding: AppConstants.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppConstants.spacing12,
          children: [
            Semantics(
              container: true,
              child: Text(
                'Test von ${offer.dietitianName}: ${offer.subject.name} '
                'ab ${formatDateLong(offer.startsOn)}',
                style: _titleStyle,
              ),
            ),
            if (note != null)
              Text(
                note,
                key: DietitianTestOfferCard.noteKey,
                style: _bodyStyle,
              ),
            Row(
              spacing: AppConstants.spacing12,
              children: [
                Expanded(
                  child: BbButton(
                    tapKey: DietitianTestOfferCard.acceptKey,
                    label: 'Annehmen',
                    compact: true,
                    isLoading: _busy,
                    onPressed: () => _answer(accept: true),
                  ),
                ),
                Expanded(
                  child: BbButton(
                    tapKey: DietitianTestOfferCard.declineKey,
                    label: 'Ablehnen',
                    compact: true,
                    isOutlined: true,
                    onPressed: _busy ? null : () => _answer(accept: false),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static const _titleStyle = TextStyle(
    fontSize: AppTheme.fontSizeSubtitle,
    fontWeight: FontWeight.w700,
    color: AppTheme.foreground,
  );

  static const _bodyStyle = AppTheme.bodyStyle;
}
