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
/// Each day celebrates once per user and device: a day is flagged when its
/// celebration is taken (in memory at once, in SharedPreferences
/// fire-and-forget), and a flagged day is never offered again, also after
/// a restart. An entry undone before the celebration showed [withdraw]s it
/// unflagged, so the day's next first entry celebrates.
///
/// Per signed-in user: another user starts empty. Signed out, every method
/// is a no-op (false / null).
class StreakCelebrationNotifier extends Notifier<StreakCelebration?> {
  /// Days taken or marked celebrated this session (local midnight).
  final _celebrated = <DateTime>{};

  /// The goal was asked this session (also when its flag failed to save).
  bool _goalAsked = false;

  String? _userId;

  @override
  StreakCelebration? build() {
    _userId = ref.watch(currentUserIdProvider);
    _celebrated.clear();
    _goalAsked = false;
    return null;
  }

  /// Makes [c] pending, unless one is pending already or its day was
  /// celebrated (this session or flagged earlier).
  Future<void> offer(StreakCelebration c) async {
    final userId = _userId;
    if (userId == null || state != null || celebratedOn(c.today)) return;
    final prefs = await _prefs();
    if (!ref.isCurrentUser(userId)) return;
    if (prefs?.getBool(_celebratedKey(userId, c.today)) ?? false) {
      _celebrated.add(startOfDay(c.today));
      return;
    }
    if (state != null || celebratedOn(c.today)) return;
    state = c;
  }

  /// Returns the pending celebration and clears it; its day counts as
  /// celebrated from now on.
  StreakCelebration? take() {
    final c = state;
    if (c == null || _userId == null) return null;
    state = null;
    unawaited(markCelebrated(c.today));
    return c;
  }

  /// Drops the pending celebration (its entry was undone) without flagging
  /// its day.
  void withdraw() {
    if (state != null) state = null;
  }

  /// Whether [day]'s celebration was taken or marked this session.
  bool celebratedOn(DateTime day) =>
      _userId != null && _celebrated.contains(startOfDay(day));

  /// Flags [day] as celebrated: in memory at once, then in
  /// SharedPreferences (a failure is logged).
  Future<void> markCelebrated(DateTime day) async {
    final userId = _userId;
    if (userId == null) return;
    _celebrated.add(startOfDay(day));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_celebratedKey(userId, day), true);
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

  static String _celebratedKey(String userId, DateTime day) =>
      '${AppConstants.keyStreakCelebratedPrefix}${userId}_${formatIsoDate(day)}';

  static String _goalAskedKey(String userId) =>
      '${AppConstants.keyStreakGoalAskedPrefix}$userId';
}

final streakCelebrationProvider =
    NotifierProvider<StreakCelebrationNotifier, StreakCelebration?>(
      StreakCelebrationNotifier.new,
    );
