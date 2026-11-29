import '../../models/fodmap_flags.dart';
import '../../models/insights.dart';
import '../../models/pattern_stats.dart';
import '../../models/tolerance_test.dart';
import '../../utils/food_words.dart';
import '../../utils/ingredient_key.dart';
import '../insights/test_copy.dart';
import 'learned_record.dart';

/// The FODMAP keys [flags] sets (an ingredient's high groups, as
/// [LearnedRecord] reads them); empty for an unmapped ingredient.
Set<String> highGroupsOf(FodmapFlags? flags) => flags == null
    ? const {}
    : {
        for (final k in FodmapFlags.keys)
          if (flags.has(k)) k,
      };

/// [LearnedRecord] read for food names, as the consumers (Home pick,
/// „Fällt mir auf", the review card, Alternativen) know them: an
/// ingredient's high groups come from the pattern stats' ingredient rows
/// ([StatItem.groups], by [ingredientKey]); a name without a row has none,
/// so only its own test or avoid entry counts. Avoid entries and the
/// running test's food match by food ([FoodName.isSame], as core finds an
/// avoided food among a recipe's lines), not only by key.
class LearnedFoods {
  LearnedFoods({
    required this.record,
    required this.today,
    this.groupsByKey = const {},
    this.runningTest,
  }) : _avoidedFoods = [
         for (final a in record.avoidList)
           if (a.subject.kind == 'ingredient') FoodName(a.subject.name),
       ];

  /// Groups from [stats] (none while unknown or locked), the running test:
  /// [stats]' test while active and not done.
  factory LearnedFoods.of(
    LearnedRecord record, {
    required PatternStats? stats,
    required DateTime today,
  }) {
    final test = stats?.test;
    return LearnedFoods(
      record: record,
      today: today,
      groupsByKey: {
        for (final i in stats?.ingredients ?? const <StatItem>[])
          if (i.kind == 'ingredient') i.key: i.groups.toSet(),
      },
      runningTest: test != null && test.isActive && test.phase != TestPhase.done
          ? test.subject
          : null,
    );
  }

  /// Nothing learned: nothing quiet, avoided or under test.
  static final none = LearnedFoods(
    record: LearnedRecord.empty,
    today: DateTime(2000),
  );

  final LearnedRecord record;

  /// The local day the 60 quiet days count to.
  final DateTime today;

  /// High FODMAP groups by [ingredientKey].
  final Map<String, Set<String>> groupsByKey;

  /// The subject of the test running now; null without one.
  final TestSubject? runningTest;

  final List<FoodName> _avoidedFoods;

  /// [name]'s high groups ([groupsByKey]).
  Set<String> groupsOf(String name) =>
      groupsByKey[ingredientKey(name)] ?? const {};

  /// [LearnedRecord.quiet] for [name].
  bool quiet(String name) => record.quiet(
    ingredientKey(name),
    highGroups: groupsOf(name),
    today: today,
  );

  /// Whether a tolerated test of FODMAP group [key] ended at most 60 days
  /// ago ([LearnedRecord.quiet] of an ingredient with only that group).
  bool groupQuiet(String key) =>
      record.quiet('', highGroups: {key}, today: today);

  /// The tolerated test that quiets [name] (its own, else its only group's);
  /// null when it is not [quiet].
  TestedItem? quietTest(String name) {
    if (!quiet(name)) return null;
    final key = ingredientKey(name);
    if (record.quiet(key, highGroups: const {}, today: today)) {
      return record.testOf(TestSubject('ingredient', key, name));
    }
    final group = groupsOf(name).single;
    return record.testOf(TestSubject('group', group, group));
  }

  /// [LearnedRecord.avoided] for [name], or an avoided ingredient that is
  /// the same food.
  bool avoided(String name) {
    if (record.avoided(ingredientKey(name), highGroups: groupsOf(name))) {
      return true;
    }
    final food = FoodName(name);
    return _avoidedFoods.any(food.isSame);
  }

  /// Whether [name] is the running test's food: its ingredient (the same
  /// food), or for a group test an ingredient with that high group.
  bool inRunningTest(String name) {
    final s = runningTest;
    if (s == null) return false;
    if (s.kind == 'group') return groupsOf(name).contains(s.key);
    return ingredientKey(name) == s.key ||
        FoodName(name).isSame(FoodName(s.name));
  }
}

/// [items] with those [first] holds moved to the front, each part in its
/// order.
List<T> firstWhere<T>(Iterable<T> items, bool Function(T) first) {
  final list = items.toList();
  return [...list.where(first), ...list.where((i) => !first(i))];
}

/// Home's card ([Insights.pick]) with what was learned: the first shown
/// „Fällt mir auf" item that is not [LearnedFoods.quiet] (never an
/// uncertain one), else the good days when their column has items, else
/// nothing yet.
InsightPick learnedPick(Insights insights, LearnedFoods learned) {
  for (final n in insights.noticed) {
    if (n.uncertain) break;
    if (!learned.quiet(n.name)) return NoticedPick(n);
  }
  final goodDays = insights.goodDays;
  if (goodDays.shown && goodDays.often.isNotEmpty) {
    return GoodDaysPick(goodDays);
  }
  return const NothingYetPick();
}

/// The badge of a quiet „Fällt mir auf" row („getestet: kein Problem");
/// null when [n] is not [LearnedFoods.quiet].
String? quietBadge(Noticed n, LearnedFoods learned) =>
    switch (learned.quietTest(n.name)) {
      final t? => TestCopy.badge(t.outcome),
      null => null,
    };
