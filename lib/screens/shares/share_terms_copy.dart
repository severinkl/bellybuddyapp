import 'package:intl/intl.dart';

import '../../models/data_share.dart';
import '../../utils/date_format_utils.dart';

/// The six switches of a share.
enum ShareCategory { meals, drinks, gut, toilet, patterns, photos }

/// What a share shows: its six switches, as core's share view reads them
/// (`bellybuddy-core` `domain/share_view.py`).
class ShareCategories {
  const ShareCategories({
    required this.meals,
    required this.drinks,
    required this.gut,
    required this.toilet,
    required this.patterns,
    required this.photos,
  });

  final bool meals;
  final bool drinks;
  final bool gut;
  final bool toilet;
  final bool patterns;
  final bool photos;

  bool operator [](ShareCategory c) => switch (c) {
    ShareCategory.meals => meals,
    ShareCategory.drinks => drinks,
    ShareCategory.gut => gut,
    ShareCategory.toilet => toilet,
    ShareCategory.patterns => patterns,
    ShareCategory.photos => photos,
  };

  /// Core computes patterns only with meals and gut; with patterns alone
  /// it shows the profile (diet, intolerances, symptoms).
  bool get showsPatterns => patterns && meals && gut;

  /// One of the five data switches is on (photos alone are none).
  bool get any => meals || drinks || gut || toilet || patterns;

  ShareCategories copyWith({
    bool? meals,
    bool? drinks,
    bool? gut,
    bool? toilet,
    bool? patterns,
    bool? photos,
  }) => ShareCategories(
    meals: meals ?? this.meals,
    drinks: drinks ?? this.drinks,
    gut: gut ?? this.gut,
    toilet: toilet ?? this.toilet,
    patterns: patterns ?? this.patterns,
    photos: photos ?? this.photos,
  );
}

/// The viewer when the share names none.
const shareDefaultViewer = 'deine Berater:in';

/// Core's pattern window (`insights.WINDOW_DAYS`).
const sharePatternDays = 30;

const _profileWords = 'deine Angaben zu Ernährung und Unverträglichkeiten';

/// „a", „a und b", „a, b und c".
String germanList(List<String> words) {
  if (words.length <= 1) return words.join();
  return '${words.sublist(0, words.length - 1).join(', ')} und '
      '${words.last}';
}

/// The days a rolling period counts back from the viewing day, today
/// included; null for [SharePeriod.all].
int? sharePeriodDays(SharePeriod period) => switch (period) {
  SharePeriod.days14 => 14,
  SharePeriod.days30 => 30,
  SharePeriod.all => null,
};

/// The first local day a share with [period] shows when viewed at [now]
/// (core's `period_first_day`: today minus N − 1); null for „Alles".
DateTime? shareWindowFirstDay(SharePeriod period, DateTime now) {
  final days = sharePeriodDays(period);
  return days == null ? null : addDays(startOfDay(now), -(days - 1));
}

/// The line under „Zeitraum": what the window does over time.
String shareWindowCaption(SharePeriod period) {
  final days = sharePeriodDays(period);
  return days == null
      ? 'alle Einträge seit deinem Start'
      : 'wandert mit: neue Tage kommen dazu, ältere als $days Tage fallen '
            'raus';
}

String _shortDate(DateTime d) => DateFormat('d. MMM', 'de_DE').format(d);

/// Core's `CONNECTION_DAYS`: a „90 Tage" connection's length.
const shareConnectionDays = 90;

/// When a connection for [duration] made at [now] ends (core's
/// `connection_end`); null for „Bis ich es beende".
DateTime? connectionEnd(ShareDuration duration, DateTime now) =>
    switch (duration) {
      ShareDuration.days90 => now.add(
        const Duration(days: shareConnectionDays),
      ),
      ShareDuration.open => null,
    };

/// „Link endet am 1. Jan." ([link]) or „Verbindung endet am …".
String shareEndLine(DateTime endsAt, {required bool link}) =>
    '${link ? 'Link' : 'Verbindung'} endet am ${_shortDate(endsAt)}';

/// The categories [c] shares, in the switches' order, as the summary
/// names them.
List<String> sharedCategoryWords(ShareCategories c) => [
  if (c.meals) c.photos ? 'Mahlzeiten mit Fotos' : 'Mahlzeiten',
  if (c.drinks) 'Getränke',
  if (c.gut) 'Bauchgefühl',
  if (c.toilet) 'Klo-Einträge',
  if (c.patterns) c.showsPatterns ? 'Muster' : _profileWords,
];

/// The categories [c] keeps back, for the preview's „nicht geteilt: …".
List<String> notSharedCategoryWords(ShareCategories c) => [
  if (!c.meals) 'Mahlzeiten',
  if (!c.drinks) 'Getränke',
  if (!c.gut) 'Bauchgefühl',
  if (!c.toilet) 'Klo-Einträge',
  if (!c.patterns) 'Muster',
  if (!c.photos) 'Fotos',
];

/// The summary under the form: who sees what, for how long, in plain
/// words. [viewer] null or blank is „deine Berater:in"; [endsAt] null is a
/// connection open until the user ends it.
String shareSummaryText({
  required String? viewer,
  required SharePeriod period,
  required DateTime? endsAt,
  required ShareCategories categories,
}) {
  final who = (viewer == null || viewer.trim().isEmpty)
      ? shareDefaultViewer
      : viewer.trim();
  if (!categories.any) {
    return 'Wähle mindestens eine Kategorie, die $who sehen soll.';
  }
  final lead = endsAt == null
      ? 'Solange ihr verbunden seid, sieht $who'
      : 'Bis ${_shortDate(endsAt)} sieht $who';
  final days = sharePeriodDays(period);
  final span = days == null
      ? 'alle deine Einträge seit deinem Start, auch neue'
      : 'immer deine letzten $days Tage';
  return [
    '$lead $span: ${germanList(sharedCategoryWords(categories))}.',
    if (days != null) 'Ältere Einträge fallen raus.',
    if (categories.showsPatterns && days != sharePatternDays)
      'Muster kommen immer aus den letzten $sharePatternDays Tagen.',
    'Du kannst die Freigabe jederzeit beenden.',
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
            ? 'Ohne Mahlzeiten nur $_profileWords'
            : 'Häufige Auslöser, immer aus den letzten $sharePatternDays '
                  'Tagen berechnet, und deine Angaben zu Unverträglichkeiten',
      ShareCategory.photos =>
        c.meals ? 'Deine Mahlzeitfotos' : 'Braucht Mahlzeiten',
    };
