import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/alternative_choice.dart';
import '../../../models/replacement_ingredient.dart';
import '../../../providers/alternative_choices_provider.dart';
import '../../../services/daily_review/daily_review_copy.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/common/bb_button.dart';
import 'alternative_feedback_sheet.dart';

/// „Probiere ich": the alternatives the user saved to try, newest first,
/// each with its answers „Passt für mich" / „Passt nicht für mich" (the
/// row then leaves the list) and × „Nicht mehr merken". Absent without
/// any.
class TriedAlternativesSection extends ConsumerWidget {
  const TriedAlternativesSection({super.key});

  /// The „Passt für mich" of the row [choiceId].
  static Key fitsKey(String choiceId) => Key('tried_fits_$choiceId');

  /// The „Passt nicht für mich" of the row [choiceId].
  static Key skipKey(String choiceId) => Key('tried_skip_$choiceId');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tried = ref.watch(triedAlternativesProvider);
    if (tried.isEmpty) return const SizedBox.shrink();

    // Many rows scroll within a share of the screen, not push the list away.
    final maxHeight =
        MediaQuery.sizeOf(context).height * AppConstants.listMaxHeightFraction;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppConstants.spacingMd,
        AppConstants.spacingSm,
        AppConstants.spacingMd,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            DailyReviewCopy.tryIt,
            style: TextStyle(
              fontSize: AppTheme.fontSizeSubtitle,
              fontWeight: FontWeight.w600,
              color: AppTheme.foreground,
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final c in tried) _TriedRow(c, key: ValueKey(c.id)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// „Kiwi statt Banane", its two answers and ×; a write that fails says so
/// in a SnackBar (the list is as before).
class _TriedRow extends ConsumerWidget {
  const _TriedRow(this.choice, {super.key});

  final AlternativeChoice choice;

  /// Runs [write]; false from it: [failed] in a SnackBar.
  static Future<void> _write(
    BuildContext context,
    Future<bool> Function() write, {
    required String failed,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await write()) {
      showErrorSnackOn(messenger, failed);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = choice;
    final notifier = ref.read(alternativeChoicesProvider.notifier);
    // A pending row has no stored row to answer yet.
    final ready = !c.isPending;
    void answer(AlternativeChoiceKind kind) => _write(
      context,
      () => notifier.choose(
        ingredientId: c.ingredientId,
        ingredientName: c.ingredientName,
        replacement: ReplacementIngredient(
          id: c.replacementId,
          name: c.replacementName,
        ),
        kind: kind,
      ),
      failed: AlternativeVerdictCopy.failed,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${c.replacementName} statt ${c.ingredientName}',
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeBody,
                  color: AppTheme.foreground,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: DailyReviewCopy.forget,
              onPressed: () => _write(
                context,
                () => notifier.remove(c.id),
                failed: DailyReviewCopy.failed,
              ),
            ),
          ],
        ),
        Wrap(
          spacing: AppConstants.spacingSm,
          runSpacing: AppConstants.spacingXs,
          children: [
            BbButton(
              tapKey: TriedAlternativesSection.fitsKey(c.id),
              label: AlternativeVerdictCopy.fits,
              isOutlined: true,
              compact: true,
              onPressed: ready
                  ? () => answer(AlternativeChoiceKind.fits)
                  : null,
            ),
            BbButton(
              tapKey: TriedAlternativesSection.skipKey(c.id),
              label: AlternativeVerdictCopy.skip,
              isOutlined: true,
              compact: true,
              onPressed: ready
                  ? () => answer(AlternativeChoiceKind.skip)
                  : null,
            ),
          ],
        ),
        AppConstants.gap8,
      ],
    );
  }
}
