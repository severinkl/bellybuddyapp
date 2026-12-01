import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/progress.dart';
import '../../../services/progress/progress_copy.dart';
import '../../../utils/date_format_utils.dart';
import '../../patterns/widgets/day_class_look.dart';

/// „Woche für Woche", newest first: a weekday header, then per week its
/// label and seven day cells (a class's fill; an active day without gut
/// feeling the logged fill; a day without entries an empty outline; a
/// future day nothing). Consecutive weeks without entries collapse into
/// one muted row; the [selected] week keeps its row. Then the legend.
class ProgressWeeks extends StatelessWidget {
  const ProgressWeeks({
    super.key,
    required this.weeks,
    required this.today,
    required this.selected,
  });

  /// Oldest first ([Progress.weeks]).
  final List<ProgressWeek> weeks;

  /// For the current week's label.
  final DateTime today;

  /// The highlighted week's index into [weeks].
  final int selected;

  /// A week's row, by its Monday.
  static Key weekKey(DateTime monday) =>
      ValueKey('progress_week_${monday.year}-${monday.month}-${monday.day}');

  /// A collapsed run's row, by its first Monday.
  static Key emptyRunKey(DateTime firstMonday) => ValueKey(
    'progress_empty_${firstMonday.year}-${firstMonday.month}-'
    '${firstMonday.day}',
  );

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    // Newest first; [i] runs from the newest week to the oldest.
    var i = weeks.length - 1;
    while (i >= 0) {
      if (_collapsible(i)) {
        final last = weeks[i].monday; // the newest of the run
        var j = i;
        while (j - 1 >= 0 && _collapsible(j - 1)) {
          j--;
        }
        final first = weeks[j].monday;
        rows.add(
          _EmptyRun(
            key: ProgressWeeks.emptyRunKey(first),
            first: first,
            last: last,
          ),
        );
        i = j - 1;
      } else {
        rows.add(
          _WeekRow(week: weeks[i], today: today, selected: i == selected),
        );
        i--;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppConstants.spacingSm,
      children: [
        Semantics(
          header: true,
          child: const Text(
            ProgressCopy.weeksTitle,
            style: TextStyle(
              fontSize: AppTheme.fontSizeSubtitleLG,
              fontWeight: FontWeight.w700,
              color: AppTheme.foreground,
            ),
          ),
        ),
        // Every day's label names its date; the weekdays would only repeat.
        ExcludeSemantics(
          child: _line(const SizedBox.shrink(), [
            for (final name in kWeekdayShortNames)
              Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeSM,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.mutedForeground,
                ),
              ),
          ]),
        ),
        ...rows,
        AppConstants.gap4,
        const _RasterLegend(),
      ],
    );
  }

  /// A week without entries folds into a run, unless it is the selected one
  /// or the current (last) one.
  bool _collapsible(int i) =>
      weeks[i].activeDays == 0 && i != selected && i != weeks.length - 1;
}

/// The raster's two non-class marks: an entry without a gut feeling, and no
/// entry.
class _RasterLegend extends StatelessWidget {
  const _RasterLegend();

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppConstants.spacing14,
      runSpacing: AppConstants.spacing6,
      children: [
        _item(
          const DayClassSwatch(dayClass: null, logged: true),
          ProgressCopy.legendLogged,
        ),
        _item(const DayClassSwatch(dayClass: null), ProgressCopy.legendNone),
      ],
    );
  }

  static Widget _item(Widget mark, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: AppConstants.spacing6,
    children: [
      mark,
      Flexible(
        child: Text(
          label,
          style: const TextStyle(
            fontSize: AppTheme.fontSizeCaptionLG,
            color: AppTheme.mutedForeground,
          ),
        ),
      ),
    ],
  );
}

Widget _line(Widget label, List<Widget> days) => Row(
  spacing: AppConstants.spacingXs,
  children: [
    SizedBox(width: AppConstants.progressWeekLabelWidth, child: label),
    for (final day in days) Expanded(child: day),
  ],
);

class _EmptyRun extends StatelessWidget {
  const _EmptyRun({super.key, required this.first, required this.last});

  final DateTime first;
  final DateTime last;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: AppConstants.spacingSm,
      children: [
        const ExcludeSemantics(
          child: Icon(
            Icons.remove,
            size: AppConstants.progressEmptyRunIconSize,
            color: AppTheme.mutedForeground,
          ),
        ),
        Expanded(
          child: Text(
            ProgressCopy.emptyRun(first, last),
            style: const TextStyle(
              fontSize: AppTheme.fontSizeCaptionLG,
              color: AppTheme.mutedForeground,
            ),
          ),
        ),
      ],
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.week,
    required this.today,
    required this.selected,
  });

  final ProgressWeek week;
  final DateTime today;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final label = Container(
      key: ProgressWeeks.weekKey(week.monday),
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spacing6,
        vertical: AppConstants.spacing2,
      ),
      decoration: BoxDecoration(
        color: selected ? AppTheme.secondary : null,
        borderRadius: BorderRadius.circular(AppConstants.radiusSm),
      ),
      child: Text(
        ProgressCopy.weekLabel(week.monday, today),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: AppTheme.fontSizeCaption,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          color: selected ? AppTheme.foreground : AppTheme.mutedForeground,
        ),
      ),
    );
    return _line(label, [for (final day in week.days) _DayCell(day)]);
  }
}

/// A day, read as „18. Nov: gut"; a future day is blank and silent.
class _DayCell extends StatelessWidget {
  const _DayCell(this.day);

  final ProgressDay day;

  @override
  Widget build(BuildContext context) {
    if (day.future) {
      return const SizedBox(height: AppConstants.progressDayCellHeight);
    }
    final look = dayClassLook(day.dayClass);
    final fill =
        look?.fill ?? (day.active ? AppTheme.dayLoggedNoFeeling : null);
    return Semantics(
      container: true,
      label: ProgressCopy.daySemantics(day),
      excludeSemantics: true,
      child: Container(
        height: AppConstants.progressDayCellHeight,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(AppConstants.radiusSm),
          border: fill == null ? dayNoneBorder : null,
        ),
      ),
    );
  }
}
