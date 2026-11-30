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
import 'current_test_provider.dart';
import 'entries_provider.dart';
import 'learned_record_provider.dart';
import 'minute_provider.dart';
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

/// Today in the running tolerance test ([testDayFor], of
/// [currentTestProvider]: also a test started before the Muster locked)
/// for Home's test card and the running test screen; null without one and
/// while it is unknown (loading after a user change).
///
/// A group's foods come from the user's latest meals
/// ([testDayMealsProvider]; the catalogue examples while they load or
/// failed), their high groups from the stats' rows and the catalogue
/// ([catalogGroupsProvider]). Whether there is a Bauchgefühl today comes
/// from Home's entries (unknown, also after a failed load, reads „yes":
/// no nudge). Rebuilt at
/// [AppConstants.testEveningNudgeHour] for the evening nudge.
final testDayProvider = Provider.autoDispose<TestDay?>((ref) {
  final test = ref.watch(currentTestProvider);
  if (test == null) return null;
  final value = ref.watch(shownPatternStatsProvider)?.currentValue;
  final today = ref.watch(todayProvider);
  final now = ref.read(buddyClockProvider)();

  var meals = const <MealEntry>[];
  var groups = const <String, Set<String>>{};
  if (test.subject.kind == 'group') {
    meals = ref.watch(testDayMealsProvider).value ?? const [];
    final names = catalogNamesKey([for (final m in meals) ...m.ingredients]);
    final catalog = keptCatalogGroups(ref, names, tag: 'test_day');
    groups = learnedGroupsByKey(value, catalog);
  }

  final gutFeelingToday = ref.watch(
    entriesProvider.select((e) {
      final day = e.day;
      // Unknown (loading, failed, another day): no nudge.
      if (day == null ||
          e.isLoading ||
          e.error != null ||
          !isSameDay(day, today)) {
        return true;
      }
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
