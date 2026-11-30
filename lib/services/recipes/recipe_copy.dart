import '../../models/adapted_recipe.dart';
import '../plus/plus_copy.dart';
import '../../utils/german_list.dart';
import '../../utils/error_copy.dart';

/// German copy for how a collection recipe fits the user: observations
/// from their intolerances, never a diagnosis or a health claim.
abstract final class RecipeCopy {
  /// The collection's filter chip „Rezepte ohne ${name}".
  static String without(String name) => 'ohne $name';

  /// The chip's clear button, read by screen readers.
  static String clearWithout(String name) => 'Filter „ohne $name" entfernen';

  /// The badge of a recipe without kritisch ingredients.
  static const fits = 'Passt zu dir';

  /// The badge of a recipe with [n] kritisch ingredients.
  static String kritisch(int n) =>
      n == 1 ? '1 Zutat, die du meidest' : '$n Zutaten, die du meidest';

  /// The badge for intolerances the catalog can't judge: „Histamin bitte
  /// selbst prüfen".
  static String selfCheck(List<String> names) =>
      '${joinGerman(names)} bitte selbst prüfen';

  /// Below a kritisch line: „wegen Gluten und Weizen".
  static String because(List<String> names) => 'wegen ${joinGerman(names)}';

  /// After a kritisch line's name.
  static const meidestSuffix = '— meidest du';

  /// After an unmapped line's name, while it can't be judged.
  static const notInCatalog = 'nicht im Katalog';

  /// The Buddy swapped this ingredient (after the new name).
  static const swapped = 'getauscht';

  /// The Buddy left this ingredient out (after its struck name, and to
  /// screen readers).
  static const removed = 'weggelassen';

  /// Screen-reader fragments of an ingredient line and a step.
  static String swappedSemantics(String from, String to) =>
      '$from getauscht gegen $to';
  static const meidestSemantics = 'meidest du';
  static const fitsSemantics = 'passt';
  static const stepChanged = 'geändert';

  /// A failure trying again may fix (e.g. „Merken" offline).
  static const failed =
      'Das hat gerade nicht geklappt. Versuch es bitte nochmal.';

  /// When a recipe's source didn't open.
  static const sourceFailed = 'Die Quelle konnte nicht geöffnet werden.';

  /// The tags on a recipe card's picture.
  static const tagSaved = 'Gemerkt';
  static const tagAdapted = 'Angepasst';

  /// The pill on an adapted recipe's picture.
  static const adaptedForYou = 'Für dich angepasst';

  /// A recipe that doesn't fit the profile's [diet] (`vegan`,
  /// `vegetarisch`).
  static String offDiet(String diet) =>
      'Nicht für deine Ernährungsform ($diet)';

  /// Below „Für mich anpassen": which ingredients the Buddy swaps, and the
  /// [diet] he makes it fit.
  static String adaptHint(List<String> names, {String? diet}) {
    final what = [
      if (names.isNotEmpty) 'tausche ${joinGerman(names)}',
      if (diet != null) 'mache es $diet',
    ].join(', ');
    return 'Ich $what und schreibe die Schritte passend um.';
  }

  /// Below the „Passt zu dir" toggle: what it can't check.
  static String selfCheckFilter(List<String> names) =>
      '${joinGerman(names)} kann ich nicht prüfen, bitte schau da selbst.';

  /// The Buddy's offer when „Für mich anpassen" opens without the button.
  static const adaptQuestion = 'Soll ich das Rezept für dich umbauen?';

  /// The Buddy at work on „Für mich anpassen", and the line below him.
  static const adaptWorking = 'Ich bau’s für dich um …';
  static const adaptWorkingSub =
      'Ich tausche, was du meidest, und prüfe jede Zutat im '
      'FODMAP-Katalog.';

  /// An adapted recipe's check line: all ingredients in the catalog.
  static const allChecked = 'Alle Zutaten mit dem FODMAP-Katalog geprüft';

  /// An adapted recipe's check line while [names] are not in the catalog.
  static String someUnknown(List<String> names) =>
      'Mit dem FODMAP-Katalog geprüft. Nicht im Katalog: ${joinGerman(names)}';

  /// What the Buddy says when no adaptation came back. Never „passt": a
  /// recipe without anything to swap may still rest on unknowns.
  static String adaptFailed(AdaptFailure f) => switch (f) {
    AdaptFailure.later => ErrorCopy.busy,
    AdaptFailure.failed => failed,
    AdaptFailure.nothingToAdapt => 'Hier muss ich für dich nichts tauschen.',
    AdaptFailure.cannotJudge =>
      'Ob ich hier etwas tauschen muss, kann ich nicht prüfen: Mir fehlen '
          'Angaben zu den Zutaten.',
    AdaptFailure.notFound => 'Dieses Rezept kann ich nicht finden.',
    // Shown for a frame at most: the screen makes way for the paywall.
    AdaptFailure.plusRequired => PlusCopy.plusRequired,
  };

  /// When an adapted recipe is longer than an own recipe may be.
  static const adaptTooLong =
      'Das Rezept ist zu lang zum Speichern. Als Essen eintragen kannst du '
      'es trotzdem.';

  /// The quiet line in „Meine Rezepte" when the saved recipes couldn't be
  /// loaded (the own ones and „Erstes Rezept erstellen" stay), and its
  /// retry.
  static final savedFailed = ErrorCopy.loadFailed(
    'Gemerkte Rezepte',
    plural: true,
  );
  static const retry = ErrorCopy.retry;

  /// When saving an adapted recipe in „Meine Rezepte" failed.
  static final adaptSaveFailed = ErrorCopy.actionFailed('Speichern');
}
