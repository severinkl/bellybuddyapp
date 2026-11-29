import 'package:material_ui/material_ui.dart';

/// Shows [message] in a SnackBar for five seconds with „Rückgängig", which
/// runs [onUndo]. It replaces a SnackBar that is still showing.
void showUndoSnack(
  BuildContext context, {
  required String message,
  required Future<void> Function() onUndo,
}) => showUndoSnackOn(
  ScaffoldMessenger.of(context),
  message: message,
  onUndo: onUndo,
);

/// [showUndoSnack] on [messenger] (kept from a context that is gone by
/// now, such as a closed sheet's). [onClosedWithoutUndo] runs once the
/// SnackBar has gone without „Rückgängig": its five seconds are up, it was
/// swiped away, or another SnackBar replaced it. It never runs for a
/// SnackBar dropped from the messenger's queue before it showed
/// ([ScaffoldMessengerState.clearSnackBars] completes no `closed` of a
/// queued one); a caller that must act then needs its own fallback.
void showUndoSnackOn(
  ScaffoldMessengerState messenger, {
  required String message,
  required Future<void> Function() onUndo,
  VoidCallback? onClosedWithoutUndo,
}) {
  messenger.hideCurrentSnackBar();
  final closed = messenger
      .showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 5),
          // With an action a SnackBar would otherwise stay until tapped.
          persist: false,
          action: SnackBarAction(label: 'Rückgängig', onPressed: onUndo),
        ),
      )
      .closed;
  if (onClosedWithoutUndo != null) {
    closed.then((reason) {
      if (reason != SnackBarClosedReason.action) onClosedWithoutUndo();
    });
  }
}
