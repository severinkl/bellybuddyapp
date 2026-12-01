import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../models/progress.dart';
import '../../../services/progress/progress_copy.dart';
import '../../../utils/date_format_utils.dart';
import '../../patterns/widgets/day_class_look.dart';

/// The window's weeks as stacked columns, oldest left: per week its seven
/// days as good (bottom), medium and hard (top) fills, the rest empty. A
/// tap selects a week; month labels run under the columns.
class ProgressColumns extends StatelessWidget {
  const ProgressColumns({
    super.key,
    required this.weeks,
    required this.selected,
    required this.onSelect,
    required this.today,
  });

  /// Oldest first ([Progress.weeks]).
  final List<ProgressWeek> weeks;

  /// The selected week's index, if any.
  final int? selected;

  final ValueChanged<int> onSelect;

  /// For the weeks' labels.
  final DateTime today;

  /// A week's column, by its index.
  static Key columnKey(int index) => ValueKey('progress_column_$index');

  static const _slots = 7;

  /// The month a column's label names: the first column of each month, and
  /// „jetzt" for the last.
  String? _monthLabel(int i) {
    if (i == weeks.length - 1) return ProgressCopy.nowLabel;
    final month = weeks[i].monday.month;
    if (i == 0 || weeks[i - 1].monday.month != month) {
      return kMonthShortNames[month - 1];
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppConstants.spacing6,
      children: [
        for (final (i, w) in weeks.indexed)
          Expanded(
            child: Semantics(
              label: ProgressCopy.columnSemantics(w, today),
              button: true,
              selected: i == selected,
              excludeSemantics: true,
              onTap: () => onSelect(i),
              child: GestureDetector(
                key: columnKey(i),
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(i),
                child: Column(
                  spacing: AppConstants.spacingXs,
                  children: [
                    _Column(week: w, selected: i == selected),
                    SizedBox(
                      height: AppTheme.fontSizeSM * AppTheme.lineHeightSnug,
                      child: Text(
                        _monthLabel(i) ?? '',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: const TextStyle(
                          fontSize: AppTheme.fontSizeSM,
                          color: AppTheme.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({required this.week, required this.selected});

  final ProgressWeek week;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final empty = ProgressColumns._slots - week.rated;
    return Container(
      height: AppConstants.progressColumnsHeight,
      padding: const EdgeInsets.all(AppConstants.spacingXs),
      decoration: BoxDecoration(
        color: selected ? AppTheme.secondary : null,
        borderRadius: BorderRadius.circular(AppConstants.radiusSm),
      ),
      child: Column(
        spacing: AppConstants.spacing2,
        children: [
          if (empty > 0) Spacer(flex: empty),
          for (final (c, n) in [
            (DayClass.hard, week.hard),
            (DayClass.medium, week.medium),
            (DayClass.good, week.good),
          ])
            if (n > 0)
              Expanded(
                flex: n,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: dayClassLook(c)!.fill,
                    borderRadius: BorderRadius.circular(AppConstants.radiusXs),
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
        ],
      ),
    );
  }
}
