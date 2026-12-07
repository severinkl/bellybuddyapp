import 'dart:math' as math;

import '../../models/insight_progress.dart';
import '../../models/insight_rules.dart';
import '../../models/insights.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/error_copy.dart';
import '../../utils/german_list.dart';

/// A part of a line of copy and whether it is set strong.
typedef CopySpan = (String text, bool strong);

/// German copy for Home's insight card and the Muster page: observations
/// from the user's own entries, with their counts, never a finding.
class InsightCopy {
  const InsightCopy._();

  /// Card header while locked, and when nothing stands out yet.
  static const learningTitle = 'Was ich über deinen Bauch lerne';

  /// Card header of a [NoticedPick]; also the page's section.
  static const noticedTitle = 'Fällt mir auf';

  /// Card header of a [GoodDaysPick].
  static const goodDaysTitle = 'Deine guten Tage';

  /// The card's trailing link to the Muster page.
  static const patternsLink = 'Muster ›';

  /// What the card says it does, to a screen reader.
  static const openPatterns = 'Muster ansehen';

  static const nothingYet =
      'Noch fällt mir nichts Eindeutiges auf – trag weiter ein, dann sehe ich '
      'mehr.';

  /// Next to every observation: it is not a medical finding.
  static const noFinding = 'kein Befund';

  /// The Bauchgefühl entries' name in the locked line.
  static const gutFeelingEntriesLabel = 'Bauchgefühl-Einträge';

  static const _soonSee = 'dann schau ich nach ersten Mustern.';

  static const _soon = 'dann zeig ich dir erste Muster.';

  /// The Buddy's line while locked: what is still missing, days first.
  /// With one day missing and nothing entered today ([loggedToday] false),
  /// today's entry is that day: „Trag heute noch etwas ein, …".
  /// Locked progress only: unlocked, the insights show instead.
  static String lockedLine(InsightProgress p, {required bool loggedToday}) {
    assert(!p.unlocked, 'Unlocked progress shows the insights instead.');
    if (p.daysLeft == 1 && !loggedToday) {
      return '${_today(p.gutFeelingsLeft)}, $_soon';
    }
    if (p.daysLeft > 0) return '${_daysLeft(p.daysLeft)}, $_soon';
    final entries = p.gutFeelingsLeft == 1
        ? 'Bauchgefühl-Eintrag'
        : gutFeelingEntriesLabel;
    return 'Noch ${p.gutFeelingsLeft} $entries, $_soon';
  }

  /// „Noch 1 Tag mit Einträgen" / „Noch 3 Tage mit Einträgen": days still
  /// to come, so today's entry counts in it only while today has none.
  static String _daysLeft(int n) =>
      'Noch $n ${n == 1 ? 'Tag' : 'Tage'} mit Einträgen';

  /// The last missing day is today: „Trag heute noch etwas ein" or, with
  /// [gutFeelingsLeft] Bauchgefühl entries missing too (they count as
  /// today's entry), „Trag heute noch 2× dein Bauchgefühl ein".
  static String _today(int gutFeelingsLeft) => gutFeelingsLeft > 0
      ? 'Trag heute noch $gutFeelingsLeft× dein Bauchgefühl ein'
      : 'Trag heute noch etwas ein';

  /// The page's countdown line while [daysLeft] days are missing (> 0).
  static String countdownLine(int daysLeft) =>
      'Noch $daysLeft ${daysLeft == 1 ? 'Tag' : 'Tage'}, dann sehe ich erste '
      'Muster in deinem Bauch.';

  /// What the countdown says about missing Bauchgefühl entries; null when
  /// none are.
  static String? countdownGutLine(int gutFeelingsLeft) => gutFeelingsLeft > 0
      ? 'Und ich brauch noch $gutFeelingsLeft× dein Bauchgefühl.'
      : null;

  /// Home's teaser title while locked: the days to go, else the entries.
  static String teaserTitle(InsightProgress p) => p.daysLeft > 0
      ? 'Muster in ${p.daysLeft} ${p.daysLeft == 1 ? 'Tag' : 'Tagen'}'
      : 'Muster nach ${p.gutFeelingsLeft}× Bauchgefühl';

  /// The Buddy's line on the journey card (locked only), by the days so far
  /// (at most [InsightRules.daysNeeded]); on day 6 whether today's entry
  /// ([loggedToday]) is still missing.
  static String journeyLine(InsightProgress p, {required bool loggedToday}) {
    assert(!p.unlocked, 'Unlocked progress shows the insights instead.');
    final g = p.gutFeelingsLeft;
    return switch (math.min(p.activeDays, InsightRules.daysNeeded)) {
      0 => 'Mit deinem ersten Eintrag fang ich an zu lernen.',
      1 => 'Tag 1! Ich lerne gerade, was du so isst.',
      2 => 'Ich sammle, was du isst und wie’s deinem Bauch danach geht.',
      3 => 'Ich lerne gerade, was dir guttut.',
      4 => 'Mehr als die Hälfte. Jeder Tag macht das Bild klarer.',
      5 => 'Jetzt hab ich schon ein paar Tage zum Vergleichen.',
      6 => lastDayLine(g, loggedToday: loggedToday, soon: _soonSee),
      _ => 'Noch $g× Bauchgefühl, $_soonSee',
    };
  }

  /// One day with entries missing: today's entry is it while today has
  /// none ([loggedToday] false), else the next day's; [gutFeelingsLeft]
  /// Bauchgefühl entries missing too. Then [soon].
  static String lastDayLine(
    int gutFeelingsLeft, {
    required bool loggedToday,
    required String soon,
  }) {
    if (!loggedToday) return '${_today(gutFeelingsLeft)}, $soon';
    return gutFeelingsLeft > 0
        ? 'Noch ein Tag mit Einträgen und $gutFeelingsLeft× Bauchgefühl, '
              '$soon'
        : 'Noch ein Tag mit Einträgen, $soon';
  }

  /// The Buddy's line after an entry that made [after]: what is still
  /// missing, days first; null once nothing is.
  static String? journeyFeedback(InsightProgress after) {
    if (after.daysLeft > 0) {
      final n = after.daysLeft;
      return 'Notiert! Noch $n ${n == 1 ? 'Tag' : 'Tage'}, $_soonSee';
    }
    if (after.gutFeelingsLeft > 0) {
      return 'Notiert! Noch ${after.gutFeelingsLeft}× Bauchgefühl, $_soonSee';
    }
    return null;
  }

  /// The journey's day counter, „2 von 7 Tagen", in parts: the counts are
  /// strong.
  static List<CopySpan> journeyDaysSpans(InsightProgress p) => [
    (math.min(p.activeDays, InsightRules.daysNeeded).toString(), true),
    (' von ', false),
    ('${InsightRules.daysNeeded}', true),
    (' Tagen', false),
  ];

  /// The journey's Bauchgefühl counter, „Bauchgefühl 1 von 3" with „ ✓"
  /// once met, in parts: the counts are strong.
  static List<CopySpan> journeyGutFeelingsSpans(InsightProgress p) {
    const needed = InsightRules.gutFeelingsNeeded;
    final n = math.min(p.gutFeelingEntries, needed);
    return [
      ('Bauchgefühl ', false),
      (n.toString(), true),
      (' von ', false),
      ('$needed', true),
      if (n == needed) (' ✓', false),
    ];
  }

  /// „Zwiebel war an 4 von 5 schweren Tagen dabei." (a shown item was there
  /// on at least [InsightRules.minNoticedHard] hard days, so always
  /// „Tagen").
  static String noticedHeadline(Noticed n) =>
      '${n.name} war ${_onHardDays(n)} dabei.';

  /// „an guten Tagen: 1 von 6", or „an guten Tagen: noch keine" without
  /// good days in the window.
  static String noticedGood(Noticed n) => n.goodDays == 0
      ? 'an guten Tagen: noch keine'
      : 'an guten Tagen: ${n.good} von ${n.goodDays}';

  /// The page's row: „Zwiebel · an 4 von 5 schweren Tagen dabei · an guten
  /// Tagen: 1 von 6".
  static String noticedRow(Noticed n) =>
      '${n.name} · ${_onHardDays(n)} dabei · ${noticedGood(n)}';

  static String _onHardDays(Noticed n) =>
      'an ${n.hard} von ${n.hardDays} schweren Tagen';

  /// „An guten Tagen gab's oft Haferflocken, Reis und Karotte."
  static String goodDaysLine(DayColumn goodDays) {
    final names = [for (final item in goodDays.often) item.name];
    return "An guten Tagen gab's oft ${joinGerman(names)}.";
  }

  /// „6 gute Tage in den letzten 30".
  static String goodDaysSub(DayColumn goodDays) =>
      '${columnTitle(goodDays, hard: false)} in den letzten '
      '${InsightRules.windowDays}';

  // The Muster page.

  /// Its app bar.
  static const patternsTitle = 'Muster';

  static final loadError = ErrorCopy.loadFailed('Muster', plural: true);
  static const retry = ErrorCopy.retry;

  // The Muster page, while locked.

  static const lockedTitle = 'Ich sammle noch!';

  /// Below the progress bars, while gut-feeling entries are missing.
  static const gutHint =
      'Trag abends kurz dein Bauchgefühl ein, das hilft mir am meisten.';

  /// Below the progress bars, once only days are missing.
  static const keepGoingHint =
      'Trag weiter ein – jeder Tag mit Einträgen zählt.';

  /// Above the blurred sample of what comes (the Muster preview and day
  /// 6's reward): the blur shows it is a sample.
  static const previewLabel = 'Das siehst du dann';

  /// The blurred sample, to a screen reader.
  static const previewSemantics = 'Vorschau mit Beispielwerten';

  // The Muster page, once unlocked.

  /// On top while the patterns stay unlocked under the rule again
  /// ([Insights.thin]), with the window's [activeDays].
  static String thinBanner(int activeDays) =>
      'Deine Muster stützen sich gerade auf wenige Einträge: '
      '${activeDays == 1 ? '1 Tag' : '$activeDays Tage'} mit Einträgen in den letzten ${InsightRules.windowDays} Tagen. Je mehr '
      'du einträgst, desto genauer werden sie.';

  /// Below [thinBanner] when the last entry is more than
  /// [lastEntryAgoAfterDays] days ago.
  static String lastEntryAgo(int days) =>
      'Dein letzter Eintrag ist $days Tage her.';

  /// [lastEntryAgo] shows only after more days than this.
  static const lastEntryAgoAfterDays = 7;

  /// The calendar's header: „Letzte 30 Tage · 21 Tage mit Bauchgefühl".
  static String calendarHeader(int gutFeelingDays) {
    final days = gutFeelingDays == 1 ? 'Tag' : 'Tage';
    return 'Letzte ${InsightRules.windowDays} Tage · $gutFeelingDays '
        '$days mit Bauchgefühl';
  }

  /// A day's class in a calendar and its legend: „gut", „mittel",
  /// „schwer", „kein Eintrag".
  static String dayClassLabel(DayClass c) => switch (c) {
    DayClass.good => 'gut',
    DayClass.medium => 'mittel',
    DayClass.hard => 'schwer',
    DayClass.none => 'kein Eintrag',
  };

  /// The Muster calendar's [DayClass.none]: a day without Bauchgefühl,
  /// with or without other entries.
  static const noGutFeeling = 'kein Bauchgefühl';

  /// A day's class in the Muster calendar and its legend: „gut", „mittel",
  /// „schwer", „kein Bauchgefühl".
  static String calendarDayLabel(DayClass c) =>
      c == DayClass.none ? noGutFeeling : dayClassLabel(c);

  /// A Muster calendar day, to a screen reader: „18. Nov: schwer".
  static String daySemantics(InsightDay d) =>
      '${d.day.day}. ${kMonthShortNames[d.day.month - 1]}: '
      '${calendarDayLabel(d.dayClass)}';

  /// The section of both columns.
  static const columnsTitle = 'Deine guten und schweren Tage';

  /// A column's title: „6 gute Tage", „1 guter Tag", „5 schwere Tage",
  /// „1 schwerer Tag".
  static String columnTitle(DayColumn c, {required bool hard}) {
    final one = c.days == 1;
    final adjective = hard
        ? (one ? 'schwerer' : 'schwere')
        : (one ? 'guter' : 'gute');
    return '${c.days} $adjective ${one ? 'Tag' : 'Tage'}';
  }

  /// Above a shown column's items.
  static const oftenLabel = 'oft dabei:';

  /// A column item: „Reis · an 3 von 4 guten Tagen" (an item is there on
  /// at least [InsightRules.minOftenCount] days, so always „Tagen").
  static String oftenRow(IngredientCount i, {required bool hard}) =>
      '${i.name} · an ${i.count} von ${i.of} '
      '${hard ? 'schweren' : 'guten'} Tagen';

  /// Under a column's items, the ones „Fällt mir auf" holds, by name
  /// only: „Zwiebel und Lauch – mehr dazu unter „Fällt mir auf"".
  static String inNoticedLine(List<String> names) =>
      '${joinGerman(names)} – mehr dazu unter „$noticedTitle"';

  /// Under a shown column whose staples were left out
  /// ([DayColumn.staplesLeftOut]).
  static const staplesLeftOut =
      'Was an guten und schweren Tagen oft dabei war, lass ich hier weg.';

  /// A shown column without items.
  static const nothingOften = 'Noch nichts, das oft dabei war.';

  /// A column below [InsightRules.minColumnDays] days.
  static String tooFewDays({required bool hard}) =>
      'Noch zu wenige ${hard ? 'schwere' : 'gute'} Tage';

  /// The badge of a „Fällt mir auf" item seen on only 2 hard days.
  static const uncertain = 'erst 2-mal dabei';

  /// What [uncertain] means („Was heißt das?"; Susi to confirm).
  static const uncertainExplain =
      'war bisher an 2 schweren Tagen dabei. Für eine Aussage braucht es '
      'mindestens 3.';

  // The first overview: unlocked, but nothing stands out yet (W1).

  static const overviewTitle = 'Deine erste Übersicht';

  static const overviewLine =
      'Hier siehst du, wie deine Tage waren. $overviewLineWithoutDays';

  /// [overviewLine] where no calendar of the days shows (the locked Muster
  /// page).
  static const overviewLineWithoutDays =
      'Damit mir etwas auffallen kann, brauche ich je '
      '${InsightRules.minColumnDays} Tage mit gutem und mit schlechtem '
      'Bauchgefühl.';

  /// Below [overviewLine]: how far the columns are, „Bisher: 2 gute und 1
  /// schwerer Tag."; once both have enough days, that more entries sharpen
  /// the picture.
  static String overviewProgress(DayColumn good, DayColumn hard) {
    if (good.shown && hard.shown) {
      return 'Genug Tage zum Vergleichen – noch fällt mir nichts Eindeutiges '
          'auf. Trag weiter ein, dann sehe ich mehr.';
    }
    final goodWord = good.days == 1 ? 'guter' : 'gute';
    final hardWord = hard.days == 1 ? 'schwerer Tag' : 'schwere Tage';
    return 'Bisher: ${good.days} $goodWord und ${hard.days} $hardWord.';
  }

  /// The Muster page's footer, locked or not.
  static const footer =
      'ⓘ Beobachtung aus deinen Einträgen, kein medizinischer Befund.';

  /// Below the [footer], once unlocked: what the classes mean.
  static const dayDefinitions =
      'Schwerer Tag = Bauchgefühl „Schlecht"; guter Tag = „Gut" oder '
      '„Sehr gut".';
}
