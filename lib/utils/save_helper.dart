import 'package:material_ui/material_ui.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart' show WriteResult;
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/utils/success_copy.dart';

/// Drops keyboard focus and yields one microtask so any focus-loss
/// listener (notably EditableAppBarTitle) commits its pending value
/// before the caller reads state.
Future<void> flushFocusBeforeSave() async {
  FocusManager.instance.primaryFocus?.unfocus();
  await Future<void>.microtask(() {});
}

/// Executes [action] and shows a SnackBar on failure, with a „Nochmal"
/// action running [onRetry] (while [context] is still mounted) when given.
/// Returns `true` if the action succeeded, `false` otherwise.
Future<bool> saveWithFeedback(
  BuildContext context,
  Future<void> Function() action, {
  String? errorMessage,
  VoidCallback? onRetry,
}) async {
  try {
    await action();
    return true;
  } catch (e) {
    if (context.mounted) {
      showErrorSnack(
        context,
        errorMessage ?? ErrorCopy.actionFailed('Speichern'),
        onRetry: onRetry == null
            ? null
            : () {
                if (context.mounted) onRetry();
              },
      );
    }
    return false;
  }
}

/// Says that an edit or delete waits on the phone ([ErrorCopy.savedOnPhone],
/// a plain note, not an error: it may be online and only follow a write
/// still queued) when it does. [messenger] is the page's (a sheet's:
/// `BbSheetMessenger.pageOf`), so the SnackBar stays once the sheet is gone.
/// True when it showed.
bool showIfQueued(ScaffoldMessengerState messenger, WriteResult result) {
  if (result != WriteResult.queued) return false;
  messenger.showSnackBar(const SnackBar(content: Text(ErrorCopy.savedOnPhone)));
  return true;
}

/// Says that an edit was saved: „Änderung gespeichert." once sent,
/// [ErrorCopy.savedOnPhone] when it waits in the outbox ([showIfQueued]).
/// [messenger] is the page's (a sheet's: `BbSheetMessenger.pageOf`), so the
/// SnackBar stays once the sheet has closed.
void showEditSaved(ScaffoldMessengerState messenger, WriteResult result) {
  if (showIfQueued(messenger, result)) return;
  messenger.showSnackBar(const SnackBar(content: Text(SuccessCopy.editSaved)));
}
