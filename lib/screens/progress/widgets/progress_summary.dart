import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../models/progress.dart';
import '../../../services/progress/progress_copy.dart';
import '../../../services/progress/progress_headline.dart';
import '../../../widgets/common/bb_card.dart';
import '../../patterns/widgets/day_class_look.dart';
import 'progress_columns.dart';

const _headlineStyle = TextStyle(
  fontSize: AppTheme.fontSizeHeadingLG,
  fontWeight: FontWeight.w800,
  color: AppTheme.foreground,
);

/// The top of „Dein Verlauf": the trend headline and its subline, the week
/// columns with month labels, the totals per day class, and one card with
/// the current streak and the record.
class ProgressSummary extends StatelessWidget {
  const ProgressSummary({
    super.key,
    required this.progress,
    required this.currentStreak,
    required this.selected,
    required this.onSelect,
    required this.today,
  });

  final Progress progress;

  /// The Buddy's streak, the same number as Home's; null while the Buddy
  /// loads or failed (its half of the card is then left out, never 0).
  final int? currentStreak;

  /// The selected week's index ([ProgressColumns]).
  final int selected;

  final ValueChanged<int> onSelect;

  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final streak = currentStreak;
    // A run longer than the window shows as the current one.
    final record = math.max(p.longestStreak, streak ?? 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            progressHeadline(p),
            style: _headlineStyle.copyWith(height: AppTheme.lineHeightSnug),
          ),
        ),
        AppConstants.gap4,
        Text(ProgressCopy.subline(p), style: AppTheme.bodyMutedStyle),
        AppConstants.gap16,
        ProgressColumns(
          weeks: p.weeks,
          selected: selected,
          onSelect: onSelect,
          today: today,
        ),
        AppConstants.gap12,
        Wrap(
          spacing: AppConstants.spacingMd,
          runSpacing: AppConstants.spacingXs,
          children: [
            for (final (c, n) in p.classCounts) _Total(dayClass: c, count: n),
          ],
        ),
        AppConstants.gap16,
        BbCard(
          showBorder: false,
          child: IntrinsicHeight(
            child: Row(
              children: [
                if (streak != null) ...[
                  Expanded(
                    child: _StreakHalf(
                      number: streak,
                      label: ProgressCopy.streakLabel(streak),
                      emptyText: ProgressCopy.noStreakYet,
                      leading: const ExcludeSemantics(
                        child: Icon(
                          Icons.local_fire_department,
                          size: AppConstants.progressStreakFlameSize,
                          color: AppTheme.streakFlame,
                        ),
                      ),
                    ),
                  ),
                  const VerticalDivider(
                    width: AppConstants.spacingLg,
                    thickness: AppConstants.borderWidthMd,
                    color: AppTheme.border,
                  ),
                ],
                Expanded(
                  child: _StreakHalf(
                    number: record,
                    label: ProgressCopy.recordLabel(record),
                    emptyText: ProgressCopy.noRecordYet,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A day class's dot and „31 gut".
class _Total extends StatelessWidget {
  const _Total({required this.dayClass, required this.count});

  final DayClass dayClass;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppConstants.spacing6,
      children: [
        ExcludeSemantics(child: DayClassSwatch(dayClass: dayClass)),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$count',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppTheme.foreground,
                ),
              ),
              TextSpan(text: ' ${ProgressCopy.classWord(dayClass)}'),
            ],
          ),
          style: const TextStyle(
            fontSize: AppTheme.fontSizeBody,
            color: AppTheme.mutedForeground,
          ),
        ),
      ],
    );
  }
}

/// One half of the streak card: [leading] and the number, with its label.
class _StreakHalf extends StatelessWidget {
  const _StreakHalf({
    required this.number,
    required this.label,
    required this.emptyText,
    this.leading,
  });

  final int number;
  final String label;

  /// Shown instead of the number and label while [number] is 0.
  final String emptyText;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: AppConstants.spacingXs,
      children: [
        ?leading,
        if (number > 0) ...[
          Text('$number', style: _headlineStyle),
          Flexible(child: Text(label, style: AppTheme.bodyMutedStyle)),
        ] else
          Flexible(
            child: Text(
              emptyText,
              textAlign: TextAlign.center,
              style: AppTheme.captionMutedStyle,
            ),
          ),
      ],
    );
  }
}
