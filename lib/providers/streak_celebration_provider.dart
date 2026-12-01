import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/constants.dart';
import '../screens/buddy/streak_goal_picker.dart' show streakGoalChoices;
import '../services/buddy/streak_celebration.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';

const _log = AppLogger('StreakCelebration');

/// The streak celebration waiting to be shown (null: none). The entry
/// logger [offer]s it after today's first counting entry; the app's gate
/// [take]s it once nothing covers the page and shows it.
///
/// Each day celebrates once per user and device: a day counts as
/// celebrated in memory once its celebration is taken, and is flagged in
/// SharedPreferences once its page is up ([confirmShown]; one key per user
/// holding the last celebrated day); a flagged day is
/// never offered again, also after a restart. Undoing the entry that
/// started a celebration [revoke]s it (also while or after it shows), so
/// the day's next first entry celebrates. A celebration still pending at
/// local midnight ([buddyClockProvider]) is dropped: its day is over, and
/// the new day's first entry celebrates.
///
/// Per signed-in user: another user starts empty. Signed out, every method
/// is a no-op (false / null).
class StreakCelebrationNotifier extends Notifier<StreakCelebration?> {
  /// Days taken or marked celebrated this session (local midnight).
  final _celebrated = <DateTime>{};

  /// The goal was asked this session (also when its flag failed to save).
  bool _goalAsked = false;

  /// The celebration [take]n last, until [revoke]d.
  StreakCelebration? _taken;

  String? _userId;

  @override
  StreakCelebration? build() {
    _userId = ref.watch(currentUserIdProvider);
    _celebrated.clear();
    _goalAsked = false;
    _taken = null;
    return null;
  }

  /// Makes [c] pending, unless one is pending already or its day was
  /// celebrated (this session or flagged earlier).
  Future<void> offer(StreakCelebration c) async {
    final userId = _userId;
    _dropStale();
    if (userId == null || state != null || celebratedOn(c.today)) return;
    final prefs = await _prefs();
    if (!ref.isCurrentUser(userId)) return;
    if (prefs?.getString(_celebratedKey(userId)) == formatIsoDate(c.today)) {
      _celebrated.add(startOfDay(c.today));
      return;
    }
    _dropStale();
    if (state != null || celebratedOn(c.today)) return;
    state = c;
  }

  /// Drops a pending celebration of an earlier day (its entry came before
  /// midnight, and nothing let it show since): its day is over.
  void _dropStale() {
    final c = state;
    if (c == null || isSameDay(c.today, ref.read(buddyClockProvider)())) {
      return;
    }
    state = null;
  }

  /// Returns the pending celebration and clears it. Its day counts as
  /// celebrated in memory from now on; the flag is saved once its page is
  /// up ([confirmShown]), or the day is freed again when it never showed
  /// ([untake]).
  StreakCelebration? take() {
    _dropStale();
    final c = state;
    if (c == null || _userId == null) return null;
    state = null;
    _taken = c;
    _celebrated.add(startOfDay(c.today));
    return c;
  }

  /// [c] (just [take]n) shows: its day's flag is saved (fire-and-forget,
  /// a failure is logged). Revoked meanwhile: nothing.
  void confirmShown(StreakCelebration c) {
    if (!identical(_taken, c)) return;
    unawaited(markCelebrated(c.today));
  }

  /// [c] (just [take]n) never showed (a redirect swallowed its page): it is
  /// pending again, unless another is.
  void untake(StreakCelebration c) {
    if (!identical(_taken, c)) return;
    _taken = null;
    _celebrated.remove(startOfDay(c.today));
    state ??= c;
  }

  /// The entry that started [c] was undone: pending, [c] is dropped; taken
  /// (showing or shown), its day is freed again (in memory and its saved
  /// flag) and its page closes ([streakCelebrationRevokedProvider]). Either
  /// way the day's next first entry celebrates. Any other celebration
  /// stays.
  void revoke(StreakCelebration c) {
    if (identical(state, c)) {
      state = null;
      return;
    }
    if (!identical(_taken, c)) return;
    final userId = _userId;
    _taken = null;
    _celebrated.remove(startOfDay(c.today));
    ref.read(streakCelebrationRevokedProvider.notifier).revoked(c);
    if (userId == null) return;
    unawaited(_unflag(userId, c.today));
  }

  Future<void> _unflag(String userId, DateTime day) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _celebratedKey(userId);
      if (prefs.getString(key) == formatIsoDate(day)) await prefs.remove(key);
    } catch (e, st) {
      _log.error('Removing the celebrated flag failed', e, st);
    }
  }

  /// Whether [day]'s celebration was taken or marked this session.
  bool celebratedOn(DateTime day) =>
      _userId != null && _celebrated.contains(startOfDay(day));

  /// Flags [day] as celebrated: in memory at once (a celebration of [day]
  /// still pending is dropped), then in SharedPreferences (a failure is
  /// logged).
  Future<void> markCelebrated(DateTime day) async {
    final userId = _userId;
    if (userId == null) return;
    _celebrated.add(startOfDay(day));
    if (state case final c? when isSameDay(c.today, day)) state = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_celebratedKey(userId), formatIsoDate(day));
    } catch (e, st) {
      _log.error('Saving the celebrated flag failed', e, st);
    }
  }

  /// Whether to ask for a streak goal after the celebration of [day]: no
  /// goal is set ([status]), one is left to pick, and it was never asked.
  Future<bool> goalAskDue(BuddyStatus? status, int day) async {
    final userId = _userId;
    if (userId == null || status == null || _goalAsked) return false;
    if (status.state.streakGoal != null) return false;
    if (streakGoalChoices(day).isEmpty) return false;
    final prefs = await _prefs();
    if (!ref.isCurrentUser(userId) || _goalAsked) return false;
    return !(prefs?.getBool(_goalAskedKey(userId)) ?? false);
  }

  /// The goal was asked: never again for this user on this device.
  Future<void> markGoalAsked() async {
    final userId = _userId;
    if (userId == null) return;
    _goalAsked = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_goalAskedKey(userId), true);
    } catch (e, st) {
      _log.error('Saving the goal-asked flag failed', e, st);
    }
  }

  /// The flags; null (logged) when they can't be read: then none is set.
  Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (e, st) {
      _log.error('Celebration flags unavailable', e, st);
      return null;
    }
  }

  static String _celebratedKey(String userId) =>
      '${AppConstants.keyStreakCelebratedPrefix}$userId';

  static String _goalAskedKey(String userId) =>
      '${AppConstants.keyStreakGoalAskedPrefix}$userId';
}

final streakCelebrationProvider =
    NotifierProvider<StreakCelebrationNotifier, StreakCelebration?>(
      StreakCelebrationNotifier.new,
    );

/// The celebration revoked last ([StreakCelebrationNotifier.revoke]): its
/// page, still up, closes.
class StreakCelebrationRevokedNotifier extends Notifier<StreakCelebration?> {
  @override
  StreakCelebration? build() {
    ref.watch(currentUserIdProvider);
    return null;
  }

  void revoked(StreakCelebration c) => state = c;
}

final streakCelebrationRevokedProvider =
    NotifierProvider<StreakCelebrationRevokedNotifier, StreakCelebration?>(
      StreakCelebrationRevokedNotifier.new,
    );
