import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import 'bb_tap_area.dart';

/// The one-tap times above the date and time chips.
enum QuickTime {
  now('Jetzt'),
  oneHourAgo('vor 1 Std'),
  threeHoursAgo('vor 3 Std'),
  yesterday('Gestern');

  const QuickTime(this.label);
  final String label;
}

/// [q] as a wall-clock time relative to [now]. Pure calendar arithmetic, no
/// zone math: „Gestern" is the same clock time on the previous calendar day.
DateTime quickTimeValue(QuickTime q, DateTime now) => switch (q) {
  QuickTime.now => now,
  QuickTime.oneHourAgo => DateTime(
    now.year,
    now.month,
    now.day,
    now.hour - 1,
    now.minute,
  ),
  QuickTime.threeHoursAgo => DateTime(
    now.year,
    now.month,
    now.day,
    now.hour - 3,
    now.minute,
  ),
  QuickTime.yesterday => DateTime(
    now.year,
    now.month,
    now.day - 1,
    now.hour,
    now.minute,
  ),
};

/// Whether [v] may be offered: not before 00:00 of yesterday, not after [now].
bool isQuickTimeAllowed(DateTime v, DateTime now) =>
    !v.isAfter(now) && !v.isBefore(DateTime(now.year, now.month, now.day - 1));

typedef QuickTimeEntry = ({QuickTime q, DateTime value});

/// [entries] in order, without those out of range ([isQuickTimeAllowed]) or
/// within a minute of an earlier one (a wall-clock hour that does not exist,
/// as on a spring-forward day, collapses onto „Jetzt"). Pure: takes the
/// values, so tests need no time zone.
List<QuickTimeEntry> filterQuickTimes(
  Iterable<QuickTimeEntry> entries,
  DateTime now,
) {
  final out = <QuickTimeEntry>[];
  for (final e in entries) {
    if (!isQuickTimeAllowed(e.value, now)) continue;
    if (out.any(
      (o) => o.value.difference(e.value).abs() <= const Duration(minutes: 1),
    )) {
      continue;
    }
    out.add(e);
  }
  return out;
}

/// The chips to offer for [now], in order.
List<QuickTimeEntry> visibleQuickTimes(DateTime now) => filterQuickTimes([
  for (final q in QuickTime.values) (q: q, value: quickTimeValue(q, now)),
], now);

/// Jetzt / vor 1 Std / vor 3 Std / Gestern. The chip matching [value]
/// (within a minute) is selected; chips out of range are left out.
class QuickTimeChips extends StatelessWidget {
  const QuickTimeChips({
    super.key,
    required this.value,
    required this.onChanged,
    this.now,
    this.chipColor = AppTheme.background,
  });

  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  /// The current wall clock; defaults to [DateTime.now()] (tests pass one).
  final DateTime? now;

  /// The fill of the chips that are not selected.
  final Color chipColor;

  @override
  Widget build(BuildContext context) {
    final current = now ?? DateTime.now();
    final chips = <Widget>[];
    for (final (:q, value: v) in visibleQuickTimes(current)) {
      final selected = value.difference(v).abs() <= const Duration(minutes: 1);
      chips.add(
        BbTapArea(
          label: q.label,
          selected: selected,
          excludeChild: true,
          onTap: () => onChanged(v),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppConstants.spacingMd,
              vertical: AppConstants.spacing10,
            ),
            decoration: BoxDecoration(
              color: selected ? AppTheme.primary : chipColor,
              borderRadius: BorderRadius.circular(AppConstants.radiusXl),
            ),
            child: Text(
              q.label,
              style: TextStyle(
                fontSize: AppTheme.fontSizeBody,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: AppTheme.foreground,
              ),
            ),
          ),
        ),
      );
    }
    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: AppConstants.spacingSm,
        runSpacing: AppConstants.spacingSm,
        children: chips,
      ),
    );
  }
}
