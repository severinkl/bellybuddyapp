import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/constants.dart';
import '../models/meal_entry.dart';
import '../repositories/entry_repository.dart';
import '../services/insights/test_day.dart';
import '../services/learned/learned_foods.dart';
import '../utils/date_format_utils.dart';
import '../utils/retry_helper.dart';
import '../utils/settled_value.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';
import 'entries_provider.dart';
import 'learned_record_provider.dart';
import 'minute_provider.dart';
import 'pattern_stats_provider.dart';
import 'patterns_access_provider.dart';
import 'today_provider.dart';

/// The most recent meals a group test's chips look through (30 days of
/// meals for nearly everyone).
const _recentMealsLimit = 300;

/// The signed-in user's latest meals (for a group test's chips): fetched
/// again after a meal write ([mealsRevisionProvider]) and on a new day;
/// empty while signed out.
final testDayMealsProvider = FutureProvider.autoDispose<List<MealEntry>>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  ref
    ..watch(mealsRevisionProvider)
    ..watch(todayProvider);
  if (userId == null) return const [];
  return ref
      .read(entryRepositoryProvider)
      .fetchRecentMeals(userId: userId, limit: _recentMealsLimit);
}, retry: noRetry);

/// Today in the running tolerance test ([testDayFor]) for Home's test card
/// and the running test screen; null without one, while the Muster or the stats
/// are locked, and while the stats load after a user change.
///
/// A group's foods come from the user's latest meals
/// ([testDayMealsProvider]; the catalogue examples while they load or
/// failed), their high groups from the stats' rows and the catalogue
/// ([catalogGroupsProvider]). Whether there is a Bauchgefühl today comes
/// from Home's entries (unknown reads „yes": no nudge). Rebuilt at
/// [AppConstants.testEveningNudgeHour] for the evening nudge.
final testDayProvider = Provider.autoDispose<TestDay?>((ref) {
  if (ref.watch(patternsLockedProvider)) return null;
  final stats = ref.watch(patternStatsProvider);
  if (stats.isLocked) return null;
  final value = stats.currentValue;
  final test = value?.test;
  if (test == null) return null;
  final today = ref.watch(todayProvider);
  final now = ref.read(buddyClockProvider)();

  var meals = const <MealEntry>[];
  var groups = const <String, Set<String>>{};
  if (test.subject.kind == 'group') {
    meals = ref.watch(testDayMealsProvider).value ?? const [];
    final names = catalogNamesKey([for (final m in meals) ...m.ingredients]);
    final catalog = ref.watch(catalogGroupsProvider(names)).value;
    groups = learnedGroupsByKey(value, catalog ?? const {});
  }

  final gutFeelingToday = ref.watch(
    entriesProvider.select((e) {
      final day = e.day;
      if (day == null || e.isLoading || !isSameDay(day, today)) return true;
      return e.gutFeelings.any((g) => isSameDay(g.trackedAt, today));
    }),
  );

  // The nudge starts in the evening: rebuilt then.
  ref.watch(
    minuteProvider.select((m) => m.hour >= AppConstants.testEveningNudgeHour),
  );

  return testDayFor(
    test,
    last30Days: meals,
    now: now,
    gutFeelingToday: gutFeelingToday,
    groupsByKey: groups,
  );
});
