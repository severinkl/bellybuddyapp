import 'package:flutter/foundation.dart';

import '../../models/avoided_food.dart';
import '../../models/fodmap_flags.dart';
import '../../models/insights.dart';
import '../../models/pattern_stats.dart';
import '../../models/tolerance_test.dart';
import '../../utils/food_words.dart';
import '../../utils/ingredient_key.dart';
import '../insights/insights_engine.dart';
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

/// High FODMAP groups by [ingredientKey]: [catalogGroups] (the
/// catalogue's) and [stats]' ingredient and calm rows (none while unknown
/// or locked); a stats row wins, core matched it to the user's catalogue
/// in full.
Map<String, Set<String>> learnedGroupsByKey(
  PatternStats? stats,
  Map<String, Set<String>> catalogGroups,
) => {
  ...catalogGroups,
  for (final i in [...?stats?.ingredients, ...?stats?.calm])
    if (i.kind == 'ingredient') i.key: i.groups.toSet(),
};

/// [LearnedRecord] read for food names, as the consumers (Home pick,
/// „Fällt mir auf", the review card, Alternativen) know them: an
/// ingredient's high groups ([groupsByKey], by [ingredientKey]) come from
/// the catalogue and the pattern stats' rows; a name without either has
/// none, so only its own test or avoid entry counts. Avoid entries and the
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

  /// Groups from [catalogGroups] (the catalogue's, by [ingredientKey]) and
  /// [stats]' ingredient and calm rows (none while unknown or locked; a
  /// stats row wins: core matched it to the user's catalogue in full), the
  /// running test: [stats]' test while active and not done.
  factory LearnedFoods.of(
    LearnedRecord record, {
    required PatternStats? stats,
    required DateTime today,
    Map<String, Set<String>> catalogGroups = const {},
  }) {
    final test = stats?.test;
    return LearnedFoods(
      record: record,
      today: today,
      groupsByKey: learnedGroupsByKey(stats, catalogGroups),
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

  @override
  bool operator ==(Object other) =>
      other is LearnedFoods &&
      other.record == record &&
      other.today == today &&
      other.runningTest == runningTest &&
      _sameGroups(other.groupsByKey, groupsByKey);

  // groupsByKey's sets compare by value, so only their keys are hashed.
  @override
  int get hashCode => Object.hash(
    record,
    today,
    runningTest,
    Object.hashAllUnordered(groupsByKey.keys),
  );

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

  /// [LearnedRecord.onAvoidList] for [name], or an avoided ingredient that
  /// is the same food: the user's own avoid list, not their intolerances.
  bool onAvoidList(String name) =>
      record.onAvoidList(ingredientKey(name), highGroups: groupsOf(name)) ||
      _avoidedFoods.any(FoodName(name).isSame);

  /// The avoid-list entry that [onAvoidList] finds for [name]: its own
  /// (by key or the same food), else one of its high groups'; null when
  /// it is not on the list.
  AvoidedFood? avoidEntryOf(String name) {
    final key = ingredientKey(name);
    final food = FoodName(name);
    final own = record.avoidList.where(
      (a) =>
          a.subject.kind == 'ingredient' &&
          (a.subject.key == key || FoodName(a.subject.name).isSame(food)),
    );
    if (own.isNotEmpty) return own.first;
    final groups = groupsOf(name);
    return record.avoidList
        .where(
          (a) => a.subject.kind == 'group' && groups.contains(a.subject.key),
        )
        .firstOrNull;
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

bool _sameGroups(Map<String, Set<String>> a, Map<String, Set<String>> b) =>
    a.length == b.length &&
    a.entries.every((e) => setEquals(b[e.key], e.value));

/// Home's card ([Insights.pick]) with what was learned: the first shown
/// „Fällt mir auf" item that is not [LearnedFoods.quiet] (never an
/// uncertain one), else the good days when their column has items, else
/// nothing yet.
InsightPick learnedPick(Insights insights, LearnedFoods learned) =>
    insightPick([
      for (final n in insights.noticed)
        if (!learned.quiet(n.name)) n,
    ], insights.goodDays);

/// The badge of a quiet „Fällt mir auf" row („getestet: kein Problem");
/// null when [n] is not [LearnedFoods.quiet].
String? quietBadge(Noticed n, LearnedFoods learned) =>
    switch (learned.quietTest(n.name)) {
      final t? => TestCopy.badge(t.outcome),
      null => null,
    };
