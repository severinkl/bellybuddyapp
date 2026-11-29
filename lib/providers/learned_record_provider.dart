import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/insights.dart';
import '../models/tolerance_test.dart';
import '../services/learned/learned_foods.dart';
import '../services/learned/learned_record.dart';
import 'avoided_foods_provider.dart';
import 'insights_provider.dart';
import 'pattern_stats_provider.dart';
import 'recipe_collection_provider.dart';
import 'today_provider.dart';

/// What the user learned: finished tests ([patternStatsProvider]; empty
/// while locked, loading or failed), the avoid list ([avoidedFoodsProvider];
/// empty while unavailable) and the profile's intolerances (mapped to FODMAP groups by the loaded intolerance rules; none
/// while those are unknown). Never loading
/// or failing itself: a missing source just contributes nothing.
final learnedRecordProvider = Provider<LearnedRecord>((ref) {
  final stats = ref.watch(patternStatsProvider);
  final tested = stats.isLocked
      ? const <TestedItem>[]
      : (stats.value?.tested ?? const <TestedItem>[]);
  return buildLearnedRecord(
    tested: tested,
    avoided: ref.watch(avoidedFoodsProvider).value ?? const [],
    // Equal intolerances notify nobody: a profile write that keeps them
    // builds no new record (and re-ranks no recipes).
    intoleranceGroups: ref.watch(userIntolerancesProvider).fodmapGroups,
  );
});

/// [learnedRecordProvider] read for food names ([LearnedFoods.of]): high
/// groups and the running test from the pattern stats (none while locked,
/// loading or failed), the quiet days counted to [todayProvider].
final learnedFoodsProvider = Provider<LearnedFoods>((ref) {
  final stats = ref.watch(patternStatsProvider);
  return LearnedFoods.of(
    ref.watch(learnedRecordProvider),
    stats: stats.isLocked ? null : stats.value,
    today: ref.watch(todayProvider),
  );
});

/// Home's insight pick with what was learned ([learnedPick]); null unless
/// the insights are [AsyncData] (the card shows nothing else).
final learnedInsightPickProvider = Provider<InsightPick?>((ref) {
  final insights = switch (ref.watch(insightsProvider)) {
    AsyncData(:final value) => value,
    _ => null,
  };
  if (insights == null) return null;
  return learnedPick(insights, ref.watch(learnedFoodsProvider));
});
