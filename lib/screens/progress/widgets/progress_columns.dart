import 'dart:math' as math;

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

  /// The selected week's index.
  final int selected;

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

  static const _labelStyle = TextStyle(
    fontSize: AppTheme.fontSizeSM,
    color: AppTheme.mutedForeground,
  );

  /// A month label's key, by its column's index.
  static Key monthKey(int index) => ValueKey('progress_month_$index');

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppConstants.spacingXs,
      children: [
        Row(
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
                    child: _Column(week: w, selected: i == selected),
                  ),
                ),
              ),
          ],
        ),
        ExcludeSemantics(child: _MonthLabels(columns: this)),
      ],
    );
  }
}

/// The month labels under the columns, each at its column's left edge
/// („jetzt" at the right edge). Sized by the text scale; a label that would
/// run into the next one is left out, „jetzt" always stays.
class _MonthLabels extends StatelessWidget {
  const _MonthLabels({required this.columns});

  final ProgressColumns columns;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(
      context,
    ).style.merge(ProgressColumns._labelStyle);
    final style = MediaQuery.boldTextOf(context)
        ? base.merge(const TextStyle(fontWeight: FontWeight.bold))
        : base;
    final direction = Directionality.of(context);
    final n = columns.weeks.length;
    Size measure(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    }

    final height = measure(ProgressCopy.nowLabel).height;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final step = (width + AppConstants.spacing6) / n;
        // Right to left: „jetzt" first, then every label that still fits
        // before the one to its right.
        final placed = <(int, String, double)>[];
        var limit = width;
        for (var i = n - 1; i >= 0; i--) {
          final text = columns._monthLabel(i);
          if (text == null) continue;
          final w = measure(text).width;
          // „jetzt" always stays, even where it no longer fits.
          final x = i == n - 1 ? math.max(0.0, width - w) : i * step;
          if (x < 0) continue;
          if (x + w + AppConstants.spacingXs > limit && i != n - 1) continue;
          placed.add((i, text, x));
          limit = x;
        }
        return SizedBox(
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (i, text, x) in placed)
                Positioned(
                  left: x,
                  child: Text(
                    text,
                    key: ProgressColumns.monthKey(i),
                    maxLines: 1,
                    softWrap: false,
                    style: ProgressColumns._labelStyle,
                  ),
                ),
            ],
          ),
        );
      },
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
