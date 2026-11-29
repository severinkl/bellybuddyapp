import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/insight_source.dart';
import '../models/insights.dart';
import '../models/user_profile.dart';
import '../repositories/entry_repository.dart';
import '../services/insights/insights_engine.dart';
import '../utils/logger.dart';
import '../utils/retry_helper.dart';
import '../utils/settled_value.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';
import 'entry_window_notifier.dart';
import 'profile_provider.dart';

/// The signed-in user's [Insights] over the last 30 local days as of the
/// app's clock ([buddyClockProvider]); while signed out, those of no
/// entries (progress 0/0, 30 empty days, nothing yet).
///
/// Once unlocked, the patterns stay unlocked ([Insights.everUnlocked]): the
/// loaded profile's `patterns_unlocked_at` is set. The first time they are
/// unlocked by the rule while the loaded profile has no marker, it is
/// written, once; a failure is logged and tried again on the next
/// computation. (Patterns this device's journey rewards freed before the
/// marker existed: `JourneyRewardsNotifier` writes it.) While they stay
/// unlocked only through the marker ([Insights.thin]) and the window has no
/// entry, the last entry before it (Klo entries included) is looked up;
/// none found, or the lookup failing: unknown.
///
/// Computed again after every entry write, on a new day and on [refresh]
/// (Home's load and pull-to-refresh), and when the marker arrives while
/// they are locked (or while a load that read the profile before runs). A
/// profile loaded without the marker while they are unlocked gets it
/// written, only for the signed-in user's own settled insights. See
/// [EntryWindowNotifier], also for what the state holds after a user
/// change.
class InsightsNotifier extends EntryWindowNotifier<Insights> {
  static const _log = AppLogger('Insights');

  static const _noEntries = InsightSource(
    meals: [],
    gutFeelings: [],
    activityTimes: [],
  );

  /// The profile as the latest computation read it.
  ({bool loaded, bool marked})? _used;

  @override
  AppLogger get log => _log;

  @override
  String get subject => 'insights';

  @override
  void listenForRefetch(void Function() refetch) {
    ref.listen(
      profileProvider.select(
        (p) => (
          loaded: p.value != null,
          marked: p.value?.patternsUnlockedAt != null,
        ),
      ),
      (_, next) {
        // Not the previous user's value while the next one's loads.
        final current = state.currentValue;
        if (current == null) {
          // A load runs: computed again only if it read the profile
          // before this change (otherwise it reads this one).
          final used = _used;
          if (used != null && used != next) refetch();
          return;
        }
        if (next.marked && !current.unlocked) {
          refetch();
        } else if (next.loaded && !next.marked && current.unlocked) {
          // Loaded without the marker: written, no refetch needed.
          final userId = ref.read(currentUserIdProvider);
          if (userId != null && _loadedProfile(userId) != null) {
            unawaited(_mark(userId));
          }
        }
      },
    );
  }

  @override
  Future<Insights> compute(String? userId) async {
    final now = ref.read(buddyClockProvider)();
    if (userId == null) return computeInsights(_noEntries, now);
    final repo = ref.read(entryRepositoryProvider);
    final source = await repo.fetchInsightSource(userId: userId, now: now);
    // A rebuild (another user) meanwhile drops this result.
    if (!ref.mounted) return computeInsights(source, now);
    final profile = _loadedProfile(userId);
    final marked = profile?.patternsUnlockedAt != null;
    _used = (loaded: profile != null, marked: marked);
    final insights = computeInsights(source, now, everUnlocked: marked);
    if (profile != null && !marked && insights.unlocked) {
      unawaited(_mark(userId));
    }
    if (!insights.thin || insights.lastEntryDay != null) return insights;
    final before = await _lastEntryBefore(
      repo,
      userId,
      insights.calendar.first.day,
    );
    if (before == null) return insights;
    return computeInsights(
      source,
      now,
      everUnlocked: true,
      lastEntryBefore: before,
    );
  }

  /// [userId]'s profile, once loaded; null while loading, failed, missing
  /// or another user's.
  UserProfile? _loadedProfile(String userId) {
    if (ref.read(profileProvider.notifier).loadedFor != userId) return null;
    return ref.read(profileProvider).value;
  }

  /// Writes [userId]'s `patterns_unlocked_at`; a failure is logged.
  Future<void> _mark(String userId) async {
    try {
      await ref.read(profileProvider.notifier).markPatternsUnlocked(userId);
    } catch (e, st) {
      _log.error('Recording the unlocked patterns failed', e, st);
    }
  }

  /// The latest entry (wall clock) before [day]; null without one, and when
  /// the lookup fails (logged).
  Future<DateTime?> _lastEntryBefore(
    EntryRepository repo,
    String userId,
    DateTime day,
  ) async {
    try {
      final latest = await repo.fetchLatestBefore(
        userId: userId,
        before: day,
        withToilet: true,
      );
      return latest.latest;
    } catch (e, st) {
      _log.error('Looking up the last entry failed', e, st);
      return null;
    }
  }
}

/// What the Buddy noticed in the last 30 days of entries: Home's card and
/// the Muster page. No automatic rebuild retries: a failed load stays an
/// error until the next entry write, new day or refresh.
final insightsProvider = AsyncNotifierProvider<InsightsNotifier, Insights>(
  InsightsNotifier.new,
  retry: noRetry,
);
