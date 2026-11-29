import 'package:material_ui/material_ui.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../services/haptic_service.dart';
import '../../../services/notifications/reminder_planner.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/common/bb_icon_tap.dart';
import '../../../widgets/common/tap_target.dart';
import '../../../widgets/common/bb_tap_area.dart';
import '../../../widgets/common/time_picker_24h.dart';

/// The reminder times as chips („12:30"): tap one to change it, its ✕ to
/// remove it (while more than one is left), „+ Zeit" to add one (up to
/// [maxTimes]). A picked time [refuse] returns a message for is not taken:
/// the message shows in a SnackBar.
class ReminderTimePicker extends StatelessWidget {
  final List<String> selectedTimes;
  final ValueChanged<List<String>> onChanged;
  final int maxTimes;
  final String? Function(String time)? refuse;

  const ReminderTimePicker({
    super.key,
    required this.selectedTimes,
    required this.onChanged,
    this.maxTimes = maxMealSlots,
    this.refuse,
  });

  /// The „+ Zeit" chip.
  static const addKey = Key('reminder_time_add');

  /// Whether [time] may be taken; shows [refuse]'s message when not.
  bool _accepts(BuildContext context, String time) {
    final message = refuse?.call(time);
    if (message == null) return true;
    showErrorSnack(context, message);
    return false;
  }

  Future<void> _addTime(BuildContext context) async {
    final picked = await showTimePicker24h(
      context: context,
      initialTime: const TimeOfDay(hour: 12, minute: 0),
      helpText: 'Uhrzeit wählen',
      confirmText: 'Hinzufügen',
    );
    if (picked == null || !context.mounted) return;
    _commit(context, formatTimeOfDay(picked), (times, t) => times.add(t));
  }

  Future<void> _editTime(BuildContext context, int index) async {
    final picked = await showTimePicker24h(
      context: context,
      // A malformed saved time opens at 12:00 (as „+ Zeit").
      initialTime:
          timeOfDayOfHhmm(selectedTimes[index]) ??
          const TimeOfDay(hour: 12, minute: 0),
      helpText: 'Uhrzeit ändern',
      confirmText: 'Speichern',
    );
    if (picked == null || !context.mounted) return;
    _commit(context, formatTimeOfDay(picked), (times, t) => times[index] = t);
  }

  /// Takes [time] into the list ([apply]), sorted, unless it is there
  /// already or refused.
  void _commit(
    BuildContext context,
    String time,
    void Function(List<String> times, String time) apply,
  ) {
    if (selectedTimes.contains(time)) return;
    if (!_accepts(context, time)) return;
    HapticService.selection();
    final newTimes = List<String>.from(selectedTimes);
    apply(newTimes, time);
    onChanged(newTimes..sort());
  }

  void _removeTime(int index) {
    if (selectedTimes.length <= 1) return;
    HapticService.selection();
    final newTimes = List<String>.from(selectedTimes)..removeAt(index);
    onChanged(newTimes);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppConstants.spacingSm,
          runSpacing: AppConstants.spacingSm,
          children: [
            for (var i = 0; i < selectedTimes.length; i++)
              BbTapArea(
                tapTarget: false,
                onTap: () => _editTime(context, i),
                child: _Pill(
                  color: AppTheme.primary,
                  trailing: selectedTimes.length > 1
                      ? BbIconTap(
                          icon: Icons.close,
                          semanticLabel:
                              'Uhrzeit ${selectedTimes[i]} entfernen',
                          iconSize: AppConstants.iconSizeXs,
                          color: AppTheme.primaryForeground,
                          onTap: () => _removeTime(i),
                        )
                      : null,
                  child: Text(
                    selectedTimes[i],
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeBody,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.primaryForeground,
                    ),
                  ),
                ),
              ),
            if (selectedTimes.length < maxTimes)
              BbTapArea(
                tapKey: addKey,
                tapTarget: false,
                label: 'Zeit hinzufügen',
                excludeChild: true,
                onTap: () => _addTime(context),
                child: const _Pill(
                  color: AppTheme.secondary,
                  child: Text(
                    '+ Zeit',
                    style: TextStyle(
                      fontSize: AppTheme.fontSizeBody,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.foreground,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// One time of day („20:00") as a chip like the reminder times: tap to
/// change it ([onTap]). [label] names it for assistive tech, the time is
/// its value.
class TimeChip extends StatelessWidget {
  const TimeChip({
    super.key,
    this.tapKey,
    required this.text,
    required this.label,
    required this.onTap,
  });

  final Key? tapKey;
  final String text;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => BbTapArea(
    tapKey: tapKey,
    tapTarget: false,
    label: label,
    value: text,
    excludeChild: true,
    onTap: onTap,
    child: _Pill(
      color: AppTheme.primary,
      child: Text(
        text,
        style: const TextStyle(
          fontSize: AppTheme.fontSizeBody,
          fontWeight: FontWeight.w500,
          color: AppTheme.primaryForeground,
        ),
      ),
    ),
  );
}

/// A rounded chip drawn as before, with a hit area of at least
/// [AppConstants.minTapTarget] around it: the pill is inset from the hit
/// area, and a [trailing] ✕ takes its 48 × 48 across the pill's edge.
class _Pill extends StatelessWidget {
  const _Pill({required this.color, required this.child, this.trailing});

  final Color color;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    // Without a ✕ the pill is the label plus its padding (36 px); with one,
    // the ✕ used to make it 40 px. The ✕'s 48 px sit 4 px past the pill.
    final inset = trailing == null
        ? AppConstants.spacing6
        : AppConstants.spacingXs;
    return TapTarget(
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: inset),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(AppConstants.radiusFull),
                ),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: AppConstants.spacing14,
                  end: trailing == null ? AppConstants.spacing14 : 0,
                  top: AppConstants.spacingSm + inset,
                  bottom: AppConstants.spacingSm + inset,
                ),
                child: child,
              ),
              ?trailing,
            ],
          ),
        ],
      ),
    );
  }
}
