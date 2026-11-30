import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/services/insights/test_copy.dart';
import 'package:belly_buddy/services/insights/test_day.dart';

const _zwiebel = TestSubject('ingredient', 'zwiebel', 'Zwiebel');
const _fructans = TestSubject('group', 'fructans', 'Fruktane');

/// The test starts on Wed 25 Nov 2026: leave-out 25–29 Nov, reintroduction
/// 30 Nov – 2 Dec, the result on 3 Dec.
ToleranceTestView _test({
  TestSubject subject = _zwiebel,
  String status = 'active',
  TestPhase phase = TestPhase.leaveOut,
  int dayIndex = 3,
  int leaveOutDays = 5,
  int reintroDays = 3,
}) => ToleranceTestView(
  id: 't1',
  subject: subject,
  origin: 'picked',
  status: status,
  phase: phase,
  startsOn: DateTime(2026, 11, 25),
  leaveOutDays: leaveOutDays,
  reintroDays: reintroDays,
  dayIndex: dayIndex,
  days: const [],
);

MealEntry _meal(DateTime at, List<String> ingredients) => MealEntry(
  id: '${at.toIso8601String()}-${ingredients.join()}',
  trackedAt: at,
  title: 'Essen',
  ingredients: ingredients,
);

/// 27 Nov, noon (day 3).
final _noon = DateTime(2026, 11, 27, 12);

TestDay? _day(
  ToleranceTestView? t, {
  List<MealEntry> meals = const [],
  DateTime? now,
  bool gutFeelingToday = false,
  Map<String, Set<String>> groups = const {},
}) => testDayFor(
  t,
  last30Days: meals,
  now: now ?? _noon,
  gutFeelingToday: gutFeelingToday,
  groupsByKey: groups,
);

void main() {
  group('the phase follows today, not the fetched snapshot', () {
    test('a snapshot of leave-out day 5 on the first reintroduction day: '
        'reintroduction, day 6', () {
      final stale = _test(dayIndex: 5);
      final day = _day(stale, now: DateTime(2026, 11, 30, 8))!;
      expect(day.phase, TestPhase.reintro);
      expect(day.dayIndex, 6);
      expect(day.avoidChips, isEmpty);
    });

    test('a snapshot from before the start on the first day: leave-out, '
        'day 1', () {
      final stale = _test(dayIndex: 0);
      final day = _day(stale, now: DateTime(2026, 11, 25, 8))!;
      expect(day.phase, TestPhase.leaveOut);
      expect(day.dayIndex, 1);
    });

    test('a reintroduction snapshot on the result day: done', () {
      final stale = _test(phase: TestPhase.reintro, dayIndex: 8);
      final day = _day(stale, now: DateTime(2026, 12, 3, 8))!;
      expect(day.phase, TestPhase.done);
      expect(day.dayIndex, 8);
      expect(day.eveningNudge, isFalse);
    });

    test('asOf keeps a finished test as it is', () {
      final done = _test(
        status: 'completed',
        phase: TestPhase.done,
        dayIndex: 8,
      );
      expect(done.asOf(DateTime(2026, 11, 26)).phase, TestPhase.done);
    });
  });

  group('when there is a test day', () {
    test('none without a test, before the first day, or once stopped', () {
      expect(_day(null), isNull);
      expect(_day(_test(dayIndex: 0), now: DateTime(2026, 11, 24, 12)), isNull);
      expect(_day(_test(status: 'stopped')), isNull);
    });

    test('the result day only: an over test shows on the day after the last '
        'test day, not later', () {
      final over = _test(phase: TestPhase.done, dayIndex: 8);
      final day = _day(over, now: DateTime(2026, 12, 3, 9))!;
      expect(day.phase, TestPhase.done);
      expect(day.avoidChips, isEmpty);
      expect(day.todayDot, 8);
      final completed = _test(
        status: 'completed',
        phase: TestPhase.done,
        dayIndex: 8,
      );
      expect(_day(completed, now: DateTime(2026, 12, 3, 20)), isNotNull);
      expect(_day(completed, now: DateTime(2026, 12, 4, 9)), isNull);
    });
  });

  group('phase days', () {
    test('day 3 of the leave-out phase', () {
      final day = _day(_test())!;
      expect(day.dayIndex, 3);
      expect(day.totalDays, 8);
      expect(day.leaveOutDays, 5);
      expect(day.reintroDays, 3);
      expect(day.phase, TestPhase.leaveOut);
      expect(day.todayDot, 2);
    });

    test('day 6 is the first reintroduction day; the test\'s own lengths', () {
      final day = _day(
        _test(phase: TestPhase.reintro, dayIndex: 6),
        now: DateTime(2026, 11, 30, 12),
      )!;
      expect(day.todayDot, 5);
      final long = _day(
        _test(
          phase: TestPhase.reintro,
          dayIndex: 9,
          leaveOutDays: 7,
          reintroDays: 4,
        ),
        now: DateTime(2026, 12, 3, 12),
      )!;
      expect(long.phase, TestPhase.reintro);
      expect(long.totalDays, 11);
      expect(long.reintroDays, 4);
    });
  });

  group('avoid chips', () {
    test('an ingredient: its name', () {
      expect(_day(_test())!.avoidChips, ['Zwiebel']);
    });

    test('a group: up to 4 of the user\'s own foods with the group high, the '
        'most eaten first', () {
      final meals = [
        for (var i = 0; i < 3; i++)
          _meal(DateTime(2026, 11, 20 + i, 12), ['Zwiebel', 'Reis']),
        _meal(DateTime(2026, 11, 21, 19), ['Weizenbrot', 'Knoblauch']),
        _meal(DateTime(2026, 11, 22, 19), ['weizenbrot ', 'Lauch']),
        _meal(DateTime(2026, 11, 23, 19), ['Artischocke']),
        _meal(DateTime(2026, 11, 24, 19), ['Roggenbrot']),
      ];
      final groups = {
        'zwiebel': {'fructans'},
        'weizenbrot': {'fructans'},
        'knoblauch': {'fructans'},
        'lauch': {'fructans'},
        'artischocke': {'fructans'},
        'roggenbrot': {'fructans', 'gos'},
        'reis': <String>{},
      };
      final day = _day(
        _test(subject: _fructans),
        meals: meals,
        groups: groups,
      )!;
      expect(day.avoidChips, hasLength(4));
      expect(day.avoidChips.take(2), ['Zwiebel', 'Weizenbrot']);
      expect(day.avoidChips, isNot(contains('Reis')));
    });

    test('a group: meals older than 30 days do not count', () {
      final day = _day(
        _test(subject: _fructans),
        meals: [
          _meal(DateTime(2026, 10, 20, 12), ['Zwiebel']),
        ],
        groups: {
          'zwiebel': {'fructans'},
        },
      )!;
      expect(day.avoidChips, TestCopy.groupExamples['fructans']);
    });

    test('a group the user never ate: the catalogue examples', () {
      final day = _day(_test(subject: _fructans))!;
      expect(day.avoidChips, ['Weizenbrot', 'Zwiebel', 'Knoblauch']);
    });

    test('the reintroduction phase keeps a group\'s foods', () {
      final day = _day(
        _test(subject: _fructans, phase: TestPhase.reintro, dayIndex: 6),
      )!;
      expect(day.avoidChips, TestCopy.groupExamples['fructans']);
    });
  });

  group('evening nudge', () {
    test('from 18:00 without a Bauchgefühl today', () {
      expect(_day(_test())!.eveningNudge, isFalse);
      expect(
        _day(_test(), now: DateTime(2026, 11, 27, 17, 59))!.eveningNudge,
        isFalse,
      );
      expect(
        _day(_test(), now: DateTime(2026, 11, 27, 18))!.eveningNudge,
        isTrue,
      );
      expect(
        _day(
          _test(),
          now: DateTime(2026, 11, 27, 20),
          gutFeelingToday: true,
        )!.eveningNudge,
        isFalse,
      );
    });

    test('never on the result day', () {
      final over = _test(phase: TestPhase.done, dayIndex: 8);
      expect(_day(over, now: DateTime(2026, 12, 3, 20))!.eveningNudge, isFalse);
    });
  });

  group('copy', () {
    test('the phase status: „Tag 3 von 5 ohne Zwiebel" / „Tag 1 von 3 wieder '
        'mit Zwiebel"; none once over', () {
      expect(
        TestCopy.phaseStatus(_zwiebel, TestPhase.leaveOut, 3, 5, 3),
        'Tag 3 von 5 ohne Zwiebel',
      );
      expect(
        TestCopy.phaseStatus(_zwiebel, TestPhase.reintro, 6, 5, 3),
        'Tag 1 von 3 wieder mit Zwiebel',
      );
      expect(
        TestCopy.phaseStatus(_fructans, TestPhase.reintro, 7, 5, 3),
        'Tag 2 von 3 wieder mit Fruktanen',
      );
      expect(TestCopy.phaseStatus(_zwiebel, TestPhase.done, 9, 5, 3), isNull);
    });

    test('Susi\'s group examples', () {
      expect(TestCopy.groupExamples, {
        'fructans': ['Weizenbrot', 'Zwiebel', 'Knoblauch'],
        'gos': ['Linsen', 'Kichererbsen'],
        'lactose': ['Milch', 'Joghurt'],
        'fructose': ['Apfel', 'Honig'],
        'sorbitol': ['Steinobst', 'zuckerfreier Kaugummi'],
        'mannitol': ['Pilze', 'Blumenkohl'],
      });
    });
  });
}
