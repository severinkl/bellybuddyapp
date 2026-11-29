import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';

/// What the user picked when signing out with unsent entries.
enum UnsentSignOutChoice { sendFirst, keep, discard }

/// Tells the user about [entries] unsent entries and/or a [draft] before
/// signing out, and returns what to do; null for „Abbrechen" or when the
/// dialog is dismissed. A draft cannot be sent (it needs finishing), so
/// „Erst senden" is offered only with [entries].
Future<UnsentSignOutChoice?> showUnsentSignOutDialog(
  BuildContext context, {
  required bool entries,
  required bool draft,
}) {
  assert(entries || draft);
  final message = switch ((entries, draft)) {
    (true, true) =>
      'Du hast noch Einträge, die nicht gesendet sind, und einen Entwurf.',
    (true, false) => 'Du hast noch Einträge, die nicht gesendet sind.',
    _ => 'Du hast noch einen Entwurf, der nicht gesendet ist.',
  };
  final choices = switch ((entries, draft)) {
    (true, false) =>
      'Erst senden schickt sie jetzt, Behalten hebt sie auf diesem Handy '
          'auf, Verwerfen löscht sie.',
    (true, true) =>
      'Erst senden schickt die Einträge jetzt. Behalten hebt alles auf '
          'diesem Handy auf, Verwerfen löscht alles.',
    _ => 'Behalten hebt ihn auf diesem Handy auf, Verwerfen löscht ihn.',
  };
  return showDialog<UnsentSignOutChoice>(
    context: context,
    builder: (ctx) {
      void pick(UnsentSignOutChoice? c) => Navigator.of(ctx).pop(c);
      return AlertDialog(
        title: const Text('Abmelden?'),
        content: Text('$message $choices'),
        actionsOverflowDirection: VerticalDirection.down,
        actionsAlignment: MainAxisAlignment.end,
        actionsOverflowButtonSpacing: AppConstants.spacingXs,
        actions: [
          if (entries)
            TextButton(
              onPressed: () => pick(UnsentSignOutChoice.sendFirst),
              child: const Text('Erst senden'),
            ),
          TextButton(
            onPressed: () => pick(UnsentSignOutChoice.keep),
            child: const Text('Behalten'),
          ),
          TextButton(
            onPressed: () => pick(UnsentSignOutChoice.discard),
            style: TextButton.styleFrom(foregroundColor: AppTheme.destructive),
            child: const Text('Verwerfen'),
          ),
          TextButton(
            onPressed: () => pick(null),
            child: const Text('Abbrechen'),
          ),
        ],
      );
    },
  );
}
