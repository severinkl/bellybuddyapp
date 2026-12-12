import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/constants.dart';
import '../models/gut_feeling_entry.dart';
import '../models/meal_entry.dart';
import '../router/route_names.dart';
import '../services/daily_review/daily_review_rules.dart';
import '../services/insights/test_copy.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import 'alternative_choices_provider.dart';
import 'auth_provider.dart';
import 'buddy_onboarding_gate_provider.dart';
import 'current_test_provider.dart';
import 'diary_provider.dart';
import 'entries_provider.dart';
import 'ingredient_suggestion_provider.dart';
import 'learned_record_provider.dart';
import 'minute_provider.dart';
import 'plus_provider.dart';
import 'profile_provider.dart';

const _log = AppLogger('DailyReview');

// Seams (spec §4.8): the subscription track gates the alternative with Plus;
// Insights v2 fills the extras.

/// Whether the review's alternative is locked (the card hides its names):
/// while Plus is locked.
final dailyReviewAlternativeLockedProvider = Provider<bool>(
  (ref) => ref.watch(plusLockedProvider),
);

/// Where „Mehr erfahren" on a locked alternative leads; null: no button.
final dailyReviewUpsellRouteProvider = Provider<String?>(
  (ref) => ref.watch(plusLockedProvider) ? RoutePaths.plus : null,
);

/// Lines of other tracks on the card (Insights v2): one while a
/// Verträglichkeits-Test runs ([currentTestProvider], as of today; also one
/// started before the Muster locked; [TestCopy.dailyReviewLine], to the
/// test page); none otherwise, also while it is unknown.
final dailyReviewExtrasProvider = Provider<List<DailyReviewLine>>((ref) {
  final test = ref.watch(currentTestProvider);
  if (test == null || !test.isActive) return const [];
  if (test.dayIndex < 1 || test.dayIndex > test.totalDays) return const [];
  final line = TestCopy.dailyReviewLine(test);
  return line == null
      ? const []
      : [DailyReviewLine(line, route: RoutePaths.toleranceTest)];
});

String _closedKey(String userId) =>
    '${AppConstants.keyDailyReviewClosedPrefix}$userId';

String _saidKey(String userId) =>
    '${AppConstants.keyDailyReviewSaidPrefix}$userId';

String _notTodayKey(String userId) =>
    '${AppConstants.keyDailyReviewNotTodayPrefix}$userId';

/// The pairs „Heute nicht" put aside, with the day they were put aside on.
typedef NotTodayPairs = ({String date, Set<(String, String)> pairs});

/// „Heute nicht" on the review: (ingredientId, replacementId) pairs not
/// proposed again on the calendar day they were put aside on, kept per user
/// and device under `daily_review_not_today_<userId>`
/// (`{date: yyyy-MM-dd, pairs: ["ingredientId|replacementId"]}`). Unreadable
/// or malformed preferences: empty (logged); failed writes live in memory.
class DailyReviewNotTodayNotifier extends AsyncNotifier<NotTodayPairs> {
  Future<void> _writes = Future.value();

  @override
  Future<NotTodayPairs> build() async {
    const empty = (date: '', pairs: <(String, String)>{});
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) return empty;
    await _writes;
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_notTodayKey(userId));
      if (stored == null) return empty;
      final json = jsonDecode(stored) as Map<String, dynamic>;
      final pairs = <(String, String)>{};
      for (final p in json['pairs'] as List<dynamic>) {
        final parts = (p as String).split('|');
        if (parts.length == 2) pairs.add((parts[0], parts[1]));
      }
      return (date: json['date'] as String, pairs: pairs);
    } catch (e, st) {
      _log.error('Reading the „Heute nicht" pairs failed', e, st);
      return empty;
    }
  }

  /// Puts [pair] aside for today (the app's local day): at once, then stored.
  /// Pairs of an earlier day are dropped.
  Future<void> add((String, String) pair) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final today = formatIsoDate(ref.read(minuteProvider));
    final current = state.value;
    final next = (
      date: today,
      pairs: {
        if (current != null && current.date == today) ...current.pairs,
        pair,
      },
    );
    state = AsyncData(next);
    final key = _notTodayKey(userId);
    await (_writes = _writes.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          key,
          jsonEncode({
            'date': next.date,
            'pairs': [for (final p in next.pairs) '${p.$1}|${p.$2}'],
          }),
        );
      } catch (e, st) {
        _log.error('Storing the „Heute nicht" pairs failed', e, st);
      }
    }));
  }
}

final dailyReviewNotTodayProvider =
    AsyncNotifierProvider<DailyReviewNotTodayNotifier, NotTodayPairs>(
      DailyReviewNotTodayNotifier.new,
    );

/// The pairs put aside for today; a stored day that is not today (wall
/// clock, [minuteProvider]) counts as none.
final notTodayAlternativesProvider = Provider<Set<(String, String)>>((ref) {
  final stored = ref.watch(dailyReviewNotTodayProvider).value;
  if (stored == null) return const {};
  final today = formatIsoDate(ref.watch(minuteProvider));
  return stored.date == today ? stored.pairs : const {};
});

/// The day (local midnight) whose review the signed-in user closed last,
/// kept per user and device under `daily_review_closed_<userId>`
/// (yyyy-MM-dd); null while signed out or none was closed.
///
/// Preferences that can't be read or written are logged; the day then
/// lives in memory only.
class DailyReviewClosedNotifier extends AsyncNotifier<DateTime?> {
  /// The writes of this notifier instance, one after another, so an older
  /// one never lands after a newer one. Orders writes within one instance
  /// only; `build` waits for this instance's chain before it reads.
  Future<void> _writes = Future.value();

  @override
  Future<DateTime?> build() async {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) return null;
    await _writes;
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_closedKey(userId));
      return stored == null ? null : DateTime.tryParse(stored);
    } catch (e, st) {
      _log.error('Reading the closed review day failed', e, st);
      return null;
    }
  }

  /// Closes the review of [day]: at once, then stored. Does nothing while
  /// signed out.
  Future<void> close(DateTime day) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final closed = startOfDay(day);
    state = AsyncData(closed);
    final key = _closedKey(userId);
    await (_writes = _writes.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(key, formatIsoDate(closed));
      } catch (e, st) {
        _log.error('Storing the closed review day failed', e, st);
      }
    }));
  }
}

final dailyReviewClosedProvider =
    AsyncNotifierProvider<DailyReviewClosedNotifier, DateTime?>(
      DailyReviewClosedNotifier.new,
    );

/// The review open now ([minuteProvider]), by the profile's review time
/// and the closed day (spec §4.1), or null — also while the profile or the
/// closed day is still loading.
final openReviewDayProvider = Provider<ReviewDay?>((ref) {
  final time = ref.watch(
    profileProvider.select((p) => p.value?.dailyReviewTime),
  );
  if (time == null) return null;
  final closed = ref.watch(dailyReviewClosedProvider);
  if (closed.isLoading) return null;
  return openReviewDay(
    now: ref.watch(minuteProvider),
    reviewMinutes: reviewMinutesOf(time),
    closedDay: closed.value,
  );
});

/// Neither a value nor an error yet.
bool _firstLoad(AsyncValue<Object?> v) => !v.hasValue && !v.hasError;

/// The open review built from that day's entries: [entriesProvider] while
/// it holds that day (today: only then); otherwise, for yesterday,
/// `diaryEntriesProvider(day)`. With the suggestion groups (none if
/// failed), the user's choices and the seams; no pick while the groups are
/// on their first load or the choices are not loaded (loading or failed:
/// a rejected pair must not show) ([DailyReview.alternativePending]).
/// Null while not
/// open, signed out, during the Buddy onboarding, while the day's entries
/// are not there, or without a meal that day.
final dailyReviewProvider = Provider<DailyReview?>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return null;
  if (ref.watch(buddyOnboardingRequiredProvider)) return null;
  final day = ref.watch(openReviewDayProvider);
  if (day == null) return null;

  final List<MealEntry> meals;
  final List<GutFeelingEntry> gutFeelings;
  final entries = ref.watch(entriesProvider);
  final entriesDay = entries.day;
  if (entriesDay != null && isSameDay(entriesDay, day.day)) {
    meals = entries.meals;
    gutFeelings = entries.gutFeelings;
  } else if (day.yesterday) {
    final diary = ref.watch(diaryEntriesProvider(day.day)).value;
    if (diary == null) return null;
    meals = [
      for (final e in diary)
        if (e.data case MealDiaryData(:final meal)) meal,
    ];
    gutFeelings = [
      for (final e in diary)
        if (e.data case GutFeelingDiaryData(:final gutFeeling)) gutFeeling,
    ];
  } else {
    return null;
  }
  return _watchReview(ref, day, meals, gutFeelings);
});

/// Whether the review of [day] (today) would have something to do
/// ([DailyReview.actionable]), built from [entriesProvider] as
/// [dailyReviewProvider] builds it, open or not yet: the evening push is
/// planned ahead. False while the entries hold another day, without a meal,
/// signed out, during the Buddy onboarding, or while the alternative still
/// loads (Home hides such a review, so nothing points to it).
final reviewActionableOnProvider = Provider.family<bool, DateTime>((ref, day) {
  if (ref.watch(currentUserIdProvider) == null) return false;
  if (ref.watch(buddyOnboardingRequiredProvider)) return false;
  final entries = ref.watch(entriesProvider);
  final entriesDay = entries.day;
  if (entriesDay == null || !isSameDay(entriesDay, day)) return false;
  return _watchReview(
        ref,
        ReviewDay(startOfDay(day), yesterday: false),
        entries.meals,
        entries.gutFeelings,
      )?.actionable ??
      false;
});

/// The review of [day] from its entries, with the suggestion groups, the
/// choices and the seams ([dailyReviewProvider]).
DailyReview? _watchReview(
  Ref ref,
  ReviewDay day,
  List<MealEntry> meals,
  List<GutFeelingEntry> gutFeelings,
) {
  final suggestions = ref.watch(ingredientSuggestionProvider);
  // A failed load counts as loading: without the choices a rejected pair
  // could be shown. Home's review slot retries it on the next visit.
  final choicesPending = ref.watch(
    alternativeChoicesProvider.select((v) => !v.hasValue),
  );
  final notTodayPending = ref.watch(
    dailyReviewNotTodayProvider.select((v) => !v.hasValue),
  );
  return buildDailyReview(
    day: day,
    meals: meals,
    gutFeelings: gutFeelings,
    groups: suggestions.value ?? const [],
    chosen: ref.watch(chosenAlternativesProvider),
    alternativeLocked: ref.watch(dailyReviewAlternativeLockedProvider),
    // What was learned decides which pair may be proposed: wait for it.
    alternativePending:
        _firstLoad(suggestions) ||
        choicesPending ||
        notTodayPending ||
        ref.watch(learnedSourcesPendingProvider),
    extras: ref.watch(dailyReviewExtrasProvider),
    learned: ref.watch(learnedFoodsProvider),
    notToday: ref.watch(notTodayAlternativesProvider),
  );
}

/// Whether the Buddy's review line was said for the review of [day]
/// (`daily_review_said_<userId>`). Unreadable preferences: false (logged).
Future<bool> dailyReviewSaidOn(String userId, DateTime day) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_saidKey(userId)) == formatIsoDate(day);
  } catch (e, st) {
    _log.error('Reading the review line flag failed', e, st);
    return false;
  }
}

/// Records that the Buddy's review line was said for the review of [day].
/// A failed write is logged.
Future<void> recordDailyReviewSaid(String userId, DateTime day) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_saidKey(userId), formatIsoDate(day));
  } catch (e, st) {
    _log.error('Storing the review line flag failed', e, st);
  }
}
