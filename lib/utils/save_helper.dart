import 'package:material_ui/material_ui.dart';
import 'package:belly_buddy/utils/error_copy.dart';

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
