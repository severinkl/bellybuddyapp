import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/insights.dart';
import '../models/tolerance_test.dart';
import '../services/learned/learned_foods.dart';
import '../services/ingredient_service.dart';
import '../services/learned/learned_record.dart';
import '../utils/ingredient_key.dart';
import '../utils/retry_helper.dart';
import '../utils/settled_value.dart';
import 'auth_provider.dart';
import 'avoided_foods_provider.dart';
import 'ingredient_suggestion_provider.dart';
import 'insights_provider.dart';
import 'patterns_access_provider.dart';
import 'recipe_collection_provider.dart';
import 'today_provider.dart';

/// What the user learned: finished tests ([shownPatternStatsProvider]'s
/// current value: empty while the Muster or the stats are locked, loading,
/// failed, or reloading for another user — never a previous user's), the avoid list ([avoidedFoodsProvider];
/// empty while unavailable) and the profile's intolerances (mapped to FODMAP groups by the loaded intolerance rules; none
/// while those are unknown). Never loading
/// or failing itself: a missing source just contributes nothing.
final learnedRecordProvider = Provider<LearnedRecord>((ref) {
  return buildLearnedRecord(
    tested:
        ref.watch(shownPatternStatsProvider)?.currentValue?.tested ??
        const <TestedItem>[],
    avoided: ref.watch(avoidedFoodsProvider).value ?? const [],
    // Equal intolerances notify nobody: a profile write that keeps them
    // builds no new record (and re-ranks no recipes).
    intoleranceGroups: ref.watch(userIntolerancesProvider).fodmapGroups,
  );
});

/// The names whose catalogue groups the name-based consumers need: the
/// „Fällt mir auf" items (Home's pick among them) and the alternatives'
/// ingredients (the review's candidates among them); trimmed, sorted, one
/// per line, so equal names notify nobody.
final learnedFoodNamesProvider = Provider<String>((ref) {
  final noticed = ref.watch(insightsProvider).settledValue?.noticed;
  final groups = ref.watch(ingredientSuggestionProvider).value;
  return catalogNamesKey([
    for (final n in noticed ?? const <Noticed>[]) n.name,
    for (final g in groups ?? const []) g.ingredientName,
  ]);
});

/// The family key of [catalogGroupsProvider] for [names]: trimmed, unique,
/// sorted, one per line (empty ones dropped), so equal names notify nobody.
String catalogNamesKey(Iterable<String> names) {
  final unique = {for (final n in names) n.trim()}..remove('');
  return (unique.toList()..sort()).join('\n');
}

/// The catalogue's high FODMAP groups of [names] (one per line,
/// [learnedFoodNamesProvider]) by [ingredientKey]; empty without names or a
/// user. Read from the catalogue itself, so it holds also while the pattern
/// stats are locked or have no row for a name.
final catalogGroupsProvider = FutureProvider.autoDispose
    .family<Map<String, Set<String>>, String>((ref, names) async {
      final userId = ref.watch(currentUserIdProvider);
      if (names.isEmpty || userId == null) return const {};
      final flags = await ref
          .read(ingredientServiceProvider)
          .fetchFodmapFlags(names.split('\n'), userId: userId);
      return {
        for (final MapEntry(:key, :value) in flags.entries)
          ingredientKey(key): highGroupsOf(value),
      };
    }, retry: noRetry);

/// [learnedRecordProvider] read for food names ([LearnedFoods.of]): high
/// groups from the catalogue ([catalogGroupsProvider]; none while it loads
/// or failed) and the pattern stats ([shownPatternStatsProvider]; none
/// while locked, loading or failed), the running test from the stats, the quiet days counted to
/// [todayProvider]. Equal content notifies nobody.
final learnedFoodsProvider = Provider<LearnedFoods>((ref) {
  final names = ref.watch(learnedFoodNamesProvider);
  return LearnedFoods.of(
    ref.watch(learnedRecordProvider),
    stats: ref.watch(shownPatternStatsProvider)?.currentValue,
    today: ref.watch(todayProvider),
    catalogGroups: ref.watch(catalogGroupsProvider(names)).value ?? const {},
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
