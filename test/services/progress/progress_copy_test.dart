import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/progress.dart';
import 'package:belly_buddy/services/progress/progress_copy.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';

/// A week of [monday] with the given counts; [elapsed] days up to today.
ProgressWeek week({
  int good = 0,
  int medium = 0,
  int hard = 0,
  int active = 0,
  int elapsed = 7,
  DateTime? monday,
}) {
  final m = monday ?? DateTime(2026, 11, 16);
  return ProgressWeek(
    monday: m,
    days: [
      for (var i = 0; i < 7; i++)
        ProgressDay(
          day: addDays(m, i),
          dayClass: DayClass.none,
          active: false,
          future: i >= elapsed,
        ),
    ],
    good: good,
    medium: medium,
    hard: hard,
    activeDays: active,
    elapsedDays: elapsed,
  );
}

ProgressDay day(DayClass c, {bool active = true}) => ProgressDay(
  day: DateTime(2026, 11, 18),
  dayClass: c,
  active: active,
  future: false,
);

/// A [Progress] counted from [countFrom] (null: the whole window).
Progress progressFrom(DateTime? countFrom) => Progress(
  weeks: [week()],
  good: 0,
  medium: 0,
  hard: 0,
  activeDays: 1,
  elapsedDays: 7,
  longestStreak: 1,
  recent: const RecentSignals(klo: 0, kloHard: 0, kloLoose: 0),
  countFrom: countFrom,
);

void main() {
  test('subline: the whole window, or since the first day counted', () {
    expect(
      ProgressCopy.subline(progressFrom(null)),
      'Die letzten 12 Wochen · an 1 von 7 Tagen eingetragen',
    );
    expect(
      ProgressCopy.subline(progressFrom(DateTime(2026, 10, 27))),
      'Seit 27. Okt · an 1 von 7 Tagen eingetragen',
    );
  });

  test('fixed copy', () {
    expect(ProgressCopy.title, 'Dein Verlauf');
    expect(ProgressCopy.meSubtitle, 'Wie es dir über die Wochen geht');
    expect(ProgressCopy.patternsLink, 'Deinen Verlauf ansehen ›');
    expect(ProgressCopy.weeksTitle, 'Woche für Woche');
    expect(ProgressCopy.noGutFeelingLegend, 'ohne Bauchgefühl');
    expect(ProgressCopy.emptyTitle, 'Dein Verlauf füllt sich bald');
    expect(
      ProgressCopy.emptyBody,
      'Trag dein Bauchgefühl ein – dann siehst du hier Woche für Woche, wie '
      'es dir geht.',
    );
    expect(ProgressCopy.emptyAction, 'Bauchgefühl eintragen');
    expect(
      ProgressCopy.loadError,
      'Dein Verlauf konnte gerade nicht geladen werden.',
    );
    expect(ProgressCopy.retry, 'Nochmal versuchen');
  });

  test('class words, streak and record labels, column semantics', () {
    expect(ProgressCopy.classWord(DayClass.good), 'gut');
    expect(ProgressCopy.classWord(DayClass.medium), 'mittel');
    expect(ProgressCopy.classWord(DayClass.hard), 'schwer');
    expect(ProgressCopy.streakLabel(1), 'Tag Streak');
    expect(ProgressCopy.streakLabel(5), 'Tage Streak');
    expect(ProgressCopy.recordLabel(1), 'Tag Rekord');
    expect(ProgressCopy.recordLabel(0), 'Tage Rekord');
    expect(
      ProgressCopy.columnSemantics(
        week(good: 5, medium: 1),
        DateTime(2026, 11, 26),
      ),
      '16.–22. Nov: 5 gut, 1 mittel, 0 schwer',
    );
  });

  test('weekLabel', () {
    final today = DateTime(2026, 11, 26, 10);
    expect(
      ProgressCopy.weekLabel(DateTime(2026, 11, 23), today),
      'Diese Woche',
    );
    expect(
      ProgressCopy.weekLabel(DateTime(2025, 11, 17), today),
      '17.–23. Nov',
    );
    expect(
      ProgressCopy.weekLabel(DateTime(2025, 10, 27), today),
      '27. Okt – 2. Nov',
    );
    expect(
      ProgressCopy.weekLabel(DateTime(2025, 12, 29), today),
      '29. Dez – 4. Jan',
    );
  });

  test('emptyRun', () {
    expect(
      ProgressCopy.emptyRun(DateTime(2026, 8, 31), DateTime(2026, 8, 31)),
      '31. Aug–6. Sep: nichts eingetragen',
    );
    expect(
      ProgressCopy.emptyRun(DateTime(2026, 10, 5), DateTime(2026, 10, 26)),
      '5. Okt–1. Nov: nichts eingetragen',
    );
    expect(
      ProgressCopy.emptyRun(DateTime(2026, 11, 2), DateTime(2026, 11, 2)),
      '2.–8. Nov: nichts eingetragen',
    );
    expect(
      ProgressCopy.emptyRun(DateTime(2026, 10, 26), DateTime(2026, 10, 26)),
      '26. Okt–1. Nov: nichts eingetragen',
    );
  });

  test('daySemantics', () {
    expect(ProgressCopy.daySemantics(day(DayClass.good)), '18. Nov: gut');
    expect(ProgressCopy.daySemantics(day(DayClass.medium)), '18. Nov: mittel');
    expect(ProgressCopy.daySemantics(day(DayClass.hard)), '18. Nov: schwer');
    expect(
      ProgressCopy.daySemantics(day(DayClass.none)),
      '18. Nov: eingetragen, ohne Bauchgefühl',
    );
    expect(
      ProgressCopy.daySemantics(day(DayClass.none, active: false)),
      '18. Nov: kein Eintrag',
    );
  });

  group('trendSemantics', () {
    SymptomMeans m(double v) =>
        SymptomMeans(bloating: v, gas: v, cramps: v, fullness: v);

    /// [n] weeks, oldest first, the last one the current; [means] by index.
    List<ProgressWeek> weeks(int n, Map<int, SymptomMeans> means) => [
      for (var i = 0; i < n; i++)
        ProgressWeek(
          monday: addDays(DateTime(2026, 11, 23), (i - n + 1) * 7),
          days: const [],
          good: 0,
          medium: 0,
          hard: 0,
          activeDays: 0,
          elapsedDays: 7,
          means: means[i],
        ),
    ];

    test('names newest and oldest week with means, German comma', () {
      final w = weeks(12, {
        0: const SymptomMeans(bloating: 3.1, gas: 1, cramps: 1, fullness: 1),
        11: const SymptomMeans(bloating: 2.3, gas: 1, cramps: 1, fullness: 1),
      });
      expect(
        ProgressCopy.trendSemantics('Blähbauch', w),
        'Blähbauch: diese Woche im Schnitt 2,3 von 5; vor 11 Wochen 3,1',
      );
    });

    test('last week and 5 weeks ago', () {
      final w = weeks(12, {
        6: const SymptomMeans(bloating: 1, gas: 1, cramps: 2.5, fullness: 1),
        10: const SymptomMeans(bloating: 1, gas: 1, cramps: 1.0, fullness: 1),
      });
      expect(
        ProgressCopy.trendSemantics('Krämpfe', w),
        'Krämpfe: letzte Woche im Schnitt 1,0 von 5; vor 5 Wochen 2,5',
      );
    });

    test('one week with means has no "vor" part; none says too few', () {
      expect(
        ProgressCopy.trendSemantics('Blähungen', weeks(12, {11: m(2)})),
        'Blähungen: diese Woche im Schnitt 2,0 von 5',
      );
      expect(
        ProgressCopy.trendSemantics('Blähungen', weeks(12, {})),
        'Blähungen: zu wenig Einträge',
      );
    });
  });
}
