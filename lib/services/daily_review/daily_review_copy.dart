import '../../utils/error_copy.dart';
import '../../utils/gut_feeling_rating.dart';
import 'daily_review_rules.dart';

/// German copy of the daily review, in the Buddy's voice.
abstract final class DailyReviewCopy {
  static String title(ReviewDay day) => day.yesterday
      ? 'Dein Rückblick auf gestern 🌙'
      : 'Dein Tagesrückblick 🌙';

  static String meals(int count, {required bool yesterday}) =>
      '${yesterday ? 'Gestern' : 'Heute'} hast du $count '
      '${count == 1 ? 'Mahlzeit' : 'Mahlzeiten'} eingetragen.';

  static String gut(GutFeelingRatingLevel level) =>
      'Dein Bauchgefühl zuletzt: ${level.label}.';

  static const String gutHard = 'Ich bin für dich da. 💛';
  static const String gutAsk = 'Magst du noch dein Bauchgefühl eintragen?';
  static const String gutAskButton = 'Bauchgefühl eintragen';

  static String alternative(
    String ingredient,
    String replacement, {
    required bool yesterday,
  }) =>
      'Statt $ingredient könntest du ${yesterday ? 'heute' : 'morgen'} '
      '$replacement probieren.';

  static String recent(String ingredient, int n) =>
      '$ingredient war in $n deiner Mahlzeiten der letzten zwei Wochen.';

  static const String tryIt = 'Probiere ich';
  static const String skip = 'Passt nicht für mich';
  static const String notToday = 'Heute nicht';

  /// After „Passt nicht für mich": [replacement] is not proposed instead of
  /// [ingredient] any more.
  static String skipped(String replacement, String ingredient) =>
      'Okay, ich schlag dir $replacement statt $ingredient nicht mehr vor.';

  static const String undo = 'Rückgängig';
  static const String saved =
      'Gemerkt! Du findest es unter Entdecken › Alternativen.';
  static const String savedOpen = 'Ansehen';

  static String none({required bool yesterday}) => yesterday
      ? 'Für heute hab ich keine Alternative für dich.'
      : 'Für morgen hab ich keine Alternative für dich. Genieß deinen Abend!';

  /// Locked, with a pick: names hidden.
  static String locked({required bool yesterday}) =>
      'Für ${yesterday ? 'heute' : 'morgen'} hätte ich eine Alternative '
      'für dich.';

  /// Locked, without a pick (no analysis without Plus): claims none.
  static const String lockedNoPick =
      'Mit Belly Buddy Plus schaue ich jeden Abend nach einer Alternative '
      'für dich.';
  static const String upsell = 'Mehr erfahren';
  static const String failed = ErrorCopy.generic;
  static const String close = 'Schließen';

  /// Alternativen: removes a „Probiere ich" choice.
  static const String forget = 'Nicht mehr merken';

  /// After a meal: opens the Alternativen.
  static const String viewAlternatives = 'Alternativen ansehen ›';

  /// The Buddy's hero line while the card waits below.
  static const String cueLine =
      'Magst du kurz auf deinen Tag schauen? Er wartet gleich unter mir. 🌙';
}
