import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/progress.dart';
import 'package:belly_buddy/services/progress/progress_headline.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';

ProgressWeek _week(int i, int good, int medium, int hard) => ProgressWeek(
  monday: addDays(DateTime(2026, 9, 7), 7 * i),
  days: [
    for (var d = 0; d < 7; d++)
      ProgressDay(
        day: addDays(DateTime(2026, 9, 7), 7 * i + d),
        dayClass: DayClass.none,
        active: false,
        future: false,
      ),
  ],
  good: good,
  medium: medium,
  hard: hard,
  activeDays: good + medium + hard,
  elapsedDays: 7,
);

/// [counts] are (good, medium, hard) per week, oldest first, the last one
/// the current week.
Progress _p(List<(int, int, int)> counts) => Progress(
  weeks: [for (final (i, c) in counts.indexed) _week(i, c.$1, c.$2, c.$3)],
  good: 0,
  medium: 0,
  hard: 0,
  activeDays: 1,
  elapsedDays: 7,
  longestStreak: 0,
  recent: const RecentSignals(klo: 0, kloHard: 0, kloLoose: 0),
);

void main() {
  const first = 'Deine ersten Wochen';
  const better = 'Mehr gute Tage als vorher';
  const worse = 'Gerade holpert\'s – das wird wieder';
  const relaxed = 'Dein Bauch ist eher entspannt';
  const mixed = 'Mal so, mal so – ich bleib dran';

  test('fewer than 7 rated days: the first weeks', () {
    expect(progressHeadline(_p([(6, 0, 0)])), first);
    expect(progressHeadline(_p([(3, 0, 0), (2, 1, 0), (0, 0, 0)])), first);
  });

  test('the current week does not count towards the 7 rated days', () {
    // Only the current week, even with 7 rated days: still the first weeks.
    expect(progressHeadline(_p([(5, 1, 1)])), first);
    // 6 complete rated days plus a full current week.
    expect(progressHeadline(_p([(3, 0, 0), (3, 0, 0), (7, 0, 0)])), first);
    expect(progressHeadline(_p([(4, 0, 0), (3, 0, 0), (0, 0, 0)])), relaxed);
  });

  test('fewer than 4 complete weeks: share over the complete weeks', () {
    // 3 complete weeks: 6 of 9 good = 0.67; the current week is ignored.
    expect(
      progressHeadline(_p([(2, 1, 0), (2, 0, 1), (2, 1, 0), (0, 0, 7)])),
      relaxed,
    );
    expect(
      progressHeadline(_p([(1, 2, 0), (2, 1, 0), (1, 1, 1), (7, 0, 0)])),
      mixed,
    );
  });

  test('4 complete weeks: recent against before', () {
    // before 2/6 = 0.33, recent 5/6 = 0.83
    expect(
      progressHeadline(
        _p([(1, 1, 1), (1, 1, 1), (3, 0, 0), (2, 1, 0), (0, 0, 0)]),
      ),
      better,
    );
    // before 5/6, recent 2/6
    expect(
      progressHeadline(
        _p([(3, 0, 0), (2, 1, 0), (1, 1, 1), (1, 1, 1), (0, 0, 0)]),
      ),
      worse,
    );
    // unchanged and high / low
    expect(
      progressHeadline(
        _p([(2, 1, 0), (2, 1, 0), (2, 1, 0), (2, 1, 0), (0, 0, 0)]),
      ),
      relaxed,
    );
    expect(
      progressHeadline(
        _p([(1, 2, 0), (1, 2, 0), (1, 2, 0), (1, 2, 0), (0, 0, 0)]),
      ),
      mixed,
    );
  });

  test('exactly at the threshold of 0.15 counts', () {
    // before 10/20 = 0.5, recent 13/20 = 0.65 -> +0.15 (exact in doubles? use
    // 4/10 -> 0.4 and 0.55 = 11/20 is off, so take halves: 0.5 -> 0.65)
    expect(
      progressHeadline(
        _p([(5, 5, 0), (5, 5, 0), (7, 3, 0), (6, 4, 0), (0, 0, 0)]),
      ),
      better,
    );
    // just below: 0.5 -> 0.6 is +0.1: relaxed (0.6)
    expect(
      progressHeadline(
        _p([(5, 5, 0), (5, 5, 0), (6, 4, 0), (6, 4, 0), (0, 0, 0)]),
      ),
      relaxed,
    );
  });

  test('a pair with fewer than 3 rated days: no comparison, share instead', () {
    // recent has 2 rated; all complete weeks: 7/10 good -> relaxed, not worse.
    expect(
      progressHeadline(
        _p([(3, 0, 0), (3, 0, 0), (1, 0, 0), (0, 0, 1), (1, 0, 0)]),
      ),
      relaxed,
    );
    // before has 2 rated; share over all complete: 3/9 -> mixed.
    expect(
      progressHeadline(
        _p([(0, 0, 1), (1, 0, 0), (1, 1, 1), (1, 1, 2), (0, 0, 0)]),
      ),
      mixed,
    );
  });
}
