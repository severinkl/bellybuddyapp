import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/insights.dart';
import '../models/tolerance_test.dart';
import '../services/learned/learned_foods.dart';
import '../services/ingredient_service.dart';
import '../services/learned/learned_record.dart';
import '../utils/ingredient_key.dart';
import '../utils/retry_helper.dart';
import '../utils/settled_value.dart';
import 'app_foreground_provider.dart';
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
/// [learnedFoodNamesProvider]) by [ingredientKey], with whose they are;
/// empty without names or a user. Read from the catalogue itself, so it
/// holds also while the pattern stats are locked or have no row for a name.
/// A failed read is tried again on the next return to the foreground (and
/// with the next names).
final catalogGroupsProvider = FutureProvider.autoDispose
    .family<CatalogGroups, String>((ref, names) async {
      final userId = ref.watch(currentUserIdProvider);
      if (names.isEmpty || userId == null) {
        return (userId: userId, groups: const <String, Set<String>>{});
      }
      var failed = false;
      ref.listen(appForegroundProvider, (_, _) {
        if (failed) ref.invalidateSelf();
      });
      try {
        final flags = await ref
            .read(ingredientServiceProvider)
            .fetchFodmapFlags(names.split('\n'), userId: userId);
        return (
          userId: userId,
          groups: {
            for (final MapEntry(:key, :value) in flags.entries)
              ingredientKey(key): highGroupsOf(value),
          },
        );
      } catch (_) {
        failed = true;
        rethrow;
      }
    }, retry: noRetry);

/// High FODMAP groups by [ingredientKey], read for [userId].
typedef CatalogGroups = ({String? userId, Map<String, Set<String>> groups});

/// The last groups a [keptCatalogGroups] reader got.
class _CatalogGroupsMemo {
  CatalogGroups? last;
}

final _catalogGroupsMemoProvider = Provider.family<_CatalogGroupsMemo, String>(
  (_, _) => _CatalogGroupsMemo(),
);

/// [catalogGroupsProvider] of [names] for a reader ([tag]): while a new set
/// of names loads (or failed) the groups the reader last got stay, so they
/// never vanish on a names change; not after the same names reload for
/// another user (the entry says whose it is). The catalogue's flags are
/// shared data, keyed by the names asked for, so a kept entry only fills
/// names the reader asks for again.
Map<String, Set<String>> keptCatalogGroups(
  Ref ref,
  String names, {
  required String tag,
}) {
  final memo = ref.read(_catalogGroupsMemoProvider(tag));
  final now = ref.watch(catalogGroupsProvider(names));
  if (now case AsyncData(:final value, isLoading: false)) {
    memo.last = value;
    return value.groups;
  }
  // Only while the same user's names load: a loading family entry of a
  // user change carries no value of the new user yet.
  final previous = memo.last;
  final loadingFor = now.value?.userId;
  if (previous == null) return const {};
  if (loadingFor != null && loadingFor != previous.userId) return const {};
  if (now.isReloading) return const {};
  return previous.groups;
}

/// [learnedRecordProvider] read for food names ([LearnedFoods.of]): high
/// groups from the catalogue ([keptCatalogGroups]: the last ones while new
/// names load or failed) and the pattern stats ([shownPatternStatsProvider]; none
/// while locked, loading or failed), the running test from the stats, the quiet days counted to
/// [todayProvider]. Equal content notifies nobody.
final learnedFoodsProvider = Provider<LearnedFoods>((ref) {
  final names = ref.watch(learnedFoodNamesProvider);
  return LearnedFoods.of(
    ref.watch(learnedRecordProvider),
    stats: ref.watch(shownPatternStatsProvider)?.currentValue,
    today: ref.watch(todayProvider),
    catalogGroups: keptCatalogGroups(ref, names, tag: 'learned'),
  );
});

/// Whether a source of [learnedFoodsProvider] is still loading: the pattern
/// stats (open Muster, no value yet), the avoid list (while open) or the
/// catalogue's groups of [learnedFoodNamesProvider]. A consumer that must
/// not act on half of it (the review card's proposal: it could propose an
/// avoided, quiet or tested food) waits meanwhile; a failed source counts
/// as known (it contributes nothing).
final learnedSourcesPendingProvider = Provider<bool>((ref) {
  final stats = ref.watch(shownPatternStatsProvider);
  if (stats != null && stats.isLoading && stats.currentValue == null) {
    return true;
  }
  if (ref.watch(avoidListAvailableProvider) &&
      ref.watch(avoidedFoodsProvider.select((v) => v.isLoading))) {
    return true;
  }
  final names = ref.watch(learnedFoodNamesProvider);
  return names.isNotEmpty &&
      ref.watch(catalogGroupsProvider(names).select((v) => v.isLoading));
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
