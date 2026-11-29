import 'package:material_ui/material_ui.dart';

/// The app's error wording (spec §5): what didn't work, and what to do.
class ErrorCopy {
  ErrorCopy._();

  /// „Löschen hat nicht geklappt. Versuch es bitte nochmal."
  static String actionFailed(String what) =>
      '$what hat nicht geklappt. Versuch es bitte nochmal.';

  /// „Die Tipps konnten gerade nicht geladen werden."
  static String loadFailed(String what, {bool plural = false}) => plural
      ? '$what konnten gerade nicht geladen werden.'
      : '$what konnte gerade nicht geladen werden.';

  /// „Neue Alternativen konnten gerade nicht erstellt werden."
  static String createFailed(String what, {bool plural = false}) => plural
      ? '$what konnten gerade nicht erstellt werden.'
      : '$what konnte gerade nicht erstellt werden.';

  /// When nothing more specific is known.
  static const generic = 'Das hat nicht geklappt. Versuch es bitte nochmal.';

  static const retry = 'Nochmal versuchen';

  /// The short retry of an error SnackBar ([showErrorSnack]).
  static const retryShort = 'Nochmal';
  static const busy =
      'Gerade ist viel los. Versuch es in ein paar Minuten nochmal.';
  static const offline =
      'Du bist gerade offline. Ich speichere das und schick es, sobald du '
      'wieder online bist.';

  /// The success sub-line of an entry that waits in the outbox.
  static const savedOnPhone =
      'Gespeichert auf deinem Handy. Ich schick\'s, sobald du wieder online '
      'bist.';

  /// A new meal with a photo but no ingredients, its analysis offline: it
  /// cannot be queued (spec §10c), it becomes a draft.
  static const offlineMealDraft =
      'Du bist gerade offline. Ohne Zutaten kann ich die Mahlzeit noch nicht '
      'eintragen – ich heb sie dir als Entwurf auf.';
  static const signedOut =
      'Du wurdest abgemeldet. Melde dich wieder an – deine Einträge sind '
      'sicher.';
}

/// Shows [message] in a SnackBar; with [onRetry] it has a „Nochmal" action
/// ([ErrorCopy.retryShort]).
void showErrorSnack(
  BuildContext context,
  String message, {
  VoidCallback? onRetry,
}) {
  showErrorSnackOn(ScaffoldMessenger.of(context), message, onRetry: onRetry);
}

/// [showErrorSnack] on a messenger kept from before an await.
void showErrorSnackOn(
  ScaffoldMessengerState messenger,
  String message, {
  VoidCallback? onRetry,
}) {
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      action: onRetry == null
          ? null
          : SnackBarAction(label: ErrorCopy.retryShort, onPressed: onRetry),
    ),
  );
}
