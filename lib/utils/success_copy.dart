import 'error_copy.dart' show ErrorCopy;
import '../services/buddy/buddy_mood_logic.dart' show EntryKind;

/// The words of the success page after a new entry: one headline, one
/// sub-line per kind of entry.
abstract final class SuccessCopy {
  /// „Eingetragen!"; after a hard moment (a bad Bauchgefühl or Klo entry,
  /// the success overlay's `calm`) no celebration: „Eingetragen."
  static String headline(bool calm) => calm ? 'Eingetragen.' : 'Eingetragen!';

  /// The SnackBar after an edit of an entry (diary detail sheets, the meal
  /// edit) was sent; one that waits on the phone says [ErrorCopy.savedOnPhone].
  static const editSaved = 'Änderung gespeichert.';

  /// „Mahlzeit ist in deinem Tagebuch."
  static String sub(EntryKind kind) => '${_what(kind)} ist in deinem Tagebuch.';

  static String _what(EntryKind kind) => switch (kind) {
    EntryKind.meal => 'Mahlzeit',
    EntryKind.drink => 'Getränk',
    EntryKind.gutFeeling => 'Bauchgefühl',
    EntryKind.toilet => 'Klo-Eintrag',
  };
}
