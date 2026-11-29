import 'package:material_ui/material_ui.dart';

/// Shows [message] in a SnackBar for five seconds with „Rückgängig", which
/// runs [onUndo]. It replaces a SnackBar that is still showing.
void showUndoSnack(
  BuildContext context, {
  required String message,
  required Future<void> Function() onUndo,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(label: 'Rückgängig', onPressed: onUndo),
      ),
    );
}
