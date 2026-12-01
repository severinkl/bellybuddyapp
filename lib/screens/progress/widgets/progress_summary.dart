import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../models/progress.dart';
import '../../../services/progress/progress_copy.dart';
import '../../../services/progress/progress_headline.dart';
import '../../patterns/widgets/day_class_look.dart';
import 'progress_columns.dart';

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
  final int? selected;

  final ValueChanged<int> onSelect;

  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final streak = currentStreak;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            progressHeadline(p),
            style: const TextStyle(
              fontSize: AppTheme.fontSizeHeadingLG,
              height: AppTheme.lineHeightSnug,
              fontWeight: FontWeight.w800,
              color: AppTheme.foreground,
            ),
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
            for (final (c, n) in [
              (DayClass.good, p.good),
              (DayClass.medium, p.medium),
              (DayClass.hard, p.hard),
            ])
              _Total(dayClass: c, count: n),
          ],
        ),
        AppConstants.gap16,
        Container(
          padding: const EdgeInsets.all(AppConstants.spacingMd),
          decoration: BoxDecoration(
            color: AppTheme.card,
            borderRadius: BorderRadius.circular(AppConstants.radiusLg),
          ),
          child: IntrinsicHeight(
            child: Row(
              children: [
                if (streak != null) ...[
                  Expanded(
                    child: _StreakHalf(
                      number: streak,
                      label: ProgressCopy.streakLabel(streak),
                      flame: true,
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
                    // A run longer than the window shows as the current one.
                    number: math.max(p.longestStreak, streak ?? 0),
                    label: ProgressCopy.recordLabel(
                      math.max(p.longestStreak, streak ?? 0),
                    ),
                    flame: false,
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

/// One half of the streak card: [flame] and the number, with its label.
class _StreakHalf extends StatelessWidget {
  const _StreakHalf({
    required this.number,
    required this.label,
    required this.flame,
  });

  final int number;
  final String label;
  final bool flame;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: AppConstants.spacingXs,
      children: [
        if (flame)
          const ExcludeSemantics(
            child: Icon(
              Icons.local_fire_department,
              size: AppConstants.progressStreakFlameSize,
              color: AppTheme.streakFlame,
            ),
          ),
        Text(
          '$number',
          style: const TextStyle(
            fontSize: AppTheme.fontSizeHeadingLG,
            fontWeight: FontWeight.w800,
            color: AppTheme.foreground,
          ),
        ),
        Flexible(child: Text(label, style: AppTheme.bodyMutedStyle)),
      ],
    );
  }
}
