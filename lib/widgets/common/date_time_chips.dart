import 'package:material_ui/material_ui.dart';
import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../utils/date_format_utils.dart';
import 'bb_bottom_sheet.dart';
import 'bb_button.dart';
import 'bb_tap_area.dart';
import 'quick_time_chips.dart';
import 'time_picker_24h.dart';

class DateTimeChips extends StatelessWidget {
  const DateTimeChips({
    super.key,
    required this.value,
    required this.onChanged,
    this.chipColor = AppTheme.background,
    this.showQuickTimes = true,
    this.clock,
    this.enabled = true,
    this.onQuickPicked,
  });

  /// False: the chips take no tap (a save is running that uses the time).
  final bool enabled;

  /// Called after a quick time (Jetzt, vor 1 Std …) was applied; the
  /// date and time pills do not call it.
  final VoidCallback? onQuickPicked;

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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showQuickTimes) ...[
          QuickTimeChips(
            value: value,
            clock: clock,
            onChanged: (picked) {
              _change(picked);
              onQuickPicked?.call();
            },
            chipColor: chipColor,
            enabled: enabled,
          ),
          AppConstants.gap8,
        ],
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: AppConstants.spacingSm,
            runSpacing: AppConstants.spacingSm,
            children: [
              BbTapArea(
                label: 'Datum',
                value: formatDateWeekdayLong(value),
                onTap: enabled ? () => _pickDate(context) : null,
                excludeChild: true,
                child: _PillFace(
                  // „Heute" / „Gestern" / „Mo., 23. Nov.", as in the diary.
                  label: formatDiaryDayLabel(value, current),
                  icon: Icons.calendar_today_outlined,
                  color: chipColor,
                ),
              ),
              BbTapArea(
                label: 'Uhrzeit',
                value: formatTime(value),
                onTap: enabled ? () => _pickTime(context) : null,
                excludeChild: true,
                child: _PillFace(
                  label: formatTime(value),
                  icon: Icons.access_time_outlined,
                  color: chipColor,
                ),
              ),
            ],
          ),
        ),
      ],
    );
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
  return DateTime(
    date.year,
    date.month,
    date.day,
    value.hour,
    value.minute,
    value.second,
  );
}

/// [value]'s day at the time the 24 h time picker gives; null when it is
/// dismissed.
Future<DateTime?> _pickClockTime(BuildContext context, DateTime value) async {
  final time = await showTimePicker24h(
    context: context,
    initialTime: TimeOfDay.fromDateTime(value),
    helpText: 'Uhrzeit',
    confirmText: 'OK',
  );
  if (time == null) return null;
  return DateTime(
    value.year,
    value.month,
    value.day,
    time.hour,
    time.minute,
    value.second,
  );
}

/// Date and time as one pill („Heute, 23:26", the trackers' usual
/// day-and-time label); a tap opens the „Wann?" sheet: the quick times and
/// the date and time pills (from 2020, stopped at now).
/// A quick time applies and closes the sheet; a picked day or time applies
/// at once and keeps it open; „Fertig" or a dismiss keeps what was applied.
class DateTimePill extends StatelessWidget {
  const DateTimePill({
    super.key,
    required this.value,
    required this.onChanged,
    this.clock,
    this.enabled = true,
  });

  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  /// The current wall clock; defaults to [DateTime.now] (tests pass one).
  final DateTime Function()? clock;

  /// False: the pill takes no tap (a save is running that uses the time).
  final bool enabled;

  /// Key on the pill's tap area (what tests tap).
  static const tapKey = Key('date_time_pill');

  /// Key on the „Wann?" sheet's content.
  static const sheetKey = Key('date_time_pill_sheet');

  /// Key on the sheet's „Fertig" button.
  static const doneKey = Key('date_time_pill_done');

  DateTime get _now => (clock ?? DateTime.now)();

  Future<void> _open(BuildContext context) => showBbModalSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) =>
        _WhenSheet(value: value, clock: clock, onChanged: onChanged),
  );

  @override
  Widget build(BuildContext context) {
    return Center(
      child: BbTapArea(
        tapKey: tapKey,
        label: 'Datum und Uhrzeit',
        value: '${formatDateWeekdayLong(value)}, ${formatTime(value)} Uhr',
        onTap: enabled ? () => _open(context) : null,
        excludeChild: true,
        child: _PillFace(
          label: '${formatDiaryDayLabel(value, _now)}, ${formatTime(value)}',
          icon: Icons.access_time_outlined,
          iconFirst: true,
        ),
      ),
    );
  }
}

/// The „Wann?" sheet: keeps its own value, so the pills show each pick; every
/// change goes to [onChanged] at once (a same-minute pick is none).
class _WhenSheet extends StatefulWidget {
  const _WhenSheet({
    required this.value,
    required this.onChanged,
    required this.clock,
  });

  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  final DateTime Function()? clock;

  @override
  State<_WhenSheet> createState() => _WhenSheetState();
}

class _WhenSheetState extends State<_WhenSheet> {
  late DateTime _value = widget.value;

  void _apply(DateTime picked) {
    // The same minute again would mark the form edited and drop the seconds.
    if (isSameMinute(picked, _value)) return;
    setState(() => _value = picked);
    widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: DateTimePill.sheetKey,
      padding: AppConstants.paddingLg,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Wann?',
            style: TextStyle(
              fontSize: AppTheme.fontSizeHeading,
              fontWeight: FontWeight.w700,
              color: AppTheme.foreground,
            ),
          ),
          AppConstants.gap16,
          DateTimeChips(
            value: _value,
            clock: widget.clock,
            chipColor: AppTheme.secondary,
            onChanged: _apply,
            onQuickPicked: () => Navigator.of(context).pop(),
          ),
          AppConstants.gap24,
          BbButton(
            tapKey: DateTimePill.doneKey,
            label: 'Fertig',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// What a date or time pill shows: [label] and its [icon] (after it, or
/// before with [iconFirst]) on [color].
class _PillFace extends StatelessWidget {
  const _PillFace({
    required this.label,
    required this.icon,
    this.iconFirst = false,
    this.color = AppTheme.background,
  });

  final String label;
  final IconData icon;
  final bool iconFirst;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(width: AppConstants.spacingSm);
    final iconWidget = Icon(
      icon,
      size: AppConstants.iconSizeSm,
      color: AppTheme.mutedForeground,
    );
    // Flexible: at large text the label wraps instead of pushing the pill
    // past the screen edge.
    final text = Flexible(
      child: Text(
        label,
        style: const TextStyle(
          fontSize: AppTheme.fontSizeSubtitle,
          fontWeight: FontWeight.w500,
          color: AppTheme.foreground,
        ),
      ),
    );
    return Container(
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
        children: iconFirst ? [iconWidget, gap, text] : [text, gap, iconWidget],
      ),
    );
  }
}
