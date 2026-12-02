import '../../models/data_share.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/german_list.dart';
import 'widgets/share_terms.dart';

/// The viewer when the share names none.
const shareDefaultViewer = 'deine Berater:in';

/// The profile every share with the patterns switch shows (core's
/// `profile`: diet, intolerances, symptoms), with or without patterns.
const shareProfileWords =
    'deine Angaben zu Ernährung, Unverträglichkeiten und Symptomen';

/// The line under „Zeitraum": what the window does over time.
String shareWindowCaption(SharePeriod period) {
  final days = period.days;
  return days == null
      ? 'alle Einträge seit deinem Start'
      : 'wandert mit: neue Tage kommen dazu, ältere als $days Tage fallen '
            'raus';
}

/// „Link endet am 1. Jan." ([link]) or „Verbindung endet am …"; null
/// without an end.
String? shareEndLine(DateTime? endsAt, {required bool link}) => endsAt == null
    ? null
    : '${link ? 'Link' : 'Verbindung'} endet am ${formatDayMonthShort(endsAt)}';

/// The categories [c] shares, in the switches' order, as the summary
/// names them.
List<String> sharedCategoryWords(ShareCategories c) => [
  if (c.meals) c.photos ? 'Mahlzeiten mit Fotos' : ShareCategory.meals.word,
  if (c.drinks) ShareCategory.drinks.word,
  if (c.gut) ShareCategory.gut.word,
  if (c.toilet) ShareCategory.toilet.word,
  if (c.showsPatterns) ShareCategory.patterns.word,
  if (c.patterns) shareProfileWords,
];

/// The categories [c] keeps back, for the preview's „nicht geteilt: …".
List<String> notSharedCategoryWords(ShareCategories c) => [
  if (!c.meals) ShareCategory.meals.word,
  if (!c.drinks) ShareCategory.drinks.word,
  if (!c.gut) ShareCategory.gut.word,
  if (!c.toilet) ShareCategory.toilet.word,
  if (!c.showsPatterns) ShareCategory.patterns.word,
  if (!c.photos) ShareCategory.photos.word,
];

/// The summary under the form: who sees what, for how long, in plain
/// words. [viewer] null or blank is „deine Berater:in"; [endsAt] null is a
/// connection open until the user ends it. With [pointToShares] it says
/// where to end it (the edit screen; connect has its own line for that).
String shareSummaryText({
  required String? viewer,
  required SharePeriod period,
  required DateTime? endsAt,
  required ShareCategories categories,
  required bool pointToShares,
}) {
  final who = (viewer == null || viewer.trim().isEmpty)
      ? shareDefaultViewer
      : viewer.trim();
  if (!categories.any) {
    return 'Wähle mindestens eine Kategorie, die $who sehen soll.';
  }
  final lead = endsAt == null
      ? 'Solange ihr verbunden seid, sieht $who'
      : 'Bis ${formatDayMonthShort(endsAt)} sieht $who';
  final days = period.days;
  final span = days == null
      ? 'alle deine Einträge seit deinem Start, auch neue'
      : 'immer deine letzten $days Tage';
  return [
    '$lead $span: ${joinGerman(sharedCategoryWords(categories))}.',
    if (days != null) 'Ältere Einträge fallen raus.',
    if (categories.showsPatterns && days != sharePatternDays)
      'Muster kommen immer aus den letzten $sharePatternDays Tagen.',
    pointToShares
        ? 'Du kannst die Freigabe jederzeit unter „Deine Freigaben" beenden.'
        : 'Du kannst die Freigabe jederzeit beenden.',
  ].join(' ');
}

/// The line under a switch: what it shares, or what it needs.
String shareSwitchSubtitle(ShareCategory category, ShareCategories c) =>
    switch (category) {
      ShareCategory.meals => 'Name, Zutaten, Uhrzeit und Notizen',
      ShareCategory.drinks => 'Art, Menge und Notizen',
      ShareCategory.gut => 'Bauchgefühl, Beschwerden, Stimmung und Notizen',
      ShareCategory.toilet => 'Konsistenz, Uhrzeit und Notizen',
      ShareCategory.patterns =>
        !c.gut
            ? 'Braucht Bauchgefühl'
            : !c.meals
            ? 'Ohne Mahlzeiten nur $shareProfileWords'
            : 'Häufige Auslöser, immer aus den letzten $sharePatternDays '
                  'Tagen berechnet, und $shareProfileWords',
      ShareCategory.photos =>
        c.meals ? 'Deine Mahlzeitfotos' : 'Braucht Mahlzeiten',
    };
