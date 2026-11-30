import 'package:material_ui/material_ui.dart';

/// The system time picker in 24 h, German buttons („Abbrechen", and
/// [confirmText]).
Future<TimeOfDay?> showTimePicker24h({
  required BuildContext context,
  required TimeOfDay initialTime,
  required String helpText,
  String confirmText = 'Speichern',
}) => showTimePicker(
  context: context,
  initialTime: initialTime,
  helpText: helpText,
  cancelText: 'Abbrechen',
  confirmText: confirmText,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
    child: child!,
  ),
);
