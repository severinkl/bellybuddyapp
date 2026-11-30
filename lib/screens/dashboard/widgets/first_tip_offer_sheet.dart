import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../providers/plus_provider.dart';
import '../../../providers/profile_provider.dart';
import '../../../widgets/buddy/buddy_ask_sheet.dart';
import '../../../widgets/common/weekly_tips_switch.dart';

/// The answer to the day-3 offer of a first tip.
enum FirstTipAnswer { yes, no }

/// The Buddy's day-3 offer of a first tip ([FirstTipOfferSheet]), over the
/// bottom bar: the answer, or null when dismissed.
Future<FirstTipAnswer?> showFirstTipOfferSheet(BuildContext context) =>
    showBuddySheet<FirstTipAnswer>(
      context,
      builder: (_) => const FirstTipOfferSheet(),
    );

/// The Buddy offers to make a first tip ([line]); the body ([body]) says
/// that „Ja, gern" switches the weekly tips on, what that sends, and where to
/// switch them off. While Plus is locked ([plusLockedProvider]) „Ja, gern"
/// leaves the weekly tips as they are, and the body says that the first tip
/// is free, the weekly ones are Plus, and what the first one sends: with the
/// weekly tips off core reads only the last 3 days' entries
/// and the profile's diet and intolerances ([bodyLocked]; also while a reload
/// leaves the state unknown: the offer opens only with the tips off, so the
/// text does not jump); with them already on (from earlier) also the
/// patterns, tests, rejected Alternativen, the avoid list, age band, sex and
/// ratings, as [WeeklyTipsSwitch.sentence] says ([bodyLockedTipsOn]).
/// Nothing is sent from here: the answer is the caller's.
class FirstTipOfferSheet extends ConsumerWidget {
  const FirstTipOfferSheet({super.key});

  static const yesKey = Key('first_tip_yes'), noKey = Key('first_tip_no');

  static const line =
      'Ich hab genug für deinen ersten Tipp! Soll ich ihn dir machen? ✨';
  static const body =
      'Dann schalte ich die wöchentlichen Tipps ein: jeden Montag 2–3 Tipps. '
      '${WeeklyTipsSwitch.sentence} Ausschalten kannst du sie jederzeit in den '
      'Einstellungen.';
  static const _free = 'Den ersten Tipp mach ich dir gratis.';
  static const _plus = 'Jeden Montag neue Tipps gibt\'s mit Belly Buddy Plus.';
  static const bodyLocked =
      '$_free Dafür schicke ich deine Einträge der letzten 3 Tage und deine '
      'Angaben zu Ernährung und Unverträglichkeiten an unseren KI-Dienst. '
      '$_plus';
  static const bodyLockedTipsOn = '$_free ${WeeklyTipsSwitch.sentence} $_plus';
  static const yes = 'Ja, gern', no = 'Nein, danke';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String text;
    if (!ref.watch(plusLockedProvider)) {
      text = body;
    } else if (ref.watch(weeklyTipsEnabledProvider) == true) {
      text = bodyLockedTipsOn;
    } else {
      text = bodyLocked;
    }
    return BuddyAskSheet(
      line: line,
      actions: BuddySheetActions(
        primaryKey: yesKey,
        primary: yes,
        onPrimary: () => Navigator.pop(context, FirstTipAnswer.yes),
        secondaryKey: noKey,
        secondary: no,
        onSecondary: () => Navigator.pop(context, FirstTipAnswer.no),
      ),
      child: BuddySheetText(text),
    );
  }
}
