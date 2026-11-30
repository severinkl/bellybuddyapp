import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/constants.dart';
import '../models/insights.dart';
import '../models/pattern_stats.dart';
import '../services/journey_days_service.dart';
import '../utils/date_format_utils.dart';
import '../utils/settled_value.dart';
import 'app_foreground_provider.dart';
import 'auth_provider.dart';
import 'entries_provider.dart';
import 'insights_provider.dart';
import 'learned_record_provider.dart';
import 'pattern_stats_provider.dart';
import 'plus_provider.dart';
import 'today_provider.dart';

/// Core's journey day for a user ([JourneyDaysService]).
typedef ServerJourneyDays = ({String userId, int days});

/// The signed-in user's journey day as core counts it, with whose it is;
/// null while signed out or unknown (not deployed, offline, failed).
/// Fetched again on a new day ([todayProvider]) and on the day's first
/// entry write (it may add a day). While Plus is locked and the value is
/// unknown or below [AppConstants.patternsFreeDays] it decides the lock and
/// the insights' active days cover only 30 days, so it is tried again on
/// every return to the foreground and after every entry write; known at 14
/// or more, or not Plus-locked, nothing more within the day (no refetch on
/// each write nor on rebuilds of its readers).
final serverJourneyDaysProvider = FutureProvider<ServerJourneyDays?>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  final today = ref.watch(todayProvider);
  if (userId == null) return null;
  final writes = ref.read(_journeyWriteDayProvider);
  int? days;
  var fetched = false;
  bool retry() =>
      fetched &&
      ref.read(plusLockedProvider) &&
      (days == null || days < AppConstants.patternsFreeDays);
  ref
    ..listen(entriesRevisionProvider, (_, _) {
      final first = writes.day == null || !isSameDay(writes.day!, today);
      writes.day = today;
      if (first || retry()) ref.invalidateSelf();
    })
    ..listen(appForegroundProvider, (_, _) {
      if (retry()) ref.invalidateSelf();
    });
  days = await ref.read(journeyDaysServiceProvider).fetch();
  fetched = true;
  final value = days;
  return value == null ? null : (userId: userId, days: value);
});

/// The day of the last entry write [serverJourneyDaysProvider] heard of
/// (kept across its rebuilds), so only the day's first write refetches.
class _JourneyWriteDay {
  DateTime? day;
}

final _journeyWriteDayProvider = Provider<_JourneyWriteDay>(
  (_) => _JourneyWriteDay(),
);

/// The signed-in user's journey day: the larger of core's count
/// ([serverJourneyDaysProvider], all time) and the insights' active days
/// ([InsightProgress.activeDays], last 30 days; higher only while today's
/// entry is not synced yet). Either unknown: the other; both: null. Never
/// a previous user's value.
final journeyDaysProvider = Provider<int?>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final local = ref.watch(insightsProvider).currentValue?.progress.activeDays;
  final server = ref.watch(serverJourneyDaysProvider).value;
  final remote = server != null && server.userId == userId ? server.days : null;
  if (remote == null) return local;
  if (local == null) return remote;
  return math.max(remote, local);
});

/// Whether the Muster and everything made from them (the Muster page,
/// Home's insight card, „Für dich"'s Muster reasons, the 90-day comparison,
/// the Verträglichkeits-Tests) are locked: Belly Buddy Plus is locked
/// ([plusLockedProvider]) and the user reached journey day
/// [AppConstants.patternsFreeDays]. Until then the Muster are free; an
/// unknown journey day counts as free (the server still gates its data).
final patternsLockedProvider = Provider<bool>((ref) {
  if (!ref.watch(plusLockedProvider)) return false;
  final days = ref.watch(journeyDaysProvider);
  return days != null && days >= AppConstants.patternsFreeDays;
});

/// The pattern stats as the Muster may be used for this user: null while
/// the Muster are locked ([patternsLockedProvider]) or the server locked
/// them ([PatternStatsStateX.isLocked]), else [patternStatsProvider]'s
/// state, read as each consumer needs it (settled, current, any value).
final shownPatternStatsProvider = Provider<AsyncValue<PatternStats?>?>((ref) {
  if (ref.watch(patternsLockedProvider)) return null;
  final stats = ref.watch(patternStatsProvider);
  return stats.isLocked ? null : stats;
});

/// The settled insights as the Muster may be used for this user: while
/// [patternsLockedProvider] holds and they are unlocked, only Home's taste
/// ([learnedInsightPickProvider], [Insights.tasteOnly]); null until settled.
final shownInsightsProvider = Provider<Insights?>((ref) {
  final insights = ref.watch(insightsProvider).settledValue;
  if (insights == null || !insights.unlocked) return insights;
  if (!ref.watch(patternsLockedProvider)) return insights;
  final taste = ref.watch(learnedInsightPickProvider);
  return insights.tasteOnly(taste ?? const NothingYetPick());
});

/// How many „Fällt mir auf" items Belly Buddy Plus hides beside the taste
/// („+ 2 weitere mit Belly Buddy Plus"); null unless the Muster are locked
/// and the insights unlocked (settled or not: Home's card shows them).
final patternsMoreProvider = Provider<int?>((ref) {
  if (!ref.watch(patternsLockedProvider)) return null;
  final insights = switch (ref.watch(insightsProvider)) {
    AsyncData(:final value) => value,
    _ => null,
  };
  if (insights == null || !insights.unlocked) return null;
  final taste = ref.watch(learnedInsightPickProvider);
  return moreFindings(insights, taste);
});

/// The „Fällt mir auf" items of [insights] beside [taste].
int moreFindings(Insights insights, InsightPick? taste) {
  final shown = taste is NoticedPick ? 1 : 0;
  return math.max(0, insights.noticed.length - shown);
}

/// The day the Muster lock first showed to the signed-in user on this
/// device (locked per [patternsLockedProvider] with unlocked insights); the
/// first time it holds, today is stored (`patterns_locked_since_<userId>`).
/// Null while signed out or before the lock ever showed.
final patternsLockedSinceProvider = FutureProvider<DateTime?>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final shown =
      ref.watch(patternsLockedProvider) &&
      (ref.watch(insightsProvider).settledValue?.unlocked ?? false);
  final today = ref.watch(todayProvider);
  final prefs = await SharedPreferences.getInstance();
  final key = '${AppConstants.keyPatternsLockedSincePrefix}$userId';
  final stored = DateTime.tryParse(prefs.getString(key) ?? '');
  if (stored != null) return stored;
  if (!shown) return null;
  await prefs.setString(key, formatIsoDate(today));
  return today;
});

/// Whether the lock showed first within the last week: the Muster page then
/// says honestly that the Muster were free until now.
bool lockIsNew(DateTime? since, DateTime today) =>
    since == null || daysBetween(since, today) < DateTime.daysPerWeek;

/// Whether the user had free Muster before the lock: they unlocked
/// ([unlockedAt], `profiles.patterns_unlocked_at`, a real instant) on a
/// local day before [lockDay] (the day the lock first showed). One who
/// reached the unlock only once locked never saw them free, so „Bis hier
/// waren alle Muster frei" would not be true for them.
bool hadFreeMuster(DateTime? unlockedAt, DateTime lockDay) =>
    unlockedAt != null &&
    startOfDay(unlockedAt.toLocal()).isBefore(startOfDay(lockDay));
