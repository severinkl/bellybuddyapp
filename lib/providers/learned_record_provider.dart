import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/tolerance_test.dart';
import '../services/learned/learned_record.dart';
import 'avoided_foods_provider.dart';
import 'pattern_stats_provider.dart';
import 'profile_provider.dart';
import 'recipe_collection_provider.dart';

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
  final rules = ref.watch(intoleranceRulesProvider).value;
  final intolerances =
      ref.watch(profileProvider).value?.intolerances ?? const <String>[];
  return buildLearnedRecord(
    tested: tested,
    avoided: ref.watch(avoidedFoodsProvider).value ?? const [],
    intoleranceGroups: {
      if (rules != null)
        for (final name in intolerances) ...?rules[name]?.fodmaps,
    },
  );
});
