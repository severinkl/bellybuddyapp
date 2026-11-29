import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../router/navigation_extensions.dart';
import 'confirm_dialog.dart';

/// Asks whether to throw away what was entered; true when the user chose
/// „Verwerfen", false for „Weiter bearbeiten".
Future<bool> confirmDiscard(BuildContext context) => showConfirmDialog(
  context,
  title: _title,
  body: _body,
  cancelLabel: _keepEditing,
  confirmLabel: _discard,
  destructive: true,
);

const _title = 'Änderungen verwerfen?';
const _body = 'Deine Änderungen gehen verloren.';
const _keepEditing = 'Weiter bearbeiten';
const _discard = 'Verwerfen';

/// The label of the discard dialog's third choice ([DiscardGuard.onKeepDraft]).
const keepDraftLabel = 'Entwurf behalten';

/// What the user chose when leaving with unsaved input.
enum DiscardChoice { keepEditing, keepDraft, discard }

/// [confirmDiscard] with „Entwurf behalten" between its two choices.
Future<DiscardChoice> askDiscardOrKeepDraft(BuildContext context) async {
  final choice = await showDialog<DiscardChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text(_title),
      content: const Text(_body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(DiscardChoice.keepEditing),
          child: const Text(_keepEditing),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(DiscardChoice.keepDraft),
          child: const Text(keepDraftLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(DiscardChoice.discard),
          style: TextButton.styleFrom(foregroundColor: AppTheme.destructive),
          child: const Text(_discard),
        ),
      ],
    ),
  );
  return choice ?? DiscardChoice.keepEditing;
}

/// Lets a screen with unsaved input ([dirty]) be left only after
/// [confirmDiscard]; a screen without changes pops at once.
///
/// With [onKeepDraft] the dialog also offers „Entwurf behalten": it runs
/// [onKeepDraft] and leaves when that returns true. [onDiscard] runs before
/// „Verwerfen" leaves.
class DiscardGuard extends StatelessWidget {
  const DiscardGuard({
    super.key,
    required this.dirty,
    required this.child,
    this.onKeepDraft,
    this.onDiscard,
  });

  final bool dirty;
  final Widget child;
  final Future<bool> Function()? onKeepDraft;
  final Future<void> Function()? onDiscard;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final choice = onKeepDraft == null
            ? (await confirmDiscard(context)
                  ? DiscardChoice.discard
                  : DiscardChoice.keepEditing)
            : await askDiscardOrKeepDraft(context);
        if (choice == DiscardChoice.discard) await onDiscard?.call();
        final leave = switch (choice) {
          DiscardChoice.keepEditing => false,
          DiscardChoice.keepDraft => await onKeepDraft!(),
          DiscardChoice.discard => true,
        };
        if (leave && context.mounted) context.popOrGoDashboard();
      },
      child: child,
    );
  }
}
