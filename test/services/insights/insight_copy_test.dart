import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/insight_progress.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/services/insights/insight_copy.dart';

InsightProgress _progress(int days, int gutFeelings) =>
    InsightProgress(activeDays: days, gutFeelingEntries: gutFeelings);

DayColumn _good(int days, List<String> names) => DayColumn(
  days: days,
  often: [for (final n in names) IngredientCount(n, 2, of: days)],
);

const _zwiebel = Noticed(
  name: 'Zwiebel',
  hard: 4,
  hardDays: 5,
  good: 1,
  goodDays: 6,
);

void main() {
  group('countdown copy', () {
    test('countdownLine and countdownGutLine', () {
      expect(
        InsightCopy.countdownLine(5),
        'Noch 5 Tage, dann sehe ich erste Muster in deinem Bauch.',
      );
      expect(
        InsightCopy.countdownLine(1),
        'Noch 1 Tag, dann sehe ich erste Muster in deinem Bauch.',
      );
      expect(
        InsightCopy.countdownGutLine(2),
        'Und ich brauch noch 2× dein Bauchgefühl.',
      );
      expect(InsightCopy.countdownGutLine(0), isNull);
    });

    test('teaserTitle: days first, then the Bauchgefühl entries', () {
      expect(InsightCopy.teaserTitle(_progress(2, 0)), 'Muster in 5 Tagen');
      expect(InsightCopy.teaserTitle(_progress(6, 0)), 'Muster in 1 Tag');
      expect(
        InsightCopy.teaserTitle(_progress(7, 1)),
        'Muster nach 2× Bauchgefühl',
      );
    });
  });

  group('journey copy', () {
    test('journeyLine by days, the last two with Bauchgefühl', () {
      expect(
        InsightCopy.journeyLine(_progress(0, 0), loggedToday: true),
        'Mit deinem ersten Eintrag fang ich an zu lernen.',
      );
      expect(
        InsightCopy.journeyLine(_progress(1, 0), loggedToday: true),
        'Tag 1! Ich lerne gerade, was du so isst.',
      );
      expect(
        InsightCopy.journeyLine(_progress(2, 1), loggedToday: true),
        'Ich sammle, was du isst und wie’s deinem Bauch danach geht.',
      );
      expect(
        InsightCopy.journeyLine(_progress(3, 0), loggedToday: true),
        'Ich lerne gerade, was dir guttut.',
      );
      expect(
        InsightCopy.journeyLine(_progress(4, 0), loggedToday: true),
        'Mehr als die Hälfte. Jeder Tag macht das Bild klarer.',
      );
      expect(
        InsightCopy.journeyLine(_progress(5, 0), loggedToday: true),
        'Jetzt hab ich schon ein paar Tage zum Vergleichen.',
      );
      expect(
        InsightCopy.journeyLine(_progress(6, 3), loggedToday: true),
        'Noch ein Tag mit Einträgen, dann schau ich nach ersten Mustern.',
      );
      expect(
        InsightCopy.journeyLine(_progress(6, 1), loggedToday: true),
        'Noch ein Tag mit Einträgen und 2× Bauchgefühl, dann schau ich nach '
        'ersten Mustern.',
      );
      expect(
        InsightCopy.journeyLine(_progress(9, 1), loggedToday: true),
        'Noch 2× Bauchgefühl, dann schau ich nach ersten Mustern.',
      );
    });

    test('W2: day 6 without an entry today: today\'s entry unlocks', () {
      expect(
        InsightCopy.journeyLine(_progress(6, 3), loggedToday: false),
        'Trag heute noch etwas ein, dann schau ich nach ersten Mustern.',
      );
      expect(
        InsightCopy.journeyLine(_progress(6, 1), loggedToday: false),
        'Trag heute noch 2× dein Bauchgefühl ein, dann schau ich nach ersten '
        'Mustern.',
      );
    });

    test('the counters cap at 7 and 3; their counts are strong', () {
      String plain(List<CopySpan> spans) =>
          [for (final (text, _) in spans) text].join();
      List<String> strong(List<CopySpan> spans) => [
        for (final (text, isStrong) in spans)
          if (isStrong) text,
      ];

      expect(
        plain(InsightCopy.journeyDaysSpans(_progress(9, 1))),
        '7 von 7 Tagen',
      );
      expect(
        plain(InsightCopy.journeyDaysSpans(_progress(2, 1))),
        '2 von 7 Tagen',
      );
      expect(strong(InsightCopy.journeyDaysSpans(_progress(2, 1))), ['2', '7']);
      expect(
        plain(InsightCopy.journeyGutFeelingsSpans(_progress(2, 1))),
        'Bauchgefühl 1 von 3',
      );
      expect(
        plain(InsightCopy.journeyGutFeelingsSpans(_progress(2, 4))),
        'Bauchgefühl 3 von 3 ✓',
      );
      expect(strong(InsightCopy.journeyGutFeelingsSpans(_progress(2, 4))), [
        '3',
        '3',
      ]);
    });
  });

  group('journeyFeedback', () {
    test('days first, then Bauchgefühl entries, then nothing', () {
      expect(
        InsightCopy.journeyFeedback(_progress(3, 2)),
        'Notiert! Noch 4 Tage, dann schau ich nach ersten Mustern.',
      );
      expect(
        InsightCopy.journeyFeedback(_progress(6, 2)),
        'Notiert! Noch 1 Tag, dann schau ich nach ersten Mustern.',
      );
      expect(
        InsightCopy.journeyFeedback(_progress(7, 2)),
        'Notiert! Noch 1× Bauchgefühl, dann schau ich nach ersten Mustern.',
      );
      expect(InsightCopy.journeyFeedback(_progress(7, 3)), isNull);
    });
  });

  group('lockedLine', () {
    test('days left first, plural and singular', () {
      expect(
        InsightCopy.lockedLine(_progress(2, 1), loggedToday: true),
        'Noch 5 Tage mit Einträgen, dann zeig ich dir erste Muster.',
      );
      expect(
        InsightCopy.lockedLine(_progress(2, 1), loggedToday: false),
        'Noch 5 Tage mit Einträgen, dann zeig ich dir erste Muster.',
      );
      expect(
        InsightCopy.lockedLine(_progress(6, 3), loggedToday: true),
        'Noch 1 Tag mit Einträgen, dann zeig ich dir erste Muster.',
      );
    });

    test('W2: the last day missing and none today: today\'s entry is it', () {
      expect(
        InsightCopy.lockedLine(_progress(6, 3), loggedToday: false),
        'Trag heute noch etwas ein, dann zeig ich dir erste Muster.',
      );
      expect(
        InsightCopy.lockedLine(_progress(6, 2), loggedToday: false),
        'Trag heute noch 1× dein Bauchgefühl ein, dann zeig ich dir erste '
        'Muster.',
      );
    });

    test('then gut-feeling entries, plural and singular', () {
      expect(
        InsightCopy.lockedLine(_progress(9, 1), loggedToday: true),
        'Noch 2 Bauchgefühl-Einträge, dann zeig ich dir erste Muster.',
      );
      expect(
        InsightCopy.lockedLine(_progress(7, 2), loggedToday: true),
        'Noch 1 Bauchgefühl-Eintrag, dann zeig ich dir erste Muster.',
      );
    });

    test('never for unlocked progress (the insights show instead)', () {
      expect(
        () => InsightCopy.lockedLine(_progress(7, 3), loggedToday: true),
        throwsAssertionError,
      );
    });
  });

  group('Fällt mir auf', () {
    test('headline', () {
      expect(
        InsightCopy.noticedHeadline(_zwiebel),
        'Zwiebel war an 4 von 5 schweren Tagen dabei.',
      );
    });

    test('good line, and without good days', () {
      expect(InsightCopy.noticedGood(_zwiebel), 'an guten Tagen: 1 von 6');
      expect(
        InsightCopy.noticedGood(
          const Noticed(
            name: 'Zwiebel',
            hard: 3,
            hardDays: 3,
            good: 0,
            goodDays: 0,
          ),
        ),
        'an guten Tagen: noch keine',
      );
    });

    test('page row, and without good days', () {
      expect(
        InsightCopy.noticedRow(_zwiebel),
        'Zwiebel · an 4 von 5 schweren Tagen dabei · an guten Tagen: 1 von 6',
      );
      expect(
        InsightCopy.noticedRow(
          const Noticed(
            name: 'Knoblauch',
            hard: 2,
            hardDays: 4,
            good: 0,
            goodDays: 0,
            uncertain: true,
          ),
        ),
        'Knoblauch · an 2 von 4 schweren Tagen dabei · '
        'an guten Tagen: noch keine',
      );
    });
  });

  group('good days', () {
    test('summary joins with commas and „und" before the last', () {
      expect(
        InsightCopy.goodDaysLine(_good(6, ['Haferflocken', 'Reis', 'Karotte'])),
        "An guten Tagen gab's oft Haferflocken, Reis und Karotte.",
      );
      expect(
        InsightCopy.goodDaysLine(_good(4, ['Reis', 'Karotte'])),
        "An guten Tagen gab's oft Reis und Karotte.",
      );
      expect(
        InsightCopy.goodDaysLine(_good(3, ['Reis'])),
        "An guten Tagen gab's oft Reis.",
      );
    });

    test('sub line counts the good days of the last 30', () {
      expect(
        InsightCopy.goodDaysSub(_good(6, ['Reis'])),
        '6 gute Tage in den letzten 30',
      );
    });
  });

  group('Muster page', () {
    test('calendar header, plural and singular', () {
      expect(
        InsightCopy.calendarHeader(21),
        'Letzte 30 Tage · 21 Tage mit Bauchgefühl',
      );
      expect(
        InsightCopy.calendarHeader(1),
        'Letzte 30 Tage · 1 Tag mit Bauchgefühl',
      );
    });

    test('a day reads its date and class', () {
      InsightDay day(int month, int d, DayClass c) =>
          InsightDay(day: DateTime(2026, month, d), dayClass: c);
      expect(
        InsightCopy.daySemantics(day(11, 18, DayClass.hard)),
        '18. Nov: schwer',
      );
      expect(
        InsightCopy.daySemantics(day(10, 25, DayClass.good)),
        '25. Okt: gut',
      );
      expect(
        InsightCopy.daySemantics(day(11, 3, DayClass.medium)),
        '3. Nov: mittel',
      );
      expect(
        InsightCopy.daySemantics(day(11, 1, DayClass.none)),
        '1. Nov: kein Bauchgefühl',
      );
    });

    test('column titles, plural, singular and none', () {
      String title(int days, {required bool hard}) =>
          InsightCopy.columnTitle(DayColumn(days: days), hard: hard);
      expect(title(6, hard: false), '6 gute Tage');
      expect(title(1, hard: false), '1 guter Tag');
      expect(title(0, hard: false), '0 gute Tage');
      expect(title(5, hard: true), '5 schwere Tage');
      expect(title(1, hard: true), '1 schwerer Tag');
    });

    test('column items and too few days', () {
      const reis = IngredientCount('Reis', 3, of: 4);
      expect(
        InsightCopy.oftenRow(reis, hard: false),
        'Reis · an 3 von 4 guten Tagen',
      );
      expect(
        InsightCopy.oftenRow(reis, hard: true),
        'Reis · an 3 von 4 schweren Tagen',
      );
      expect(InsightCopy.tooFewDays(hard: false), 'Noch zu wenige gute Tage');
      expect(InsightCopy.tooFewDays(hard: true), 'Noch zu wenige schwere Tage');
    });
  });

  test('nothing yet and kein Befund', () {
    expect(
      InsightCopy.nothingYet,
      'Noch fällt mir nichts Eindeutiges auf – trag weiter ein, dann sehe ich '
      'mehr.',
    );
    expect(InsightCopy.noFinding, 'kein Befund');
  });

  test('card headers and link', () {
    expect(InsightCopy.learningTitle, 'Was ich über deinen Bauch lerne');
    expect(InsightCopy.noticedTitle, 'Fällt mir auf');
    expect(InsightCopy.goodDaysTitle, 'Deine guten Tage');
    expect(InsightCopy.patternsLink, 'Muster ›');
  });

  group('thin Muster (stay unlocked)', () {
    test('thinBanner, with the 30-day active days', () {
      expect(
        InsightCopy.thinBanner(3),
        'Deine Muster stützen sich gerade auf wenige Einträge: 3 Tage mit '
        'Einträgen in den letzten 30 Tagen. Je mehr du einträgst, desto '
        'genauer werden sie.',
      );
      expect(
        InsightCopy.thinBanner(1),
        startsWith(
          'Deine Muster stützen sich gerade auf wenige Einträge: 1 Tag mit '
          'Einträgen',
        ),
      );
    });

    test('lastEntryAgo', () {
      expect(
        InsightCopy.lastEntryAgo(12),
        'Dein letzter Eintrag ist 12 Tage her.',
      );
    });
  });

  group('first overview (W1)', () {
    test('how far the good and hard days are, singular and plural', () {
      expect(
        InsightCopy.overviewProgress(
          const DayColumn(days: 2),
          const DayColumn(days: 1),
        ),
        'Bisher: 2 gute und 1 schwerer Tag.',
      );
      expect(
        InsightCopy.overviewProgress(
          const DayColumn(days: 1),
          const DayColumn(days: 0),
        ),
        'Bisher: 1 guter und 0 schwere Tage.',
      );
    });

    test('both columns full: nothing stands out yet, keep going', () {
      expect(
        InsightCopy.overviewProgress(
          const DayColumn(days: 4),
          const DayColumn(days: 3),
        ),
        startsWith('Genug Tage zum Vergleichen'),
      );
    });

    test('the Muster calendar says „kein Bauchgefühl", others „kein '
        'Eintrag"', () {
      expect(InsightCopy.calendarDayLabel(DayClass.none), 'kein Bauchgefühl');
      expect(InsightCopy.calendarDayLabel(DayClass.hard), 'schwer');
      expect(InsightCopy.dayClassLabel(DayClass.none), 'kein Eintrag');
    });
  });
}
