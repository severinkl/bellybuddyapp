import 'package:material_ui/material_ui.dart';

import '../../router/navigation_extensions.dart';
import 'confirm_dialog.dart';

/// Asks whether to throw away what was entered; true when the user chose
/// „Verwerfen", false for „Weiter bearbeiten".
Future<bool> confirmDiscard(BuildContext context) => showConfirmDialog(
  context,
  title: 'Änderungen verwerfen?',
  body: 'Deine Änderungen gehen verloren.',
  cancelLabel: 'Weiter bearbeiten',
  confirmLabel: 'Verwerfen',
  destructive: true,
);

/// Lets a screen with unsaved input ([dirty]) be left only after
/// [confirmDiscard]; a screen without changes pops at once.
class DiscardGuard extends StatelessWidget {
  const DiscardGuard({super.key, required this.dirty, required this.child});

  final bool dirty;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await confirmDiscard(context);
        if (discard && context.mounted) context.popOrGoDashboard();
      },
      child: child,
    );
  }
}
