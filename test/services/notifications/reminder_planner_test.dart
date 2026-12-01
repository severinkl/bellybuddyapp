import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/services/insights/test_copy.dart';
import 'package:belly_buddy/services/notifications/reminder_planner.dart';
import 'package:belly_buddy/services/reminder_copy.dart';

/// Every switch on, no quiet hours unless a test sets them.
const _allOn = UserProfile(
  remindersEnabled: true,
  mealReminderTimes: ['12:30', '18:30'],
  dailySummaryEnabled: true,
  dailyReviewTime: '20:00',
  testReminders: true,
  weeklyRecapReminder: true,
  quietHoursEnabled: false,
);

MealEntry _meal(DateTime at) =>
    MealEntry(id: 'm${at.toIso8601String()}', trackedAt: at, title: 'Essen');

ToleranceTestView _test({
  required DateTime startsOn,
  String kind = 'ingredient',
  String key = 'onion',
  String name = 'Zwiebel',
  String status = 'active',
}) => ToleranceTestView(
  id: 't1',
  subject: TestSubject(kind, key, name),
  origin: 'picked',
  status: status,
  phase: TestPhase.leaveOut,
  startsOn: startsOn,
  leaveOutDays: 5,
  reintroDays: 3,
  dayIndex: 0,
  days: const [],
);

List<PlannedNotification> _plan({
  UserProfile profile = _allOn,
  required DateTime now,
  List<MealEntry> todayMeals = const [],
  bool gutFeelingToday = false,
  bool reviewDoneToday = false,
  ToleranceTestView? test,
  bool recapOpenedThisWeek = false,
  String? buddyName,
  int seed = 1,
}) => planNotifications(
  profile: profile,
  now: now,
  todayMeals: todayMeals,
  gutFeelingToday: gutFeelingToday,
  reviewDoneToday: reviewDoneToday,
  test: test,
  recapOpenedThisWeek: recapOpenedThisWeek,
  buddyName: buddyName,
  random: Random(seed),
);

PlannedNotification? _byId(List<PlannedNotification> plan, int id) {
  for (final n in plan) {
    if (n.id == id) return n;
  }
  return null;
}

Iterable<PlannedNotification> _kind(
  List<PlannedNotification> plan,
  PlannedKind kind,
) => plan.where((n) => n.kind == kind);

void main() {
  // Sunday 2026-11-29.
  final sundayMorning = DateTime(2026, 11, 29, 8);

  group('Review Focus 1: a meal logged before a slot skips it today only', () {
    final now = DateTime(2026, 11, 29, 12, 10);
    final profile = _allOn.copyWith(mealReminderTimes: ['12:30']);

    test('a meal at 11:50 cancels today 12:30, tomorrow 12:30 stays', () {
      final plan = _plan(
        profile: profile,
        now: now,
        todayMeals: [_meal(DateTime(2026, 11, 29, 11, 50))],
      );
      expect(_byId(plan, 1100), isNull);
      final tomorrow = _byId(plan, 1110)!;
      expect(tomorrow.at, DateTime(2026, 11, 30, 12, 30));
      expect(tomorrow.kind, PlannedKind.meal);
      expect(tomorrow.route, RoutePaths.mealTracker);
    });

    test('a meal at 09:00 (more than 3 h before) keeps today 12:30', () {
      final plan = _plan(
        profile: profile,
        now: now,
        todayMeals: [_meal(DateTime(2026, 11, 29, 9))],
      );
      expect(_byId(plan, 1100)!.at, DateTime(2026, 11, 29, 12, 30));
    });

    test('the window is inclusive at both ends', () {
      for (final at in [
        DateTime(2026, 11, 29, 9, 30),
        DateTime(2026, 11, 29, 12, 30),
      ]) {
        final plan = _plan(
          profile: profile,
          now: DateTime(2026, 11, 29, 8),
          todayMeals: [_meal(at)],
        );
        expect(_byId(plan, 1100), isNull, reason: '$at');
      }
    });

    test('trackedAt in the UTC slot is read by its wall-clock fields', () {
      final plan = _plan(
        profile: profile,
        now: now,
        todayMeals: [_meal(DateTime.utc(2026, 11, 29, 11, 50))],
      );
      expect(_byId(plan, 1100), isNull);
    });
  });

  group('Review Focus 2: the evening reminder today', () {
    test('no Bauchgefühl today at 19:00 → 20:00 with the Bauchgefühl text', () {
      final plan = _plan(now: DateTime(2026, 11, 29, 19));
      final evening = _byId(plan, 2100)!;
      expect(evening.at, DateTime(2026, 11, 29, 20));
      expect(evening.kind, PlannedKind.evening);
      expect(evening.body, ReminderCopy.eveningGutFeeling);
      expect(
        evening.body,
        "Bauch-Check! Wie geht's ihm heute? Trag kurz dein Bauchgefühl ein.",
      );
      expect(evening.route, RoutePaths.gutFeelingTracker);
    });

    test('Bauchgefühl done, review open → the review text, Home', () {
      final evening = _byId(
        _plan(now: DateTime(2026, 11, 29, 19), gutFeelingToday: true),
        2100,
      )!;
      expect(evening.body, 'Dein Tagesrückblick ist da.');
      expect(evening.route, RoutePaths.dashboard);
    });

    test('both done → none today, the days ahead stay', () {
      final plan = _plan(
        now: DateTime(2026, 11, 29, 19),
        gutFeelingToday: true,
        reviewDoneToday: true,
      );
      expect(_byId(plan, 2100), isNull);
      final ahead = _byId(plan, 2101)!;
      expect(ahead.at, DateTime(2026, 11, 30, 20));
      expect(ahead.body, 'Wie war dein Tag? Erzähl mal, ich bin ganz Bauch.');
      expect(ahead.route, RoutePaths.dashboard);
    });

    test('days 1..6 always read the days-ahead text', () {
      final plan = _plan(now: DateTime(2026, 11, 29, 19));
      final ahead = _kind(plan, PlannedKind.evening).where((n) => n.id != 2100);
      expect(ahead.map((n) => n.id), [2101, 2102, 2103, 2104, 2105, 2106]);
      expect(ahead.map((n) => n.body).toSet(), {ReminderCopy.eveningAhead});
    });
  });

  test('master off → nothing', () {
    final plan = _plan(
      profile: _allOn.copyWith(notificationsEnabled: false),
      now: sundayMorning,
      test: _test(startsOn: DateTime(2026, 11, 30)),
    );
    expect(plan, isEmpty);
  });

  group('per-type switches', () {
    final test_ = _test(startsOn: DateTime(2026, 11, 26));

    test('meal reminders off → no meals, the rest stays', () {
      final plan = _plan(
        profile: _allOn.copyWith(remindersEnabled: false),
        now: sundayMorning,
        test: test_,
      );
      expect(_kind(plan, PlannedKind.meal), isEmpty);
      expect(_kind(plan, PlannedKind.evening), isNotEmpty);
      expect(_kind(plan, PlannedKind.weeklyRecap), isNotEmpty);
    });

    test('evening off → no evening', () {
      final plan = _plan(
        profile: _allOn.copyWith(dailySummaryEnabled: false),
        now: sundayMorning,
      );
      expect(_kind(plan, PlannedKind.evening), isEmpty);
      expect(_kind(plan, PlannedKind.meal), isNotEmpty);
    });

    test('test reminders off → no test reminder', () {
      final plan = _plan(
        profile: _allOn.copyWith(testReminders: false),
        now: sundayMorning,
        test: test_,
      );
      expect(plan.where((n) => n.id >= 3001 && n.id <= 3003), isEmpty);
    });

    test('recap off → no recap', () {
      final plan = _plan(
        profile: _allOn.copyWith(weeklyRecapReminder: false),
        now: sundayMorning,
      );
      expect(_kind(plan, PlannedKind.weeklyRecap), isEmpty);
    });

    test('a meal list with more than 4 times plans the first 4', () {
      final plan = _plan(
        profile: _allOn.copyWith(
          mealReminderTimes: ['08:00', '11:00', '13:00', '16:00', '19:00'],
        ),
        now: DateTime(2026, 11, 29, 6),
      );
      final today = _kind(plan, PlannedKind.meal).where((n) => n.id < 1110);
      expect(today.map((n) => n.id), [1100, 1101, 1102, 1103]);
    });
  });

  group('test reminders', () {
    test('reintro and result at 09:00 with the TestCopy texts', () {
      // Started Thu 26.11.: reintro Tue 1.12., result Fri 4.12.
      final t = _test(startsOn: DateTime(2026, 11, 26));
      final plan = _plan(now: sundayMorning, test: t);
      final reintro = _byId(plan, 3001)!;
      expect(reintro.kind, PlannedKind.testReintro);
      expect(reintro.at, DateTime(2026, 12, 1, 9));
      expect(reintro.body, TestCopy.reintroNotification(t.subject));
      expect(reintro.route, RoutePaths.toleranceTest);
      final result = _byId(plan, 3002)!;
      expect(result.kind, PlannedKind.testResult);
      expect(result.at, DateTime(2026, 12, 4, 9));
      expect(result.body, TestCopy.resultNotification);
      expect(_byId(plan, 3003), isNull, reason: 'the start day has passed');
    });

    test('a start day ahead gets the start text', () {
      final plan = _plan(
        now: sundayMorning,
        test: _test(startsOn: DateTime(2026, 11, 30)),
      );
      final start = _byId(plan, 3003)!;
      expect(start.kind, PlannedKind.testStart);
      expect(start.at, DateTime(2026, 11, 30, 9));
      expect(start.body, 'Heute geht dein Test los: 5 Tage ohne Zwiebel.');
      expect(start.route, RoutePaths.toleranceTest);
    });

    test('a group reads as its foods', () {
      final plan = _plan(
        now: sundayMorning,
        test: _test(
          startsOn: DateTime(2026, 11, 29),
          kind: 'group',
          key: 'fructans',
          name: 'Fruktane',
        ),
      );
      expect(
        _byId(plan, 3003)!.body,
        'Heute geht dein Test los: 5 Tage ohne Lebensmittel mit Fruktanen.',
      );
    });

    test('a start today after 09:00 is in the past', () {
      final plan = _plan(
        now: DateTime(2026, 11, 29, 10),
        test: _test(startsOn: DateTime(2026, 11, 29)),
      );
      expect(_byId(plan, 3003), isNull);
    });

    test('days beyond the 7 are not planned', () {
      final plan = _plan(
        now: sundayMorning,
        test: _test(startsOn: DateTime(2026, 12, 6)),
      );
      expect(plan.where((n) => n.id >= 3001 && n.id <= 3003), isEmpty);
    });

    test('a test that is no longer active gets none', () {
      final plan = _plan(
        now: sundayMorning,
        test: _test(startsOn: DateTime(2026, 11, 26), status: 'stopped'),
      );
      expect(plan.where((n) => n.id >= 3001 && n.id <= 3003), isEmpty);
    });
  });

  group('weekly recap', () {
    test('Monday 09:00 with the recap text', () {
      final recap = _byId(_plan(now: sundayMorning), 3200)!;
      expect(recap.kind, PlannedKind.weeklyRecap);
      expect(recap.at, DateTime(2026, 11, 30, 9));
      expect(recap.body, 'Dein Wochenrückblick ist da. Magst du reinschauen?');
      expect(recap.route, RoutePaths.dashboard);
    });

    test('opened this week suppresses only this week\'s Monday', () {
      final monday = DateTime(2026, 11, 30, 7);
      expect(
        _byId(_plan(now: monday, recapOpenedThisWeek: true), 3200),
        isNull,
      );
      expect(_byId(_plan(now: monday), 3200)!.at, DateTime(2026, 11, 30, 9));
      // Sunday: the next Monday is next week's.
      expect(
        _byId(_plan(now: sundayMorning, recapOpenedThisWeek: true), 3200)!.at,
        DateTime(2026, 11, 30, 9),
      );
    });

    test('Monday after 09:00 → next Monday is out of the 7 days', () {
      expect(_byId(_plan(now: DateTime(2026, 11, 30, 10)), 3200), isNull);
    });
  });

  group('quiet hours', () {
    test('insideQuietHours: the planner\'s rule, for a picked time', () {
      final night = _allOn.copyWith(
        quietHoursEnabled: true,
        quietStart: '22:00',
        quietEnd: '07:00',
      );
      expect(insideQuietHours(night, '23:00'), isTrue);
      expect(insideQuietHours(night, '22:00'), isTrue);
      expect(insideQuietHours(night, '06:59'), isTrue);
      expect(insideQuietHours(night, '07:00'), isFalse);
      expect(insideQuietHours(night, '12:30'), isFalse);
      final noon = night.copyWith(quietStart: '12:00', quietEnd: '14:00');
      expect(insideQuietHours(noon, '12:00'), isTrue);
      expect(insideQuietHours(noon, '14:00'), isFalse);
      expect(
        insideQuietHours(night.copyWith(quietEnd: '22:00'), '23:00'),
        isFalse,
      );
      expect(
        insideQuietHours(night.copyWith(quietHoursEnabled: false), '23:00'),
        isFalse,
      );
      expect(insideQuietHours(night, 'nope'), isFalse);
    });

    test('meal, evening and recap inside are dropped', () {
      final plan = _plan(
        profile: _allOn.copyWith(
          mealReminderTimes: ['08:00', '12:30'],
          dailyReviewTime: '21:00',
          quietHoursEnabled: true,
          quietStart: '20:30',
          quietEnd: '09:30',
        ),
        now: sundayMorning,
        test: _test(startsOn: DateTime(2026, 11, 26)),
      );
      expect(_kind(plan, PlannedKind.meal).map((n) => n.at.hour).toSet(), {12});
      expect(_kind(plan, PlannedKind.evening), isEmpty);
      expect(_kind(plan, PlannedKind.weeklyRecap), isEmpty);
      // The test reminder at 09:00 moves to the quiet end.
      expect(_byId(plan, 3001)!.at, DateTime(2026, 12, 1, 9, 30));
      expect(_byId(plan, 3002)!.at, DateTime(2026, 12, 4, 9, 30));
    });

    test('over midnight: 23:00 and 06:00 inside, 07:00 (end) outside', () {
      final plan = _plan(
        profile: _allOn.copyWith(
          mealReminderTimes: ['06:00', '07:00', '23:00'],
          quietHoursEnabled: true,
          quietStart: '22:00',
          quietEnd: '07:00',
        ),
        now: DateTime(2026, 11, 29, 5),
      );
      expect(_kind(plan, PlannedKind.meal).map((n) => n.at.hour).toSet(), {7});
    });

    test('within a day: start inclusive, end exclusive', () {
      final plan = _plan(
        profile: _allOn.copyWith(
          mealReminderTimes: ['12:00', '13:00', '14:00'],
          quietHoursEnabled: true,
          quietStart: '12:00',
          quietEnd: '14:00',
        ),
        now: DateTime(2026, 11, 29, 5),
      );
      expect(_kind(plan, PlannedKind.meal).map((n) => n.at.hour).toSet(), {14});
    });

    test('start == end: never quiet', () {
      final plan = _plan(
        profile: _allOn.copyWith(
          mealReminderTimes: ['12:30'],
          quietHoursEnabled: true,
          quietStart: '12:30',
          quietEnd: '12:30',
        ),
        now: DateTime(2026, 11, 29, 5),
      );
      expect(_kind(plan, PlannedKind.meal), hasLength(7));
    });

    test('quiet hours switched off: times inside stay', () {
      final plan = _plan(
        profile: _allOn.copyWith(
          mealReminderTimes: ['23:00'],
          quietStart: '22:00',
          quietEnd: '07:00',
        ),
        now: DateTime(2026, 11, 29, 5),
      );
      expect(_kind(plan, PlannedKind.meal), hasLength(7));
    });
  });

  test('≤ 40 items with 4 meal times + evening + test + recap', () {
    final plan = _plan(
      profile: _allOn.copyWith(
        mealReminderTimes: ['08:00', '12:30', '15:00', '18:30'],
      ),
      now: DateTime(2026, 11, 29, 0, 1),
      // Starts tomorrow: start (+1) and reintro (+6) fall in the 7 days.
      test: _test(startsOn: DateTime(2026, 11, 30)),
    );
    expect(plan.length, lessThanOrEqualTo(40));
    expect(_kind(plan, PlannedKind.meal), hasLength(28));
    expect(_kind(plan, PlannedKind.evening), hasLength(7));
    expect(_kind(plan, PlannedKind.weeklyRecap), hasLength(1));
    expect(plan.map((n) => n.id).toSet(), hasLength(plan.length));
  });

  test('DST week: every reminder keeps its wall-clock time', () {
    // Europe's switch is Sunday 2026-03-29.
    final plan = _plan(
      profile: _allOn.copyWith(mealReminderTimes: ['12:30']),
      now: DateTime(2026, 3, 27, 6),
    );
    final meals = _kind(plan, PlannedKind.meal).toList();
    expect(meals.map((n) => n.at), [
      for (var d = 27; d <= 31; d++) DateTime(2026, 3, d, 12, 30),
      DateTime(2026, 4, 1, 12, 30),
      DateTime(2026, 4, 2, 12, 30),
    ]);
    expect(meals.map((n) => n.id), [1100, 1110, 1120, 1130, 1140, 1150, 1160]);
  });

  test('nothing in the past at 23:59', () {
    final now = DateTime(2026, 11, 29, 23, 59);
    final plan = _plan(now: now);
    expect(plan.every((n) => n.at.isAfter(now)), isTrue);
    expect(plan.where((n) => n.at.day == 29), isEmpty);
    expect(_byId(plan, 1110), isNotNull);
  });

  test('sorted by time', () {
    final plan = _plan(
      now: sundayMorning,
      test: _test(startsOn: DateTime(2026, 11, 26)),
    );
    for (var i = 1; i < plan.length; i++) {
      expect(plan[i].at.isBefore(plan[i - 1].at), isFalse);
    }
  });

  group('meal texts', () {
    test('a seeded Random gives the same plan', () {
      List<String> bodies() => _plan(
        now: sundayMorning,
        buddyName: 'Bobo',
        seed: 7,
      ).map((n) => n.body).toList();
      expect(bodies(), bodies());
    });

    test('from the slot pools; the Buddy\'s name when given', () {
      final plan = _plan(now: sundayMorning, buddyName: 'Bobo');
      final midday = _byId(plan, 1100)!;
      final evening = _byId(plan, 1101)!;
      expect(
        ReminderCopy.buddyMealPools[TimeSlot.midday]!.map(
          (l) => l.replaceAll('{name}', 'Bobo'),
        ),
        contains(midday.body),
      );
      expect(
        ReminderCopy.buddyMealPools[TimeSlot.evening]!.map(
          (l) => l.replaceAll('{name}', 'Bobo'),
        ),
        contains(evening.body),
      );
    });

    test('without a Buddy name from the plain pools', () {
      final plan = _plan(now: sundayMorning);
      expect(
        ReminderCopy.mealPools[TimeSlot.midday]!,
        contains(_byId(plan, 1100)!.body),
      );
    });
  });
}
