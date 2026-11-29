import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/pattern_stats.dart';
import '../models/tolerance_test.dart';
import '../repositories/tolerance_test_repository.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import 'auth_provider.dart';
import 'pattern_stats_provider.dart';
import 'patterns_access_provider.dart';
import 'today_provider.dart';

export '../repositories/tolerance_test_repository.dart'
    show TestConflict, TestNotEnded;

const _log = AppLogger('ToleranceTest');

enum StartOutcome {
  started,

  /// Another test is active; the stats were reloaded and show it.
  conflict,

  /// Nothing was started: a failure, or Plus/the stats are locked or the
  /// restrictive guard holds (the UI offers no „Testen" then).
  failed,
}

/// Starts, stops and completes the signed-in user's tolerance test. Every
/// action does nothing while the Muster ([patternsLockedProvider]) or the stats
/// ([PatternStatsStateX.isLocked]) are locked.
class ToleranceTestActions {
  ToleranceTestActions(this._ref);

  final Ref _ref;

  /// Completions under way or done in this app run, by test id: each test
  /// is completed once, however often the stats arrive.
  final _completions = <String, Future<bool>>{};

  bool get _locked =>
      _ref.read(patternsLockedProvider) ||
      _ref.read(patternStatsProvider).isLocked;

  Future<void> _refresh() => _ref.read(patternStatsProvider.notifier).refresh();

  /// Starts a test of [s] tomorrow (the wall-clock date after
  /// [todayProvider]'s day) and refreshes the stats (its reminders follow
  /// them, `notificationSyncProvider`). An active test past its end is completed first (the
  /// one-active-test index would reject the insert otherwise).
  Future<StartOutcome> start(TestSubject s, {required String origin}) async {
    if (_locked) return StartOutcome.failed;
    final stats = _ref.read(patternStatsProvider).value;
    if (stats?.restrictive ?? false) return StartOutcome.failed;
    final userId = _ref.read(currentUserIdProvider);
    if (userId == null) return StartOutcome.failed;
    if (!await completeIfDone(stats?.test)) return StartOutcome.failed;

    final startsOn = addDays(_ref.read(todayProvider), 1);
    try {
      await _ref
          .read(toleranceTestRepositoryProvider)
          .start(s, origin: origin, startsOn: startsOn);
    } on TestConflict {
      _log.debug('start: another test is active');
      await _refresh();
      return StartOutcome.conflict;
    } catch (e) {
      // The type only: an error's details may carry the subject.
      _log.error('start failed: ${e.runtimeType}');
      return StartOutcome.failed;
    }
    await _refresh();
    return StartOutcome.started;
  }

  /// Stops the test (`stopped`, `ended_at` now) and refreshes the stats
  /// (which drops its reminders). Throws when the stop fails; one
  /// that changed no row ([TestNotEnded]: ended elsewhere) refreshes the
  /// stats first, so they show how it ended.
  Future<void> stop(String id) async {
    if (_locked) return;
    try {
      await _ref.read(toleranceTestRepositoryProvider).stop(id);
    } on TestNotEnded {
      unawaited(_refresh());
      rethrow;
    }
    await _refresh();
  }

  /// Completes [test] when it is still active but over (`phase: done`),
  /// once per test, then refreshes the stats. True unless that completion
  /// failed (a later call tries again).
  Future<bool> completeIfDone(ToleranceTestView? test) {
    if (test == null || !test.isActive || test.phase != TestPhase.done) {
      return Future.value(true);
    }
    if (_locked) return Future.value(false);
    return _completions[test.id] ??= _complete(test.id);
  }

  Future<bool> _complete(String id) async {
    try {
      await _ref.read(toleranceTestRepositoryProvider).complete(id);
    } catch (e) {
      _log.error('completing the test failed: ${e.runtimeType}');
      _completions.remove(id);
      return false;
    }
    unawaited(_refresh());
    return true;
  }
}

final toleranceTestActionsProvider = Provider<ToleranceTestActions>(
  ToleranceTestActions.new,
);

/// Starts a test of [s] tomorrow (local), refreshes [patternStatsProvider]
/// (its reminders follow them).
Future<StartOutcome> startToleranceTest(
  WidgetRef ref,
  TestSubject s, {
  required String origin,
}) => ref.read(toleranceTestActionsProvider).start(s, origin: origin);

/// Stops the test, refreshes the stats (its reminders go with them).
/// Throws when the stop fails.
Future<void> stopToleranceTest(WidgetRef ref, String id) =>
    ref.read(toleranceTestActionsProvider).stop(id);

/// Listens to [patternStatsProvider]: the first time a test arrives with
/// phase done and status active, completes it. Watched from the app shell;
/// while the Muster are locked it does not listen (no stats load for it). The
/// test's reminders come from the plan (`notificationSyncProvider`).
final toleranceTestCompleterProvider = Provider<void>((ref) {
  ref.watch(currentUserIdProvider);
  final actions = ref.read(toleranceTestActionsProvider);
  // Known locked (an unknown status reads open).
  if (ref.watch(patternsLockedProvider)) return;
  ref.listen<AsyncValue<PatternStats?>>(patternStatsProvider, (_, next) {
    // While loading (a user change) the value may be the previous user's.
    if (next.isLoading || next.isLocked) return;
    final test = next.value?.test;
    if (test == null) return;
    unawaited(actions.completeIfDone(test));
  }, fireImmediately: true);
});

/// Whether „Test starten" / „Testen" may be offered by the stats: loaded
/// ([AsyncData], not a reload or another user's value), not locked, not
/// restrictive, and no active test (also none past its end that is not
/// completed yet: the one-active-test index would reject the start; nor one
/// this build cannot read).
bool canOfferTest(AsyncValue<PatternStats?> stats) {
  // A rebuild (a user change) is an AsyncData that is still loading, with
  // the previous value.
  if (stats is! AsyncData<PatternStats?> || stats.isLoading) {
    return false;
  }
  final s = stats.value;
  if (s == null || s.restrictive || s.hasUnreadableTest) return false;
  return !(s.test?.isActive ?? false);
}

/// [canOfferTest] for the current state, with the Muster open.
final canOfferTestProvider = Provider.autoDispose<bool>((ref) {
  // Both watched, locked or not (as before the split).
  final plusLocked = ref.watch(patternsLockedProvider);
  final stats = ref.watch(patternStatsProvider);
  return !plusLocked && canOfferTest(stats);
});
