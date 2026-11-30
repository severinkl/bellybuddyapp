import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/alternative_choice.dart';
import '../../../models/replacement_ingredient.dart';
import '../../../providers/alternative_choices_provider.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/buddy/buddy_ask_sheet.dart';
import '../../../widgets/common/bb_button.dart';
import '../../ingredient_suggestions/widgets/alternative_feedback_sheet.dart';

/// The Buddy's follow-up words (spec §9).
abstract final class TriedFollowUpCopy {
  /// „Du hast Kiwi statt Banane probiert. Wie war's?"
  static String line(AlternativeChoice c) =>
      'Du hast ${c.replacementName} statt ${c.ingredientName} probiert. '
      'Wie war\'s?';

  static const notYet = 'Weiß noch nicht';
}

/// The Buddy asks how [choice] went ([TriedFollowUpSheet]). Pops the
/// answer: „Passt für mich" ([AlternativeChoiceKind.fits]), „Passt nicht
/// für mich" ([AlternativeChoiceKind.skip]); „Weiß noch nicht" or
/// dismissed: null.
Future<AlternativeChoiceKind?> showTriedFollowUpSheet(
  BuildContext context, {
  required AlternativeChoice choice,
}) => showBuddySheet<AlternativeChoiceKind>(
  context,
  builder: (_) => TriedFollowUpSheet(choice: choice),
);

/// Asks [choice]'s follow-up in a sheet, then stores the answer
/// ([AlternativeChoicesNotifier.choose]): the pair leaves „Probiere ich".
/// „Weiß noch nicht" stores nothing (it stays). A write that fails says so
/// in a SnackBar ([AlternativeVerdictCopy.failed]).
Future<void> followUpTried(
  BuildContext context,
  WidgetRef ref, {
  required AlternativeChoice choice,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final notifier = ref.read(alternativeChoicesProvider.notifier);
  final kind = await showTriedFollowUpSheet(context, choice: choice);
  if (kind == null) return;
  final ok = await notifier.choose(
    ingredientId: choice.ingredientId,
    ingredientName: choice.ingredientName,
    replacement: ReplacementIngredient(
      id: choice.replacementId,
      name: choice.replacementName,
    ),
    kind: kind,
  );
  if (!ok && messenger != null) {
    showErrorSnackOn(messenger, AlternativeVerdictCopy.failed);
  }
}

/// „Du hast Kiwi statt Banane probiert. Wie war's?" with „Passt für mich",
/// „Passt nicht für mich" and „Weiß noch nicht".
class TriedFollowUpSheet extends StatelessWidget {
  const TriedFollowUpSheet({super.key, required this.choice});

  final AlternativeChoice choice;

  static const fitsKey = Key('tried_follow_up_fits');
  static const skipKey = Key('tried_follow_up_skip');
  static const notYetKey = Key('tried_follow_up_not_yet');

  @override
  Widget build(BuildContext context) {
    return BuddyAskSheet(
      line: TriedFollowUpCopy.line(choice),
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BbButton(
            tapKey: fitsKey,
            label: AlternativeVerdictCopy.fits,
            onPressed: () => Navigator.pop(context, AlternativeChoiceKind.fits),
          ),
          AppConstants.gap8,
          BbButton(
            tapKey: skipKey,
            label: AlternativeVerdictCopy.skip,
            isOutlined: true,
            onPressed: () => Navigator.pop(context, AlternativeChoiceKind.skip),
          ),
          AppConstants.gap8,
          TextButton(
            key: notYetKey,
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.mutedForeground,
              minimumSize: AppConstants.minTapSize,
            ),
            child: const Text(TriedFollowUpCopy.notYet),
          ),
        ],
      ),
    );
  }
}
