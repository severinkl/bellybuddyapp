import 'package:material_ui/material_ui.dart';
import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../utils/date_format_utils.dart';
import 'bb_tap_area.dart';
import 'quick_time_chips.dart';

class DateTimeChips extends StatelessWidget {
  const DateTimeChips({
    super.key,
    required this.value,
    required this.onChanged,
    this.chipColor = AppTheme.background,
    this.showQuickTimes = true,
    this.clock,
    this.enabled = true,
  });

  /// False: the chips take no tap (a save is running that uses the time).
  final bool enabled;

  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  /// The chips' fill; the default suits the tinted tracker screens, a
  /// white sheet needs a tinted one.
  final Color chipColor;

  /// Whether the quick times (Jetzt, vor 1 Std …) show above; the trackers
  /// have them, the diary edit sheets do not.
  final bool showQuickTimes;

  /// The current wall clock; defaults to [DateTime.now] (tests pass one).
  final DateTime Function()? clock;

  DateTime get _now => (clock ?? DateTime.now)();

  Future<void> _pickDate(BuildContext context) async {
    final picked = await _pickDay(context, value, _now);
    if (picked != null && context.mounted) _change(picked);
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await _pickClockTime(context, value);
    if (picked != null && context.mounted) _change(picked);
  }

  /// Passes [picked] on, stopped at now.
  void _change(DateTime picked) => onChanged(clampToNow(picked, _now));

  @override
  Widget build(BuildContext context) {
    final current = _now;
    // Side by side when they fit; on a narrow sheet or with larger text the
    // time moves below the date instead of overflowing.
    final chips = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showQuickTimes) ...[
          QuickTimeChips(
            value: value,
            clock: clock,
            onChanged: _change,
            chipColor: chipColor,
          ),
          AppConstants.gap8,
        ],
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: AppConstants.spacingSm,
            runSpacing: AppConstants.spacingSm,
            children: [
              _DateTimeChip(
                // „Heute" / „Gestern" / „Mo., 23. Nov.", as in the diary.
                label: formatDiaryDayLabel(value, current),
                semanticLabel: 'Datum',
                semanticValue: formatDateWeekdayLong(value),
                icon: Icons.calendar_today_outlined,
                color: chipColor,
                onTap: () => _pickDate(context),
              ),
              _DateTimeChip(
                label: formatTime(value),
                semanticLabel: 'Uhrzeit',
                semanticValue: formatTime(value),
                icon: Icons.access_time_outlined,
                color: chipColor,
                onTap: () => _pickTime(context),
              ),
            ],
          ),
        ),
      ],
    );
    return IgnorePointer(ignoring: !enabled, child: chips);
  }
}

/// [value] on the day the date picker gives (2020 up to [now]), at its
/// time; null when the picker is dismissed.
Future<DateTime?> _pickDay(
  BuildContext context,
  DateTime value,
  DateTime now,
) async {
  final date = await showDatePicker(
    context: context,
    initialDate: value,
    firstDate: DateTime(2020),
    lastDate: now,
    locale: const Locale('de'),
  );
  if (date == null) return null;
  return DateTime(date.year, date.month, date.day, value.hour, value.minute);
}

/// [value]'s day at the time the time picker gives; null when it is
/// dismissed.
Future<DateTime?> _pickClockTime(BuildContext context, DateTime value) async {
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(value),
  );
  if (time == null) return null;
  return DateTime(value.year, value.month, value.day, time.hour, time.minute);
}

/// Date and time as one pill („Heute, 23:26", [formatPillDayTime]); a tap
/// opens the date picker, then the time picker, with the rules of
/// [DateTimeChips] (from 2020, stopped at now). Dismissing the date picker
/// changes nothing; dismissing the time picker keeps the picked day.
class DateTimePill extends StatelessWidget {
  const DateTimePill({
    super.key,
    required this.value,
    required this.onChanged,
    this.color = AppTheme.background,
    this.clock,
    this.enabled = true,
  });

  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  /// The pill's fill.
  final Color color;

  /// The current wall clock; defaults to [DateTime.now] (tests pass one).
  final DateTime Function()? clock;

  /// False: the pill takes no tap (a save is running that uses the time).
  final bool enabled;

  /// Key on the pill's tap area (what tests tap).
  static const tapKey = Key('date_time_pill');

  DateTime get _now => (clock ?? DateTime.now)();

  Future<void> _pick(BuildContext context) async {
    final day = await _pickDay(context, value, _now);
    if (day == null || !context.mounted) return;
    final time = await _pickClockTime(context, day);
    if (!context.mounted) return;
    onChanged(clampToNow(time ?? day, _now));
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: BbTapArea(
        tapKey: tapKey,
        label: 'Datum und Uhrzeit',
        value: '${formatDateWeekdayLong(value)}, ${formatTime(value)} Uhr',
        onTap: enabled ? () => _pick(context) : null,
        excludeChild: true,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppConstants.spacingMd,
            vertical: AppConstants.spacing10,
          ),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(AppConstants.radiusXl),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.access_time_outlined,
                size: AppConstants.iconSizeSm,
                color: AppTheme.mutedForeground,
              ),
              const SizedBox(width: AppConstants.spacingSm),
              // Flexible: at large text the label wraps instead of pushing
              // the pill past the screen edge.
              Flexible(
                child: Text(
                  formatPillDayTime(value, _now),
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeSubtitle,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateTimeChip extends StatelessWidget {
  final String label;

  /// What the chip is („Datum"), read before [semanticValue], the spelled-out
  /// date or time, instead of the short digits shown.
  final String semanticLabel;
  final String semanticValue;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _DateTimeChip({
    required this.label,
    required this.semanticLabel,
    required this.semanticValue,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return BbTapArea(
      label: semanticLabel,
      value: semanticValue,
      onTap: onTap,
      excludeChild: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppConstants.spacingMd,
          vertical: AppConstants.spacing10,
        ),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppConstants.radiusXl),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Flexible: at large text the label wraps instead of pushing the
            // chip past the screen edge.
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeSubtitle,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.foreground,
                ),
              ),
            ),
            const SizedBox(width: AppConstants.spacingSm),
            Icon(
              icon,
              size: AppConstants.iconSizeSm,
              color: AppTheme.mutedForeground,
            ),
          ],
        ),
      ),
    );
  }
}
