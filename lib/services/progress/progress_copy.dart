import '../../models/insights.dart';
import '../../models/progress.dart';
import '../../models/progress_rules.dart';
import '../../utils/date_format_utils.dart';
import '../insights/insight_copy.dart';
import '../../utils/error_copy.dart';

/// Every text of „Dein Verlauf" and its entries.
abstract final class ProgressCopy {
  static const title = 'Dein Verlauf';

  /// The „Ich" row's subtitle.
  static const meSubtitle = 'Wie es dir über die Wochen geht';

  /// The Muster page's link, under its footer.
  static const patternsLink = 'Deinen Verlauf ansehen ›';

  /// The subline under the headline: „Seit 7. Sep · an 58 von 86 Tagen
  /// eingetragen", or „Die letzten 12 Wochen · an …" when the whole window
  /// counts ([Progress.countFrom] null).
  static String subline(Progress p) {
    final window = switch (_since(p)) {
      null => 'Die letzten ${ProgressRules.weeks} Wochen',
      final day => 'Seit $day',
    };
    return '$window · an ${p.activeDays} von ${p.elapsedDays} Tagen '
        'eingetragen';
  }

  /// Under the columns: the day class's total, „gut", „mittel", „schwer".
  static String classWord(DayClass c) => switch (c) {
    DayClass.good => 'gut',
    DayClass.medium => 'mittel',
    DayClass.hard => 'schwer',
    DayClass.none => throw ArgumentError.value(c, 'c', 'not counted'),
  };

  /// The last column's month label.
  static const nowLabel = 'jetzt';

  /// A week column, to a screen reader: „16.–22. Nov: 5 gut, 1 mittel,
  /// 0 schwer".
  static String columnSemantics(ProgressWeek w, DateTime today) =>
      '${weekLabel(w.monday, today)}: ${w.good} gut, ${w.medium} mittel, '
      '${w.hard} schwer';

  /// The streak card: „Tage Streak" (the number beside it), „Tag Streak" for 1.
  static String streakLabel(int n) => n == 1 ? 'Tag Streak' : 'Tage Streak';

  /// The streak card: the longest run, „Tage Rekord", „Tag Rekord" for 1.
  static String recordLabel(int n) => n == 1 ? 'Tag Rekord' : 'Tage Rekord';

  /// „5 gute Tage", „1 mittlerer Tag".
  static String _withNoun(DayClass c, int n) =>
      '${_adjective(c, n)} ${n == 1 ? 'Tag' : 'Tage'}';

  /// „5 gute", „1 mittlerer".
  static String _adjective(DayClass c, int n) {
    final one = n == 1;
    final word = switch (c) {
      DayClass.good => one ? 'guter' : 'gute',
      DayClass.medium => one ? 'mittlerer' : 'mittlere',
      DayClass.hard => one ? 'schwerer' : 'schwere',
      DayClass.none => throw ArgumentError.value(c, 'c', 'not counted'),
    };
    return '$n $word';
  }

  /// The first day counted as „27. Okt"; null when the whole window counts
  /// (the app loads only the window: an older first entry is unknown).
  static String? _since(Progress p) => switch (p.countFrom) {
    null => null,
    final day => '${day.day}. ${_month(day)}',
  };

  /// Below the week rows while older weeks are hidden.
  static const moreWeeks = 'Weitere anzeigen';

  /// A week row's label: „Diese Woche" for [today]'s week, else
  /// „17.–23. Nov", across months „27. Okt – 2. Nov".
  static String weekLabel(DateTime monday, DateTime today) {
    if (startOfDay(monday) == mondayOf(startOfDay(today))) {
      return 'Diese Woche';
    }
    final sunday = addDays(monday, 6);
    final end = '${sunday.day}. ${_month(sunday)}';
    return monday.month == sunday.month
        ? '${monday.day}.–$end'
        : '${monday.day}. ${_month(monday)} – $end';
  }

  static String _month(DateTime d) => kMonthShortNames[d.month - 1];

  /// A week's counts: „5 gute Tage, 1 schwerer", „1 guter Tag, 2 mittlere"
  /// (the first with the noun, zero classes left out, good to hard), or
  /// „Kein Bauchgefühl eingetragen".
  static String weekCounts(ProgressWeek w) {
    final parts = [
      for (final (c, n) in [
        (DayClass.good, w.good),
        (DayClass.medium, w.medium),
        (DayClass.hard, w.hard),
      ])
        if (n > 0) (c, n),
    ];
    if (parts.isEmpty) return 'Kein Bauchgefühl eingetragen';
    return [
      for (final (i, (c, n)) in parts.indexed)
        i == 0 ? _withNoun(c, n) : _adjective(c, n),
    ].join(', ');
  }

  /// After [weekCounts]: „ · an 6 von 7 Tagen eingetragen"; [today]'s week
  /// with only today counted „ · heute eingetragen" or „ · heute noch
  /// nichts eingetragen". (A past week counted from its Sunday has one day
  /// too: „ · an 1 von 1 Tag eingetragen".)
  static String weekLogged(ProgressWeek w, DateTime today) {
    final thisWeek = startOfDay(w.monday) == mondayOf(startOfDay(today));
    if (thisWeek && w.elapsedDays == 1) {
      return w.activeDays > 0
          ? ' · heute eingetragen'
          : ' · heute noch nichts eingetragen';
    }
    final days = w.elapsedDays == 1 ? 'Tag' : 'Tagen';
    return ' · an ${w.activeDays} von ${w.elapsedDays} $days eingetragen';
  }

  /// A day cell, to a screen reader: „18. Nov: gut", „18. Nov:
  /// eingetragen, ohne Bauchgefühl", „18. Nov: kein Eintrag".
  static String daySemantics(ProgressDay d) {
    final String what;
    if (d.dayClass != DayClass.none) {
      what = InsightCopy.dayClassLabel(d.dayClass);
    } else if (d.active) {
      what = 'eingetragen, $noGutFeelingLegend';
    } else {
      what = InsightCopy.dayClassLabel(DayClass.none);
    }
    return '${d.day.day}. ${_month(d.day)}: $what';
  }

  /// The legend's label of an active day without a gut feeling.
  static const noGutFeelingLegend = 'ohne Bauchgefühl';

  static const emptyTitle = 'Dein Verlauf füllt sich bald';
  static const emptyBody =
      'Trag dein Bauchgefühl ein – dann siehst du hier Woche für Woche, wie '
      'es dir geht.';
  static const emptyAction = 'Bauchgefühl eintragen';

  static final loadError = ErrorCopy.loadFailed('Dein Verlauf');
  static const retry = ErrorCopy.retry;

  static const trendTitle = 'Beschwerden pro Woche';
  static const trendCaption =
      'Im Schnitt pro Woche, 1 = gar nicht, 5 = sehr stark. Niedrige Balken '
      'heißen weniger Beschwerden. ○ = zu wenig Einträge.';
  static const trendTooFew =
      'Wie sich deine Beschwerden entwickeln, zeige ich dir, sobald zwei '
      'Wochen genug Bauchgefühl-Einträge haben (mindestens 3 pro Woche).';

  /// The mean a tracker label stands for, explicitly (never by index).
  static double Function(SymptomMeans) trendMean(String symptom) =>
      switch (symptom) {
        'Blähbauch' => (m) => m.bloating,
        'Blähungen' => (m) => m.gas,
        'Krämpfe' => (m) => m.cramps,
        'Völlegefühl' => (m) => m.fullness,
        _ => throw ArgumentError.value(symptom, 'symptom', 'unknown'),
      };

  /// A symptom row to a screen reader: the newest week with means and the
  /// oldest one, if another: „Blähbauch: diese Woche im Schnitt 2,3 von 5;
  /// vor 11 Wochen 3,1". [weeks] is oldest first, the last one the current week.
  static String trendSemantics(String symptom, List<ProgressWeek> weeks) {
    final mean = trendMean(symptom);
    final withMeans = [
      for (var i = 0; i < weeks.length; i++)
        if (weeks[i].means case final m?) (i, mean(m)),
    ];
    if (withMeans.isEmpty) return '$symptom: zu wenig Einträge';
    final (newest, newestMean) = withMeans.last;
    final (oldest, oldestMean) = withMeans.first;
    final head =
        '$symptom: ${_trendWhen(newest, weeks.length)} im Schnitt '
        '${_decimal(newestMean)} von 5';
    if (oldest == newest) return head;
    return '$head; ${_trendWhen(oldest, weeks.length)} '
        '${_decimal(oldestMean)}';
  }

  /// „diese Woche", „letzte Woche", „vor 5 Wochen".
  static String _trendWhen(int index, int count) => switch (count - 1 - index) {
    0 => 'diese Woche',
    1 => 'letzte Woche',
    final n => 'vor $n Wochen',
  };

  /// One decimal, German comma: „2,3".
  static String _decimal(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
}
