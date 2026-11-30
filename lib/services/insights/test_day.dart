import 'package:flutter/foundation.dart';

import '../../config/constants.dart';
import '../../models/meal_entry.dart';
import '../../models/tolerance_test.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/ingredient_key.dart';
import 'test_copy.dart';

/// Today in a running tolerance test, as Home's test card and the running
/// test screen guide it (spec §9 „Guided test").
class TestDay {
  const TestDay({
    required this.subject,
    required this.startsOn,
    required this.dayIndex,
    required this.totalDays,
    required this.leaveOutDays,
    required this.phase,
    required this.avoidChips,
    required this.eveningNudge,
  });

  final TestSubject subject;

  /// The first leave-out day (wall-clock date, at midnight).
  final DateTime startsOn;

  /// 1-based day of the test (as of today); once the test is over
  /// [totalDays] (leave-out + reintroduction days).
  final int dayIndex;
  final int totalDays;
  final int leaveOutDays;
  final TestPhase phase;

  /// What to leave out (and, for a group, what comes back): an
  /// ingredient's name, a group's foods; empty on the result day.
  final List<String> avoidChips;

  /// From [AppConstants.testEveningNudgeHour] without a Bauchgefühl today,
  /// while the test runs.
  final bool eveningNudge;

  int get reintroDays => totalDays - leaveOutDays;

  /// Today's dot ([testTodayDot]): [totalDays] on the result day (all
  /// filled).
  int get todayDot => testTodayDot(phase, dayIndex, totalDays);

  /// „Tag 3 von 5 ohne Zwiebel"; null on the result day.
  String? get status => TestCopy.status(
    subject,
    phase,
    startsOn,
    dayIndex,
    leaveOutDays,
    reintroDays,
  );

  @override
  bool operator ==(Object other) =>
      other is TestDay &&
      other.subject == subject &&
      other.startsOn == startsOn &&
      other.dayIndex == dayIndex &&
      other.totalDays == totalDays &&
      other.leaveOutDays == leaveOutDays &&
      other.phase == phase &&
      other.eveningNudge == eveningNudge &&
      listEquals(other.avoidChips, avoidChips);

  @override
  int get hashCode => Object.hash(
    subject,
    startsOn,
    dayIndex,
    totalDays,
    leaveOutDays,
    phase,
    eveningNudge,
    Object.hashAll(avoidChips),
  );
}

/// The most foods a group's chips show.
const maxGroupChips = 4;

/// Today in [t] as of [now] (the wall clock; its phase and day
/// [ToleranceTestView.asOf] today, never the fetched snapshot's); null
/// without a test, before its first day, once stopped, and for an over test
/// after its result day.
///
/// A group's chips are the user's own foods of [last30Days] (meals of the
/// last 30 wall-clock days) whose high groups ([groupsByKey], by
/// [ingredientKey]) carry it, the most eaten first, up to
/// [maxGroupChips]; without any, [TestCopy.groupExamples].
TestDay? testDayFor(
  ToleranceTestView? t, {
  required List<MealEntry> last30Days,
  required DateTime now,
  required bool gutFeelingToday,
  Map<String, Set<String>> groupsByKey = const {},
}) {
  final today = startOfDay(now);
  t = t?.asOf(today);
  if (t == null || t.status == 'stopped' || t.dayIndex < 1) return null;
  if (t.phase == TestPhase.done && !isSameDay(today, t.resultDay)) {
    return null;
  }
  final s = t.subject;
  final chips = switch (t.phase) {
    TestPhase.done => const <String>[],
    _ when s.kind == 'group' => _groupFoods(
      s.key,
      last30Days,
      today,
      groupsByKey,
    ),
    TestPhase.leaveOut => [s.name],
    // An ingredient names itself in „Heute wieder mit".
    TestPhase.reintro => const <String>[],
  };
  return TestDay(
    subject: s,
    startsOn: t.startsOn,
    dayIndex: t.dayIndex,
    totalDays: t.totalDays,
    leaveOutDays: t.leaveOutDays,
    phase: t.phase,
    avoidChips: chips,
    eveningNudge:
        now.hour >= AppConstants.testEveningNudgeHour &&
        !gutFeelingToday &&
        t.phase != TestPhase.done,
  );
}

List<String> _groupFoods(
  String group,
  List<MealEntry> meals,
  DateTime today,
  Map<String, Set<String>> groupsByKey,
) {
  final from = addDays(today, -29);
  final counts = <String, int>{};
  final names = <String, String>{};
  for (final m in meals) {
    if (m.trackedAt.isBefore(from)) continue;
    for (final raw in m.ingredients) {
      final key = ingredientKey(raw);
      if (key.isEmpty || !(groupsByKey[key]?.contains(group) ?? false)) {
        continue;
      }
      counts[key] = (counts[key] ?? 0) + 1;
      names.putIfAbsent(key, raw.trim);
    }
  }
  if (counts.isEmpty) return TestCopy.groupExamples[group] ?? const [];
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  return [for (final k in keys.take(maxGroupChips)) names[k]!];
}
