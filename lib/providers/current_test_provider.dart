import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/tolerance_test.dart';
import '../repositories/tolerance_test_repository.dart';
import '../utils/date_format_utils.dart';
import '../utils/retry_helper.dart';
import '../utils/settled_value.dart';
import 'auth_provider.dart';
import 'patterns_access_provider.dart';
import 'today_provider.dart';

/// How long a completed test stays the current one (core's
/// `RESULT_SHOWN_DAYS`).
const resultShownDays = 14;

/// The signed-in user's own `tolerance_tests` rows (PostgREST, RLS), newest
/// first, for when the pattern stats can't carry the tests: the Muster are
/// locked and core answers 402 for all of pattern-stats. A test started in
/// the free days may finish then (its Home card, reminders, completion and
/// stop); only new tests are Plus-gated. Read only while
/// [shownPatternStatsProvider] is null; fetched again on a new day and
/// after a start, stop or completion ([ToleranceTestActions]). Empty while
/// signed out.
final ownTestsProvider = FutureProvider.autoDispose<List<ToleranceTestView>>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  final today = ref.watch(todayProvider);
  if (userId == null) return const [];
  final rows = await ref.read(toleranceTestRepositoryProvider).fetchOwn();
  return [for (final r in rows) toleranceTestFromRow(r, today: today)];
}, retry: noRetry);

/// The current test in [rows] (newest first) as of [today]: the active one,
/// else the latest completed within [resultShownDays] of its result day
/// (as core picks `test`); null without one.
ToleranceTestView? ownCurrentTest(
  List<ToleranceTestView>? rows,
  DateTime today,
) {
  if (rows == null) return null;
  for (final t in rows) {
    if (t.isActive) return t.asOf(today);
  }
  for (final t in rows) {
    if (t.status == 'completed' &&
        daysBetween(t.resultDay, today) < resultShownDays) {
      return t;
    }
  }
  return null;
}

/// The one source of the user's current tolerance test (running, or its
/// result shown) as of today ([ToleranceTestView.asOf]: the phase and day
/// follow the wall clock, never a snapshot fetched yesterday): the pattern
/// stats' test while the Muster are open (with its days and result); while
/// they are locked the user's own rows ([ownTestsProvider]: no days, no
/// result — core computes results only in pattern-stats). Null while signed
/// out, unknown (loading after a user change, failed) or without one.
///
/// Read by Home's test card, the review card's test line, the test
/// reminders, the completer and the test page.
final currentTestProvider = Provider.autoDispose<ToleranceTestView?>((ref) {
  final today = ref.watch(todayProvider);
  final stats = ref.watch(shownPatternStatsProvider);
  if (stats != null) return stats.currentValue?.test?.asOf(today);
  return ownCurrentTest(ref.watch(ownTestsProvider).currentValue, today);
});

/// The finished tests for „Deine Tests", newest first: the pattern stats'
/// `tested` (with results) while the Muster are open; while locked the
/// user's own completed rows (and active ones past their end) of the last
/// 180 days, without results. Null while unknown.
final testHistoryProvider = Provider.autoDispose<List<TestHistoryItem>?>((ref) {
  final stats = ref.watch(shownPatternStatsProvider);
  if (stats != null) {
    final tested = stats.currentValue?.tested;
    return tested == null
        ? null
        : [for (final t in tested) TestHistoryItem.of(t)];
  }
  final rows = ref.watch(ownTestsProvider).currentValue;
  if (rows == null) return null;
  final today = ref.watch(todayProvider);
  return [
    for (final t in rows)
      if (t.status == 'completed' ||
          (t.isActive && t.asOf(today).phase == TestPhase.done))
        TestHistoryItem(subject: t.subject, endedOn: t.resultDay),
  ];
});
