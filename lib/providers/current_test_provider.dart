import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/pattern_stats.dart';
import '../models/tolerance_test.dart';
import '../services/pattern_stats_service.dart';
import '../utils/retry_helper.dart';
import '../utils/settled_value.dart';
import 'auth_provider.dart';
import 'entries_provider.dart';
import 'patterns_access_provider.dart';
import 'today_provider.dart';

/// The signed-in user's tests from core's `tolerance-tests` (the test with
/// its days and result, and the finished ones), for when the pattern stats
/// can't carry them: the Muster are locked and core answers 402 for all of
/// pattern-stats. A test started in the free days may finish then (its Home
/// card, reminders, completion and stop) and keeps its result; only new
/// tests are Plus-gated. Read only while [shownPatternStatsProvider] is
/// null; fetched again on a new day, after an entry write (the test's days
/// and result follow the diary) and after a start, stop or completion
/// ([ToleranceTestActions]). Null while signed out or without a health
/// consent (403).
final lockedTestsProvider = FutureProvider.autoDispose<ToleranceTests?>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  ref.watch(todayProvider);
  // A refresh, not a reload: the test stays shown while it fetches.
  ref.listen(entriesRevisionProvider, (_, _) => ref.invalidateSelf());
  if (userId == null) return null;
  return ref.read(patternStatsServiceProvider).fetchTests();
}, retry: noRetry);

/// The one source of the user's current tolerance test (running, or its
/// result shown) as of today ([ToleranceTestView.asOf]: the phase and day
/// follow the wall clock, never a snapshot fetched yesterday): the pattern
/// stats' test while the Muster are open, else core's `tolerance-tests`
/// ([lockedTestsProvider]); both with its days and result. Null while
/// signed out, unknown (loading after a user change, failed) or without
/// one.
///
/// Read by Home's test card, the review card's test line, the test
/// reminders, the completer and the test page.
final currentTestProvider = Provider.autoDispose<ToleranceTestView?>((ref) {
  final today = ref.watch(todayProvider);
  return ref.watch(_testsProvider)?.test?.asOf(today);
});

/// The finished tests for „Deine Tests", newest first, with their results:
/// the pattern stats' `tested` while the Muster are open, else core's
/// `tolerance-tests` ([lockedTestsProvider]). Null while unknown.
final testHistoryProvider = Provider.autoDispose<List<TestedItem>?>(
  (ref) => ref.watch(_testsProvider)?.tested,
);

/// The test and the finished tests from the pattern stats while they are
/// shown, else from [lockedTestsProvider]; null while unknown.
final _testsProvider = Provider.autoDispose<ToleranceTests?>((ref) {
  final stats = ref.watch(shownPatternStatsProvider);
  if (stats != null) {
    final s = stats.currentValue;
    return s == null ? null : ToleranceTests(test: s.test, tested: s.tested);
  }
  return ref.watch(lockedTestsProvider).currentValue;
});
