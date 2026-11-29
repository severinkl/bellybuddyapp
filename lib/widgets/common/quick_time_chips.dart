import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import 'bb_pill_chip.dart';

/// The one-tap times above the date and time chips: [hours] or [days]
/// back from now.
enum QuickTime {
  now('Jetzt'),
  oneHourAgo('vor 1 Std', hours: 1),
  threeHoursAgo('vor 3 Std', hours: 3),
  yesterday('Gestern', days: 1);

  const QuickTime(this.label, {this.hours = 0, this.days = 0});
  final String label;
  final int hours;
  final int days;

  /// This time as a wall-clock time relative to [now]. Pure calendar
  /// arithmetic, no zone math: „Gestern" is the same clock time on the
  /// previous calendar day.
  DateTime value(DateTime now) => this == QuickTime.now
      ? now
      : DateTime(
          now.year,
          now.month,
          now.day - days,
          now.hour - hours,
          now.minute,
        );
}

/// Whether [a] and [b] are within a minute of each other.
bool _sameMinute(DateTime a, DateTime b) =>
    a.difference(b).abs() <= const Duration(minutes: 1);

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
    if (isQuickTimeAllowed(e.value, now) &&
        !out.any((o) => _sameMinute(o.value, e.value))) {
      out.add(e);
    }
  }
  return out;
}

/// The chips to offer for [now], in order.
List<QuickTimeEntry> visibleQuickTimes(DateTime now) => filterQuickTimes([
  for (final q in QuickTime.values) (q: q, value: q.value(now)),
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
    Widget chip(QuickTime q, DateTime v) {
      final selected = _sameMinute(value, v);
      return BbPillChip(
        label: q.label,
        selected: selected,
        color: selected ? AppTheme.primary : chipColor,
        bold: selected,
        onTap: () => onChanged(v),
      );
    }

    final chips = [
      for (final (:q, value: v) in visibleQuickTimes(current)) chip(q, v),
    ];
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
