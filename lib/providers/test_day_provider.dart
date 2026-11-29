import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/meal_entry.dart';
import '../repositories/entry_repository.dart';
import '../services/insights/test_day.dart';
import '../utils/date_format_utils.dart';
import '../utils/ingredient_key.dart';
import '../utils/retry_helper.dart';
import '../utils/settled_value.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';
import 'entries_provider.dart';
import 'learned_record_provider.dart';
import 'pattern_stats_provider.dart';
import 'patterns_access_provider.dart';
import 'today_provider.dart';

/// The most recent meals a group test's chips look through (30 days of
/// meals for nearly everyone).
const _recentMealsLimit = 300;

/// The signed-in user's latest meals (for a group test's chips): fetched
/// again after an entry write and on a new day; empty while signed out.
final testDayMealsProvider = FutureProvider.autoDispose<List<MealEntry>>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  ref
    ..watch(entriesRevisionProvider)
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
/// from Home's entries (unknown reads „yes": no nudge). Rebuilt at 18:00
/// for the evening nudge.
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
    final names = <String>{
      for (final m in meals)
        for (final i in m.ingredients) i.trim(),
    }..remove('');
    final catalog = ref
        .watch(catalogGroupsProvider((names.toList()..sort()).join('\n')))
        .value;
    groups = {
      for (final i in [...value!.ingredients, ...value.calm])
        ingredientKey(i.name): i.groups.toSet(),
      ...?catalog,
    };
  }

  final gutFeelingToday = ref.watch(
    entriesProvider.select((e) {
      final day = e.day;
      if (day == null || e.isLoading || !isSameDay(day, today)) return true;
      return e.gutFeelings.any((g) => isSameDay(g.trackedAt, today));
    }),
  );

  // The nudge starts at 18:00: rebuilt then.
  if (now.hour < 18) {
    final evening = DateTime(now.year, now.month, now.day, 18);
    final timer = Timer(evening.difference(now), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }

  return testDayFor(
    test,
    last30Days: meals,
    now: now,
    gutFeelingToday: gutFeelingToday,
    groupsByKey: groups,
  );
});
