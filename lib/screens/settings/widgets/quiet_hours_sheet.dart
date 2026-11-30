import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../utils/date_format_utils.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_drag_handle.dart';
import '../../../widgets/common/bb_tap_area.dart';
import '../../../widgets/common/time_picker_24h.dart';
import '../../../widgets/common/bb_bottom_sheet.dart';

/// „Ruhezeiten": pick their start („Von") and end („Bis"), both `HH:MM`.
/// Returns the pair on „Speichern", null when dismissed.
Future<({String start, String end})?> showQuietHoursSheet(
  BuildContext context, {
  required String start,
  required String end,
}) => showBbModalSheet<({String start, String end})>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => QuietHoursSheet(start: start, end: end),
);

class QuietHoursSheet extends StatefulWidget {
  const QuietHoursSheet({super.key, required this.start, required this.end});

  final String start;
  final String end;

  static const startKey = Key('quiet_hours_start');
  static const endKey = Key('quiet_hours_end');
  static const saveKey = Key('quiet_hours_save');

  @override
  State<QuietHoursSheet> createState() => _QuietHoursSheetState();
}

class _QuietHoursSheetState extends State<QuietHoursSheet> {
  late String _start = widget.start;
  late String _end = widget.end;

  /// Picks a time for the row showing [current]; [store] takes it.
  Future<void> _pickInto(
    String current,
    String helpText,
    void Function(String time) store,
  ) async {
    final picked = await showTimePicker24h(
      context: context,
      // A malformed time opens at 00:00.
      initialTime:
          timeOfDayOfHhmm(current) ?? const TimeOfDay(hour: 0, minute: 0),
      helpText: helpText,
      confirmText: 'OK',
    );
    if (picked == null || !mounted) return;
    setState(() => store(formatTimeOfDay(picked)));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: AppConstants.paddingLg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const BbDragHandle(color: AppTheme.border),
            AppConstants.gap16,
            Semantics(
              header: true,
              child: const Text(
                'Ruhezeiten',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeTitleLG,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.foreground,
                ),
              ),
            ),
            AppConstants.gap8,
            const Text(
              'In dieser Zeit erinnern wir dich nicht.',
              textAlign: TextAlign.center,
              style: AppTheme.bodyMutedStyle,
            ),
            AppConstants.gap16,
            _TimeRow(
              tapKey: QuietHoursSheet.startKey,
              label: 'Von',
              time: _start,
              onTap: () =>
                  _pickInto(_start, 'Ruhezeiten ab', (t) => _start = t),
            ),
            const Divider(
              color: AppTheme.border,
              thickness: AppConstants.dividerThickness,
            ),
            _TimeRow(
              tapKey: QuietHoursSheet.endKey,
              label: 'Bis',
              time: _end,
              onTap: () => _pickInto(_end, 'Ruhezeiten bis', (t) => _end = t),
            ),
            AppConstants.gap20,
            BbButton(
              tapKey: QuietHoursSheet.saveKey,
              label: 'Speichern',
              onPressed: () =>
                  Navigator.pop(context, (start: _start, end: _end)),
            ),
          ],
        ),
      ),
    );
  }
}

/// „Von 22:00": a row that opens the time picker.
class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.tapKey,
    required this.label,
    required this.time,
    required this.onTap,
  });

  final Key tapKey;
  final String label;
  final String time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => BbTapArea(
    tapKey: tapKey,
    label: label,
    value: time,
    excludeChild: true,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: AppConstants.spacingSm),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppTheme.bodyStyle)),
          Text(
            time,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeBody,
              fontWeight: FontWeight.w600,
              color: AppTheme.foreground,
            ),
          ),
          const SizedBox(width: AppConstants.spacingXs),
          const Icon(Icons.chevron_right, color: AppTheme.mutedForeground),
        ],
      ),
    ),
  );
}
