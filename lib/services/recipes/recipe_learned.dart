import 'package:flutter/foundation.dart';

import '../../models/insights.dart';
import '../../models/pattern_stats.dart';
import '../../models/recipe.dart';
import '../../utils/food_words.dart';
import '../../utils/ingredient_key.dart';
import '../learned/learned_foods.dart';

/// What was learned, read for recipe lines: the avoid list („Meide ich
/// gerade") marks a line like an intolerance („— meidest du"), and a line
/// the user's findings flag gets no ✓ (W13).
///
/// Avoided: an ingredient entry that is the line's food
/// ([RecipeIngredient.isFood], as core finds an avoided food), or a group
/// entry whose FODMAP flag the line's catalog row has while its amount is
/// not low-FODMAP (as for intolerances).
///
/// Flagged: the line is the food of a shown „Fällt mir auf" item (also a
/// „noch unsicher" one) or of a strong/noticed pattern-stats ingredient, or
/// carries (not low at its amount) a strong/noticed stats group; never
/// while what was learned quiets it (a tolerated test of it or of its only
/// high group, [LearnedRecord.quiet]: a tolerated Fruktane test clears
/// Zwiebel, not Knoblauch with Fruktose too). „Zwiebelöl" is no „Zwiebel" by name (an oil is no
/// processing end) and its catalog row has no FODMAP flag, so a Zwiebel
/// finding leaves its ✓.
class RecipeLearned {
  RecipeLearned._({
    required LearnedFoods learned,
    List<({FoodName food, String name})> avoidedFoods = const [],
    Map<String, String> avoidedGroups = const {},
    List<FoodName> flaggedFoods = const [],
    Set<String> flaggedGroups = const {},
  }) : _learned = learned,
       _avoidedFoods = avoidedFoods,
       _avoidedGroups = avoidedGroups,
       _flaggedFoods = flaggedFoods,
       _flaggedGroups = flaggedGroups;

  /// Nothing learned: no line is avoided or flagged.
  static final none = RecipeLearned._(learned: LearnedFoods.none);

  /// From [learned]'s avoid list, the unlocked [insights]' „Fällt mir auf"
  /// (when shown) and [stats] (null while unknown or locked).
  factory RecipeLearned.of(
    LearnedFoods learned, {
    Insights? insights,
    PatternStats? stats,
  }) {
    bool finding(StatItem i) =>
        i.level == StatLevel.strong || i.level == StatLevel.noticed;
    final flaggedNames = [
      if (insights != null && insights.unlocked && insights.showNoticed)
        for (final n in insights.noticed) n.name,
      for (final i in stats?.ingredients ?? const <StatItem>[])
        if (finding(i)) i.name,
    ];
    return RecipeLearned._(
      learned: learned,
      avoidedFoods: [
        for (final a in learned.record.avoidList)
          if (a.subject.kind == 'ingredient')
            (food: FoodName(a.subject.name), name: a.subject.name),
      ],
      avoidedGroups: {
        for (final a in learned.record.avoidList)
          if (a.subject.kind == 'group') a.subject.key: a.subject.name,
      },
      flaggedFoods: [
        for (final name in flaggedNames)
          if (!learned.quiet(name)) FoodName(name),
      ],
      // Not cleared by a tolerated group test here: per line ([flagged])
      // it quiets only lines with that group as their only high one.
      flaggedGroups: {
        for (final g in stats?.groups ?? const <StatItem>[])
          if (finding(g)) g.key,
      },
    );
  }

  final LearnedFoods _learned;
  final List<({FoodName food, String name})> _avoidedFoods;
  final Map<String, String> _avoidedGroups;
  final List<FoodName> _flaggedFoods;
  final Set<String> _flaggedGroups;

  bool _hasGroup(RecipeIngredient line, String key) =>
      !line.lowAtAmount && (line.fodmaps?.has(key) ?? false);

  /// The avoid entries [line] hits, by name („wegen Zwiebel"); empty when
  /// it is not avoided.
  List<String> avoidedBecause(RecipeIngredient line) => [
    for (final a in _avoidedFoods)
      if (line.isFood(a.food)) a.name,
    for (final MapEntry(:key, :value) in _avoidedGroups.entries)
      if (_hasGroup(line, key)) value,
  ];

  /// The avoid list's entries by name („Zwiebel", „Fruktane"), each with
  /// whether it is a FODMAP group.
  List<({String name, bool group})> get avoidList => [
    for (final a in _avoidedFoods) (name: a.name, group: false),
    for (final name in _avoidedGroups.values) (name: name, group: true),
  ];

  /// Whether the findings flag [line] (no ✓).
  bool flagged(RecipeIngredient line) {
    if (_learned.record.quiet(
      ingredientKey(line.name),
      highGroups: highGroupsOf(line.fodmaps),
      today: _learned.today,
    )) {
      return false;
    }
    return _flaggedFoods.any(line.isFood) ||
        _flaggedGroups.any((g) => _hasGroup(line, g));
  }

  /// Whether an avoided or flagged FODMAP group is active: a line without
  /// catalogue flags (an adapted recipe's new one) can't be cleared then.
  bool get judgesGroups =>
      _avoidedGroups.isNotEmpty || _flaggedGroups.isNotEmpty;

  /// Whether a line known only by [name] (an adapted recipe's) is avoided
  /// or flagged by name: it then gets no ✓.
  bool flaggedName(String name) {
    final food = FoodName(name);
    return _avoidedFoods.any((a) => a.food.isSame(food)) ||
        _flaggedFoods.any(food.isSame);
  }

  /// Equal for the same learned foods, avoid entries and findings, so a
  /// refetch with the same content re-ranks no recipe.
  @override
  bool operator ==(Object other) =>
      other is RecipeLearned &&
      other._learned == _learned &&
      listEquals(other._avoidedNames, _avoidedNames) &&
      mapEquals(other._avoidedGroups, _avoidedGroups) &&
      listEquals(other._flaggedNames, _flaggedNames) &&
      setEquals(other._flaggedGroups, _flaggedGroups);

  @override
  int get hashCode => Object.hash(
    _learned,
    Object.hashAll(_avoidedNames),
    Object.hashAllUnordered(_avoidedGroups.keys),
    Object.hashAll(_flaggedNames),
    Object.hashAllUnordered(_flaggedGroups),
  );

  List<String> get _avoidedNames => [for (final a in _avoidedFoods) a.name];
  List<String> get _flaggedNames => [for (final f in _flaggedFoods) f.name];
}
