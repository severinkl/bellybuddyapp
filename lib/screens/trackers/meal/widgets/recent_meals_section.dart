import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../services/meals/recent_meals.dart';
import '../../../../widgets/common/bb_button.dart';
import '../../../../widgets/common/bb_card.dart';
import '../../../../widgets/common/bb_tap_area.dart';

/// „Zuletzt gegessen": the [meals] to log again, one row each (title,
/// ingredients, „Oft um diese Zeit" when [RecentMeal.usual]). Tapping a row
/// fills the tracker with it ([onFill]); its „Nochmal" logs it right away
/// ([onRepeat]). While one is saved ([saving]) it shows the spinner and no
/// other „Nochmal" reacts. Nothing at all when [meals] is empty; otherwise
/// it keeps [AppConstants.spacingMd] below itself.
class RecentMealsSection extends StatelessWidget {
  const RecentMealsSection({
    super.key,
    required this.meals,
    required this.onFill,
    required this.onRepeat,
    this.saving,
    this.enabled = true,
  });

  final List<RecentMeal> meals;
  final ValueChanged<RecentMeal> onFill;
  final ValueChanged<RecentMeal> onRepeat;

  /// The meal whose „Nochmal" is saving.
  final RecentMeal? saving;

  /// False while the tracker saves or analyses: rows and buttons rest.
  final bool enabled;

  static const title = 'Zuletzt gegessen';
  static const usualLabel = 'Oft um diese Zeit';

  /// The [index]th row's „Nochmal" (what tests tap).
  static Key repeatKey(int index) => Key('recent_meal_repeat_$index');

  /// The [index]th row's own tap area.
  static Key rowKey(int index) => Key('recent_meal_row_$index');

  @override
  Widget build(BuildContext context) {
    if (meals.isEmpty) return const SizedBox.shrink();
    final busy = saving != null || !enabled;
    final section = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: const Text(
            title,
            style: TextStyle(
              fontSize: AppTheme.fontSizeSubtitle,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        AppConstants.gap8,
        for (final (i, meal) in meals.indexed) ...[
          if (i > 0) AppConstants.gap8,
          _RecentMealRow(
            meal: meal,
            rowKey: rowKey(i),
            repeatKey: repeatKey(i),
            saving: identical(meal, saving),
            onFill: busy ? null : () => onFill(meal),
            onRepeat: busy ? null : () => onRepeat(meal),
          ),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacingMd),
      child: section,
    );
  }
}

class _RecentMealRow extends StatelessWidget {
  const _RecentMealRow({
    required this.meal,
    required this.rowKey,
    required this.repeatKey,
    required this.saving,
    required this.onFill,
    required this.onRepeat,
  });

  final RecentMeal meal;
  final Key rowKey;
  final Key repeatKey;
  final bool saving;
  final VoidCallback? onFill;
  final VoidCallback? onRepeat;

  @override
  Widget build(BuildContext context) {
    final summary = meal.summary;
    return BbCard(
      padding: const EdgeInsets.only(
        left: AppConstants.spacing12,
        right: AppConstants.spacingSm,
      ),
      radius: AppConstants.radiusMd,
      borderWidth: AppConstants.borderWidthDefault,
      child: Row(
        children: [
          Expanded(
            child: BbTapArea(
              tapKey: rowKey,
              onTap: onFill,
              label: [
                meal.title,
                summary,
                if (meal.usual) RecentMealsSection.usualLabel,
              ].where((s) => s.isNotEmpty).join(', '),
              hint: 'In die Mahlzeit übernehmen',
              excludeChild: true,
              child: Container(
                // The full width: the tap area centres a narrower child, so
                // a short title and summary sat indented.
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: AppConstants.spacingSm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      meal.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppTheme.fontSizeBody,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (summary.isNotEmpty)
                      Text(
                        summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppTheme.fontSizeCaptionLG,
                          color: AppTheme.mutedForeground,
                        ),
                      ),
                    if (meal.usual)
                      const Text(
                        RecentMealsSection.usualLabel,
                        style: TextStyle(
                          fontSize: AppTheme.fontSizeCaption,
                          color: AppTheme.mutedForeground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: AppConstants.spacingSm),
          // Room above and below: the pill's outline is as tall as a
          // two-line row and sat on the card's own border.
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: AppConstants.spacingSm,
            ),
            child: BbButton(
              tapKey: repeatKey,
              label: 'Nochmal',
              semanticLabel: '${meal.title} nochmal eintragen',
              compact: true,
              isOutlined: true,
              isLoading: saving,
              onPressed: onRepeat,
            ),
          ),
        ],
      ),
    );
  }
}
